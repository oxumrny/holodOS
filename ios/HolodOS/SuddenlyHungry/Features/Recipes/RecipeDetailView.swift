import SwiftUI

/// Карточка блюда: всё, что нужно у плиты.
struct RecipeDetailView: View {
    @Bindable var store: RecipesStore
    let recipeId: UUID

    @State private var editorDraft: RecipeDraft?

    var body: some View {
        if let recipe = store.recipe(id: recipeId) {
            content(for: recipe)
        } else if store.isLoaded {
            ContentUnavailableView("Рецепт удалён", systemImage: "fork.knife")
        } else if let message = store.errorMessage {
            // Открыли из виджета без сети.
            ContentUnavailableView {
                Label("Рецепт не загрузился", systemImage: "wifi.slash")
            } description: {
                Text(message)
            } actions: {
                Button("Повторить") { Task { await store.refresh() } }
            }
        } else {
            ProgressView()
        }
    }

    private func content(for recipe: Recipe) -> some View {
        let context = store.context
        let evaluation = store.evaluation(for: recipe)

        return List {
            Section {
                LabeledContent("Приём пищи", value: recipe.mealTypes.map(\.title).joined(separator: ", "))
                LabeledContent("Сколько сил") {
                    HStack(spacing: 6) {
                        EnergyIcon(energy: recipe.energy)
                        Text(recipe.energy.title)
                    }
                }
                if let time = recipe.cookTimeMinutes.cookTimeLabel {
                    LabeledContent("Время", value: time)
                }
                if recipe.isSafe {
                    Label("Безопасное блюдо", systemImage: "checkmark.shield")
                        .foregroundStyle(.tint)
                }
            } footer: {
                if evaluation.status == .broken {
                    Text("Часть продуктов удалена из каталога. Откройте «Изменить», чтобы поправить рецепт.")
                }
            }

            if !recipe.required.isEmpty {
                Section("Ингредиенты") {
                    ForEach(sorted(recipe.required, context: context)) { ingredient in
                        IngredientRow(ingredient: ingredient, context: context)
                    }
                }
            }

            ForEach(recipe.groups) { group in
                Section {
                    ForEach(sorted(group.options, context: context)) { option in
                        IngredientRow(ingredient: option, context: context)
                    }
                } header: {
                    Text("\(group.label) — одно из")
                }
            }

            let steps = recipe.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if !steps.isEmpty {
                Section("Как готовить") {
                    Text(steps)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(recipe.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            Button("Изменить") {
                editorDraft = RecipeDraft(recipe: recipe, context: context)
            }
        }
        .sheet(item: $editorDraft) { draft in
            RecipeEditorView(store: store, draft: draft)
        }
        .refreshable { await store.refresh() }
    }

    /// Чего нет дома — наверху, как в вебе.
    private func sorted(_ ingredients: [RecipeIngredient], context: RecipeStatusContext) -> [RecipeIngredient] {
        func rank(_ ingredient: RecipeIngredient) -> Int {
            switch context.availability(of: ingredient) {
            case .missing: 0
            case .deleted: 1
            case .atHome: 2
            }
        }
        return ingredients.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }
}

private struct IngredientRow: View {
    let ingredient: RecipeIngredient
    let context: RecipeStatusContext

    var body: some View {
        let availability = context.availability(of: ingredient)

        HStack(spacing: 12) {
            Image(systemName: symbol(for: availability))
                .foregroundStyle(color(for: availability))
                .frame(width: 22)
                .accessibilityHidden(true)

            Text(name(for: availability))
                .foregroundStyle(availability == .deleted ? .secondary : .primary)

            Spacer()

            if !ingredient.amountNote.isEmpty {
                Text(ingredient.amountNote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(statusLabel(for: availability))
    }

    private func name(for availability: IngredientAvailability) -> String {
        if availability == .deleted {
            return context.product(for: ingredient)?.name ?? "Удалённый продукт"
        }
        return context.product(for: ingredient)?.name ?? "Продукт"
    }

    private func symbol(for availability: IngredientAvailability) -> String {
        switch availability {
        case .atHome: "checkmark.circle.fill"
        case .missing: "cart"
        case .deleted: "questionmark.circle"
        }
    }

    private func color(for availability: IngredientAvailability) -> Color {
        switch availability {
        case .atHome: .green
        case .missing: .orange
        case .deleted: .secondary
        }
    }

    private func statusLabel(for availability: IngredientAvailability) -> String {
        switch availability {
        case .atHome: "есть дома"
        case .missing: "нет дома"
        case .deleted: "удалён из каталога"
        }
    }
}
