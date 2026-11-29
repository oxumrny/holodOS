import Foundation

/// Подбор блюд в план. Отталкивается от сил и вечера, а не от холодильника.
///
/// Жёсткие правила:
/// 1. В слот — только рецепты с этим приёмом пищи.
/// 2. Ужин — по вечеру: занят → на автопилоте; обычный → автопилот или нормально; свободен → любой.
/// 3. В один день — не больше одного блюда с одной и той же основой (крупой).
/// 4. Занятые слоты (и обеды-остатки) не трогаются.
///
/// Мягкие предпочтения (меньше балл — лучше): безопасные блюда; в свободный вечер — «есть ресурс»;
/// то, чего ещё нет в плане; меньше покупок; покупки, которые уже нужны другому блюду.
enum PlanSuggester {
    struct Suggestion: Equatable {
        let day: DayKey
        let slot: PlanSlot
        let recipeId: UUID
        let choices: [UUID: UUID]
    }

    struct Input {
        let recipes: [Recipe]
        let context: RecipeStatusContext
        let entries: [MealPlanEntry]
        let evenings: [DayKey: Evening]
    }

    // MARK: - Заполнить пустое

    static func fillEmpty(days: [DayKey], input: Input) -> [Suggestion] {
        var entries = input.entries
        var result: [Suggestion] = []

        for day in days {
            for slot in PlanSlot.allCases {
                guard !entries.contains(where: { $0.plannedDate == day && $0.slot == slot }) else { continue }
                let ranked = candidates(day: day, slot: slot, input: input, entries: entries)
                guard let pick = ranked.first else { continue }
                let choices = PlanChoices.defaults(for: pick, in: input.context)
                result.append(Suggestion(day: day, slot: slot, recipeId: pick.id, choices: choices))
                entries.append(MealPlanEntry(
                    plannedDate: day,
                    slot: slot,
                    recipeId: pick.id,
                    choices: choices.map { GroupChoice(groupId: $0.key, productId: $0.value) }
                ))
            }
        }
        return result
    }

    // MARK: - Другой вариант

    /// Следующий рецепт для слота, не повторяя `shown`. Если варианты кончились — круг заново.
    static func alternative(
        for entry: MealPlanEntry,
        shown: Set<UUID>,
        input: Input
    ) -> Recipe? {
        let others = input.entries.filter { $0.id != entry.id }
        let ranked = candidates(day: entry.plannedDate, slot: entry.slot, input: input, entries: others)
            .filter { $0.id != entry.recipeId }
        return ranked.first { !shown.contains($0.id) } ?? ranked.first
    }

    // MARK: - Основы

    /// Продукты-основы блюда: обязательные и выбранный (или подобранный) вариант в группах.
    static func bases(of recipe: Recipe, entry: MealPlanEntry?, context: RecipeStatusContext) -> Set<UUID> {
        var result: Set<UUID> = []
        for ingredient in recipe.required {
            if let product = context.product(for: ingredient), product.isBase {
                result.insert(product.id)
            }
        }
        let defaults = PlanChoices.defaults(for: recipe, in: context)
        for group in recipe.groups {
            let chosen = entry?.choice(for: group.id) ?? defaults[group.id]
            guard let chosen,
                  let option = group.options.first(where: { $0.productId == chosen }),
                  let product = context.product(for: option),
                  product.isBase
            else { continue }
            result.insert(product.id)
        }
        return result
    }

    /// Основы, которые встречаются в этот день больше одного раза, и блюда-«второй раз».
    static func baseConflicts(
        on day: DayKey,
        entries: [MealPlanEntry],
        recipes: [Recipe],
        context: RecipeStatusContext
    ) -> [UUID: Product] {
        var seen: Set<UUID> = []
        var conflicts: [UUID: Product] = [:]
        let dayEntries = entries
            .filter { $0.plannedDate == day }
            .sorted { slotOrder($0.slot) < slotOrder($1.slot) }

        for entry in dayEntries {
            guard let recipeId = entry.recipeId,
                  let recipe = recipes.first(where: { $0.id == recipeId })
            else { continue }
            for base in bases(of: recipe, entry: entry, context: context) {
                if seen.contains(base), let product = context.productsById[base] {
                    conflicts[entry.id] = product
                }
                seen.insert(base)
            }
        }
        return conflicts
    }

    // MARK: - Ранжирование

    static func candidates(
        day: DayKey,
        slot: PlanSlot,
        input: Input,
        entries: [MealPlanEntry]
    ) -> [Recipe] {
        let evening = input.evenings[day] ?? .normal
        let recipesById = Dictionary(input.recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let dayEntries = entries.filter { $0.plannedDate == day && $0.slot != slot }
        var takenBases: Set<UUID> = []
        for entry in dayEntries {
            guard let recipe = entry.recipeId.flatMap({ recipesById[$0] }) else { continue }
            takenBases.formUnion(bases(of: recipe, entry: entry, context: input.context))
        }

        var neededElsewhere: Set<UUID> = []
        var usage: [UUID: Int] = [:]
        for entry in entries where !entry.isLeftover {
            guard let recipe = entry.recipeId.flatMap({ recipesById[$0] }) else { continue }
            usage[recipe.id, default: 0] += 1
            for product in PlanChoices.missingProducts(for: recipe, entry: entry, in: input.context) {
                neededElsewhere.insert(product.id)
            }
        }

        let eligible = input.recipes.filter { recipe in
            guard recipe.mealTypes.contains(slot.mealType) else { return false }
            if RecipeEvaluator.evaluate(recipe, in: input.context).status == .broken { return false }
            if slot == .dinner && !evening.allowedDinnerEnergy.contains(recipe.energy) { return false }
            let recipeBases = bases(of: recipe, entry: nil, context: input.context)
            return recipeBases.isDisjoint(with: takenBases)
        }

        func score(_ recipe: Recipe) -> Int {
            var value = 0
            if recipe.isSafe { value -= 3 }
            if slot == .dinner && evening == .free && recipe.energy == .resource { value -= 2 }
            value += 2 * (usage[recipe.id] ?? 0)
            let probe = MealPlanEntry(plannedDate: day, slot: slot, recipeId: recipe.id)
            let missing = PlanChoices.missingProducts(for: recipe, entry: probe, in: input.context)
            value += missing.count
            value -= missing.filter { neededElsewhere.contains($0.id) }.count
            return value
        }

        return eligible
            .map { (recipe: $0, score: score($0), tie: tieBreak($0.id, day: day, slot: slot)) }
            .sorted { ($0.score, $0.tie) < ($1.score, $1.tie) }
            .map(\.recipe)
    }

    /// Стабильная «случайность»: при равных баллах разные дни получают разные блюда,
    /// но один и тот же запрос всегда даёт один и тот же ответ.
    private static func tieBreak(_ recipeId: UUID, day: DayKey, slot: PlanSlot) -> UInt64 {
        var hash: UInt64 = 1469598103934665603
        for byte in "\(recipeId.uuidString)|\(day.value)|\(slot.rawValue)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return hash
    }

    private static func slotOrder(_ slot: PlanSlot) -> Int {
        switch slot {
        case .breakfast: 0
        case .lunch: 1
        case .dinner: 2
        }
    }
}
