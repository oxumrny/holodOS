import SwiftUI
import WidgetKit

enum AppTab: String {
    case today
    case plan
    case recipes
}

@main
struct SuddenlyHungryApp: App {
    @State private var recipes: RecipesStore
    @State private var plan: PlanStore
    /// Всегда открываемся на «Сегодня» — экран устроен одинаково каждый день.
    @State private var selectedTab: AppTab = .today
    /// Пустое место, на котором в виджете нажали «Выбрать».
    @State private var chooserTarget: PlanTarget?
    /// Экраны поверх «Сегодня»: блюдо плана или рецепт из виджета.
    @State private var todayPath = NavigationPath()

    init() {
        let recipes = RecipesStore()
        _recipes = State(initialValue: recipes)
        _plan = State(initialValue: PlanStore(recipes: recipes))
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                NavigationStack(path: $todayPath) {
                    TodayView(store: plan)
                }
                .tabItem { Label("Сегодня", systemImage: "sun.max") }
                .tag(AppTab.today)

                NavigationStack {
                    PlanView(store: plan)
                }
                .tabItem { Label("План", systemImage: "calendar") }
                .tag(AppTab.plan)

                NavigationStack {
                    RecipesListView(store: recipes)
                }
                .tabItem { Label("Рецепты", systemImage: "book") }
                .tag(AppTab.recipes)
            }
            // suddenlyhungry://plan — открыть план (например, из покупок holodOS).
            .onOpenURL { url in
                if url.host == "plan" { selectedTab = .plan }
                if url.host == "today" { selectedTab = .today }
                if url.host == "recipes" { selectedTab = .recipes }
                if url.host == "choose" { openChooser(url) }
                if url.host == "recipe" { openRecipe(url) }
            }
            .sheet(item: $chooserTarget) { target in
                RecipeChooserView(store: plan, target: target)
            }
            // План, рецепты или продукты поменялись — виджет узнаёт сразу.
            .onChange(of: plan.widgetSnapshot) { _, snapshot in
                guard let snapshot else { return }
                MealsSnapshotFile.write(snapshot)
                WidgetCenter.shared.reloadTimelines(ofKind: MealsSnapshotFile.widgetKind)
            }
        }
    }

    /// Блюдо в виджете: рецепт поверх «Сегодня», «Назад» возвращает туда.
    private func openRecipe(_ url: URL) {
        chooserTarget = nil
        selectedTab = .today
        guard let recipeId = RecipeLink.parse(url) else { return }
        todayPath = NavigationPath([RecipeRoute(recipeId: recipeId)])
        // «Сегодня» под рецептом могла ещё не загрузиться.
        Task { await plan.load() }
    }

    /// «Выбрать» в виджете. Виджет мог отстать, поэтому сначала свежий план:
    /// если место уже занято, выбор не открываем, чтобы не заменить блюдо.
    private func openChooser(_ url: URL) {
        chooserTarget = nil
        guard let (day, slot) = ChooseMealLink.parse(url, today: .today) else {
            selectedTab = .today
            return
        }
        selectedTab = day == .today ? .today : .plan
        Task {
            await plan.load()
            guard plan.errorMessage == nil, plan.entry(on: day, slot: slot) == nil else { return }
            chooserTarget = PlanTarget(day: day, slot: slot)
        }
    }
}
