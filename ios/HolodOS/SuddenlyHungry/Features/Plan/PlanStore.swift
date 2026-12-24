import Foundation
import Observation

@MainActor
@Observable
final class PlanStore {
    private let service: PlanService
    let recipes: RecipesStore

    private(set) var entries: [MealPlanEntry] = []
    private(set) var evenings: [DayKey: Evening] = [:]
    /// Что уже показывал «Другой вариант» для каждого блюда — чтобы не ходить по кругу сразу.
    private var shownAlternatives: [UUID: Set<UUID>] = [:]
    /// Вчерашние обед и ужин для утренней карточки. Пусто — карточки нет.
    private(set) var morningEntries: [MealPlanEntry] = []
    /// День, в который этот телефон забрал утреннюю карточку.
    private static let morningCardDayKey = "morningCardDay"
    private var morningTask: Task<Void, Never>?
    private(set) var isLoading = false
    /// План хоть раз загрузился: пустой `entries` значит «пусто», а не «ещё не знаем».
    private(set) var isLoaded = false
    private(set) var errorMessage: String?
    private var listenTask: Task<Void, Never>?

    /// Счётчик «План на N дней» — свой на каждом телефоне.
    private static let dayCountKey = "planDayCount"

    /// Сколько дней видно и сколько заполняет «Предложить блюда».
    var dayCount: Int {
        didSet { UserDefaults.standard.set(dayCount, forKey: Self.dayCountKey) }
    }

    init(recipes: RecipesStore, service: PlanService = PlanService()) {
        self.recipes = recipes
        self.service = service
        let saved = UserDefaults.standard.integer(forKey: Self.dayCountKey)
        dayCount = saved >= PlanHorizon.minCount ? saved : PlanHorizon.defaultCount
    }

    // MARK: - Чтение

    /// Сегодня и дальше — ровно столько дней, сколько на счётчике.
    var days: [DayKey] {
        PlanHorizon.days(from: .today, count: dayCount)
    }

    var dayCountRange: ClosedRange<Int> {
        PlanHorizon.range(today: .today, plannedDates: entries.map(\.plannedDate))
    }

    /// Даты блюд, которые стоят дальше видимых дней. Они в плане, просто не показаны.
    var hiddenDates: [DayKey] {
        guard let last = days.last else { return [] }
        return PlanHorizon.hiddenDates(entries.map(\.plannedDate), lastVisible: last)
    }

    /// «Показать их»: счётчик дотягивается до последнего блюда.
    func showAllPlanned() {
        dayCount = PlanHorizon.countToShow(today: .today, plannedDates: entries.map(\.plannedDate))
    }

    func entry(on day: DayKey, slot: PlanSlot) -> MealPlanEntry? {
        entries.first { $0.plannedDate == day && $0.slot == slot }
    }

    func recipe(for entry: MealPlanEntry) -> Recipe? {
        entry.recipeId.flatMap { recipes.recipe(id: $0) }
    }

    func evening(on day: DayKey) -> Evening {
        evenings[day] ?? .normal
    }

    var hasEmptySlots: Bool {
        days.contains { day in PlanSlot.allCases.contains { entry(on: day, slot: $0) == nil } }
    }

    /// Основа, которая в этот день уже была раньше, — для подсказки «дважды рис».
    func repeatedBase(for entry: MealPlanEntry) -> Product? {
        PlanSuggester.baseConflicts(
            on: entry.plannedDate,
            entries: entries,
            recipes: recipes.recipes,
            context: recipes.context
        )[entry.id]
    }

    private var suggesterInput: PlanSuggester.Input {
        PlanSuggester.Input(
            recipes: recipes.recipes,
            context: recipes.context,
            entries: entries,
            evenings: evenings
        )
    }

    func missingProducts(for entry: MealPlanEntry) -> [Product] {
        guard !entry.isLeftover, let recipe = recipe(for: entry) else { return [] }
        return PlanChoices.missingProducts(for: recipe, entry: entry, in: recipes.context)
    }

