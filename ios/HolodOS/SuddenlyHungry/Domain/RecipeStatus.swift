import Foundation

/// Порт `src/lib/recipeStatus.ts` веба с одним изменением:
/// отложенный продукт считается «нет дома» (веб паузу не читал).
enum RecipeStatus: Int, CaseIterable, Sendable {
    case ready
    case missing
    case broken

    var sectionTitle: String {
        switch self {
        case .ready: "Можно сейчас"
        case .missing: "Не хватает"
        case .broken: "Нужно поправить"
        }
    }
}

enum IngredientAvailability: Equatable, Sendable {
    case atHome
    case missing
    case deleted
}

struct RecipeStatusContext: Sendable {
    let productsById: [UUID: Product]

    init(products: [Product]) {
        productsById = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Свежая версия продукта из каталога, иначе встроенная в ответ рецепта.
    func product(for ingredient: RecipeIngredient) -> Product? {
        guard let productId = ingredient.productId else { return nil }
        return productsById[productId] ?? ingredient.product
    }

    func availability(of ingredient: RecipeIngredient) -> IngredientAvailability {
        guard let productId = ingredient.productId, let product = productsById[productId] else {
            return .deleted
        }
        return product.isAtHome ? .atHome : .missing
    }
}

struct RecipeEvaluation: Equatable, Sendable {
    let status: RecipeStatus
    /// Обязательные продукты, которых нет дома.
    let missingProducts: [Product]
    /// Группы «одно из», где дома нет ни одного варианта.
    let missingGroupLabels: [String]
    /// «гречка + курица» или «3 варианта» для готового рецепта.
    let readyLabel: String?
    /// Сколько слотов ссылаются на удалённые продукты.
    let brokenSlotCount: Int

    /// «сметана, крупа» — для подписи «Не хватает: …».
    var missingSummary: String {
        (missingProducts.map(\.name) + missingGroupLabels.map { $0.lowercased() })
            .joined(separator: ", ")
    }
}

enum RecipeEvaluator {
    static func evaluate(_ recipe: Recipe, in context: RecipeStatusContext) -> RecipeEvaluation {
        let brokenRequired = recipe.required.filter { context.availability(of: $0) == .deleted }
        let brokenOptions = recipe.groups.flatMap(\.options).filter { context.availability(of: $0) == .deleted }
        let hasDeadGroup = recipe.groups.contains { group in
            !group.options.contains { context.availability(of: $0) != .deleted }
        }
        let brokenSlotCount = brokenRequired.count + brokenOptions.count
        let isBroken = !brokenRequired.isEmpty || hasDeadGroup

        let missingProducts = recipe.required.compactMap { ingredient -> Product? in
            guard context.availability(of: ingredient) == .missing else { return nil }
            return context.product(for: ingredient)
        }

        let missingGroupLabels = recipe.groups.compactMap { group -> String? in
            let liveOptions = group.options.filter { context.availability(of: $0) != .deleted }
            guard !liveOptions.isEmpty else { return nil }
            let hasOptionAtHome = liveOptions.contains { context.availability(of: $0) == .atHome }
            return hasOptionAtHome ? nil : group.label
        }

        let status: RecipeStatus
        if isBroken {
            status = .broken
        } else if missingProducts.isEmpty && missingGroupLabels.isEmpty {
            status = .ready
        } else {
            status = .missing
        }

        return RecipeEvaluation(
            status: status,
            missingProducts: missingProducts,
            missingGroupLabels: missingGroupLabels,
            readyLabel: status == .ready ? readyLabel(for: recipe, in: context) : nil,
            brokenSlotCount: brokenSlotCount
        )
    }

    /// Все сочетания «обязательные + по одному варианту из каждой группы», что есть дома.
    static func readyCombinations(for recipe: Recipe, in context: RecipeStatusContext) -> [[String]] {
        let requiredNames = recipe.required.compactMap { ingredient -> String? in
            guard context.availability(of: ingredient) == .atHome else { return nil }
            return context.product(for: ingredient)?.name
        }

        var combinations: [[String]] = [requiredNames]
        for group in recipe.groups {
            let optionNames = group.options.compactMap { option -> String? in
                guard context.availability(of: option) == .atHome else { return nil }
                return context.product(for: option)?.name
            }
            combinations = combinations.flatMap { combination in
                optionNames.map { combination + [$0] }
            }
        }
        return combinations
    }

    private static func readyLabel(for recipe: Recipe, in context: RecipeStatusContext) -> String? {
        let combinations = readyCombinations(for: recipe, in: context)
        switch combinations.count {
        case 0: return nil
        case 1: return combinations[0].joined(separator: " + ")
        default: return variantsLabel(combinations.count)
        }
    }

    static func variantsLabel(_ count: Int) -> String {
        let mod10 = count % 10
        let mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "\(count) вариант" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(count) варианта" }
        return "\(count) вариантов"
    }
}
