import SwiftUI

/// «Нет сил?» — перекусы, которые можно съесть прямо сейчас.
/// Если рецептов-перекусов нет совсем, блока нет: ничего не требуем.
struct NoEnergySection: View {
    @Bindable var recipes: RecipesStore

    var body: some View {
        let snacks = recipes.recipes.filter { $0.mealTypes.contains(.snack) }
        let ready = snacks.filter { recipes.evaluation(for: $0).status == .ready }

        if !snacks.isEmpty {
            Section {
                if ready.isEmpty {
                    Text("Сейчас под рукой ничего нет. Продукты для перекусов уже в покупках с пометкой «для запаса».")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ready) { recipe in
                        NavigationLink {
                            RecipeDetailView(store: recipes, recipeId: recipe.id)
                        } label: {
                            RecipeRowView(recipe: recipe, evaluation: recipes.evaluation(for: recipe))
                        }
                    }
                }
            } header: {
                Label("Нет сил?", systemImage: "leaf")
            }
        }
    }
}