    /// То, что показывает виджет «Что едим». nil — ещё не всё загрузилось.
    var widgetSnapshot: MealsSnapshot? {
        guard isLoaded, recipes.isLoaded else { return nil }
        return MealsSnapshot.make(
            today: .today,
            entries: entries,
            recipes: recipes.recipes,
            context: recipes.context
        )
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
            evenings = Dictionary(loadedDays.map { ($0.day, $0.evening) }, uniquingKeysWith: { first, _ in first })
            isLoaded = true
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

    /// «Предложи»: заполняет пустые слоты видимых дней. Уже стоящее не трогает.
    /// Возвращает, сколько блюд встало.
    @discardableResult
    func suggestEmpty() async throws -> Int {
        let suggestions = PlanSuggester.fillEmpty(days: days, input: suggesterInput)
        guard !suggestions.isEmpty else { return 0 }
        let count = try await service.planMeals(suggestions)
        await refresh()
        return count
    }

    /// «Другой вариант»: следующее подходящее блюдо в тот же слот.
    /// Возвращает false, если подходящих рецептов больше нет.
    @discardableResult
    func replaceWithAlternative(_ entry: MealPlanEntry) async throws -> Bool {
        var shown = shownAlternatives[entry.id] ?? []
        if let current = entry.recipeId { shown.insert(current) }
        guard let next = PlanSuggester.alternative(for: entry, shown: shown, input: suggesterInput) else {
            return false
        }
        shown.insert(next.id)
        let choices = PlanChoices.defaults(for: next, in: recipes.context)
        try await service.planMeal(day: entry.plannedDate, slot: entry.slot, recipeId: next.id, choices: choices)
        await refresh()
        // У нового блюда новый id: переносим историю показанного на него.
        if let replaced = self.entry(on: entry.plannedDate, slot: entry.slot) {
            shownAlternatives[replaced.id] = shown
        }
        shownAlternatives[entry.id] = nil
        return true
    }

    func setEvening(_ evening: Evening, on day: DayKey) async throws {
        evenings[day] = evening
        try await service.setEvening(evening, on: day)
        await refresh()
    }

    // MARK: - Утро

    /// Утренняя карточка: «Вчерашний ужин получился?».
    /// Показывается только тому, кто первым открыл приложение в этот день.
    /// То, про что не спрашиваем (позавчерашнее, вчерашний завтрак), считаем приготовленным.
    func prepareMorning() async {
        // Запуск и «приложение стало активным» срабатывают почти одновременно.
        // Второй вызов ждёт первый, иначе он увидел бы «карточку уже забрали» и спрятал её.
        if let running = morningTask {
            await running.value
            return
        }
        let task = Task { await self.loadMorning() }
        morningTask = task
        await task.value
        morningTask = nil
    }

    private func loadMorning() async {
        let today = DayKey.today
        let yesterday = today.adding(days: -1)
        do {
            try await service.settlePastMeals(today: today)
            let unanswered = try await service.fetchUnansweredMeals(on: yesterday)
            guard !unanswered.isEmpty else {
                morningEntries = []
                return
            }
            let defaults = UserDefaults.standard
            var isMine = defaults.string(forKey: Self.morningCardDayKey) == today.value
            if !isMine {
                isMine = try await service.claimMorningCard(today: today)
                if isMine { defaults.set(today.value, forKey: Self.morningCardDayKey) }
            }
            morningEntries = isMine
                ? unanswered.sorted { $0.slot == .lunch && $1.slot == .dinner }
                : []
        } catch {
            morningEntries = []
        }
    }

    /// Ответ на карточке: «Получился» или «Перенести» (встанет на сегодня, очередь сдвинется).
    func answerMorning(_ entry: MealPlanEntry, cooked: Bool) async throws {
        if cooked {
            try await service.markCooked(entryId: entry.id)
        } else {
            try await service.postpone(entryId: entry.id, today: .today)
        }
        morningEntries.removeAll { $0.id == entry.id }
        await refresh()
    }

    var todayEntries: [MealPlanEntry] {
        entries.filter { $0.plannedDate == .today }
    }
}
