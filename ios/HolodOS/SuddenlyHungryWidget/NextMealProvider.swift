import WidgetKit

struct NextMealEntry: TimelineEntry {
    let date: Date
    /// nil — план ещё ни разу не загрузился.
    let snapshot: MealsSnapshot?

    var moment: MealMoment { .at(date) }
}

struct NextMealProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextMealEntry {
        NextMealEntry(date: Date(), snapshot: .sample(at: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (NextMealEntry) -> Void) {
        let now = Date()
        let saved = MealsSnapshotFile.read()
        completion(NextMealEntry(date: now, snapshot: context.isPreview ? saved ?? .sample(at: now) : saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextMealEntry>) -> Void) {
        Task {
            let snapshot = await MealsLoader.load()
            let now = Date()
            let entries = MealMoment.timelineDates(from: now).map {
                NextMealEntry(date: $0, snapshot: snapshot)
            }
            completion(Timeline(entries: entries, policy: .after(MealMoment.nextRefresh(after: now))))
        }
    }
}

enum MealsLoader {
    /// Свежий план из базы, а без сети — последний сохранённый. В базу ничего не пишет.
    static func load() async -> MealsSnapshot? {
        do {
            let snapshot = try await withThrowingTaskGroup(of: MealsSnapshot.self) { group in
                group.addTask { try await fetch() }
                // Виджету даётся мало времени: на плохой связи берём сохранённое.
                group.addTask {
                    try await Task.sleep(for: .seconds(12))
                    throw URLError(.timedOut)
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw URLError(.unknown) }
                return first
            }
            MealsSnapshotFile.write(snapshot)
            return snapshot
        } catch {
            return MealsSnapshotFile.read()
        }
    }

    private static func fetch() async throws -> MealsSnapshot {
        let today = DayKey.today
        async let entries = PlanService().fetchEntries(from: today)
        async let recipes = RecipeService().fetchRecipes()
        async let products = RecipeService().fetchProducts()
        return try await MealsSnapshot.make(
            today: today,
            entries: entries,
            recipes: recipes,
            context: RecipeStatusContext(products: products)
        )
    }
}

extension MealsSnapshot {
    /// Пример для галереи виджетов.
    static func sample(at date: Date) -> MealsSnapshot {
        let day = MealMoment.at(date).day
        return MealsSnapshot(firstDay: day, lastDay: day, meals: [
            Meal(day: day, slot: .breakfast, title: "Овсянка с бананом", recipeId: nil, detail: "На автопилоте", timing: "10 мин", missing: nil),
            Meal(day: day, slot: .lunch, title: "Грибной суп", recipeId: nil, detail: "Остатки вчерашнего ужина", timing: nil, missing: nil),
            Meal(day: day, slot: .dinner, title: "Паста с тунцом", recipeId: nil, detail: "На автопилоте", timing: "20 мин", missing: nil),
        ])
    }
}
