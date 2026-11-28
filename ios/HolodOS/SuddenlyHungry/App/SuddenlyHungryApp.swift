import SwiftUI

@main
struct SuddenlyHungryApp: App {
    @State private var store = RecipesStore()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                RecipesListView(store: store)
            }
        }
    }
}
