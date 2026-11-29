import Foundation
import Observation

@MainActor
@Observable
final class PlanStore {
    private let service: PlanService
    let recipes: RecipesStore

    private(set) var entries: [MealPlanEntry] = []
    private(set) var extraDays: Set<DayKey> = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private var listenTask: Task<Void, Never>?

    /// Сколько дней показываем минимум.
    static let baseHorizon = 3

    init(recipes: RecipesStore, service: PlanService = PlanService()) {
        self.recipes = recipes
        self.service = service
    }

    // MARK: - Чтение

    /// Сегодня и дальше: минимум три дня, плюс дни с блюдами и добавленные «Продлить».
    var days: [DayKey] {
        let today = DayKey.today
        var last = today.adding(days: Self.baseHorizon - 1)
        for day in entries.map(\.plannedDate) + Array(extraDays) where day > last {
            last = day
        }
        var result: [DayKey] = []
        var day = today
        while day <= last {
            result.append(day)
            day = day.adding(days: 1)
        }
        return result
    }

    func entry(on day: DayKey, slot: PlanSlot) -> MealPlanEntry? {
        entries.first { $0.plannedDate == day && $0.slot == slot }
    }

    func recipe(for entry: MealPlanEntry) -> Recipe? {
        entry.recipeId.flatMap { recipes.recipe(id: $0) }
    }

    func missingProducts(for entry: MealPlanEntry) -> [Product] {
        guard !entry.isLeftover, let recipe = recipe(for: entry) else { return [] }
        return PlanChoices.missingProducts(for: recipe, entry: entry, in: recipes.context)
    }

    // MARK: - Загрузка и синхронизация

    func load() async {
        isLoading = entries.isEmpty
        if recipes.recipes.isEmpty {
            await recipes.load()
        }
        await refresh()
        isLoading = false
        startListening()
    }

    func refresh() async {
        let today = DayKey.today
        do {
            async let entriesRequest = service.fetchEntries(from: today)
            async let daysRequest = service.fetchDays(from: today)
            let (loadedEntries, loadedDays) = try await (entriesRequest, daysRequest)
            entries = loadedEntries
            extraDays = Set(loadedDays.map(\.day))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Правки со второго телефона приезжают сами.
    private func startListening() {
        guard listenTask == nil else { return }
        listenTask = Task { [weak self] in
            guard let stream = self?.service.changes() else { return }
            for await _ in stream {
                // Пачку событий от одного действия схлопываем в одно обновление.
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                await self.refresh()
                await self.recipes.refresh()
            }
            self?.listenTask = nil
        }
    }

    // MARK: - Действия

    func plan(_ recipe: Recipe, on day: DayKey, slot: PlanSlot) async throws {
        let choices = PlanChoices.defaults(for: recipe, in: recipes.context)
        try await service.planMeal(day: day, slot: slot, recipeId: recipe.id, choices: choices)
        await refresh()
    }

    func postpone(_ entry: MealPlanEntry) async throws {
        try await service.postpone(entryId: entry.id, today: .today)
        await refresh()
    }

    func setPortions(_ entry: MealPlanEntry, to portions: Int) async throws {
        try await service.setPortions(entryId: entry.id, portions: portions)
        await refresh()
    }

    func remove(_ entry: MealPlanEntry) async throws {
        try await service.remove(entryId: entry.id)
        await refresh()
    }

    func choose(_ product: Product, in group: IngredientGroup, for entry: MealPlanEntry) async throws {
        try await service.setChoice(entryId: entry.id, groupId: group.id, productId: product.id)
        await refresh()
    }

    func addDay() async throws {
        guard let last = days.last else { return }
        try await service.addDay(last.adding(days: 1))
        await refresh()
    }
}
