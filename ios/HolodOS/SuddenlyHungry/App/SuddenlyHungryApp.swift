import SwiftUI

enum AppTab: String {
    case plan
    case recipes
}

@main
struct SuddenlyHungryApp: App {
    @State private var recipes: RecipesStore
    @State private var plan: PlanStore
    @AppStorage("selectedTab") private var selectedTab: AppTab = .plan

    init() {
        let recipes = RecipesStore()
        _recipes = State(initialValue: recipes)
        _plan = State(initialValue: PlanStore(recipes: recipes))
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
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
        }
    }
}
