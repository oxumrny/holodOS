import SwiftUI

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

    init() {
        let recipes = RecipesStore()
        _recipes = State(initialValue: recipes)
        _plan = State(initialValue: PlanStore(recipes: recipes))
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                NavigationStack {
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
            }
        }
    }
}
