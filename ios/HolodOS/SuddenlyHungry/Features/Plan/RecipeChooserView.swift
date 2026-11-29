import SwiftUI

/// Выбор блюда для слота плана. Сверху то, что можно приготовить сейчас.
struct RecipeChooserView: View {
    @Bindable var store: PlanStore
    let target: PlanTarget

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                ForEach(RecipeStatus.allCases, id: \.self) { status in
                    let rows = rows(for: status)
                    if !rows.isEmpty {
                        Section(status.sectionTitle) {
                            ForEach(rows, id: \.recipe.id) { row in
                                Button {
                                    choose(row.recipe)
                                } label: {
                                    RecipeRowView(recipe: row.recipe, evaluation: row.evaluation)
                                        .contentShape(Rectangle())
                                }
                                .tint(.primary)
                                .disabled(isSaving)
                            }
                        }
                    }
                }
            }
            .overlay {
                if candidates.isEmpty {
                    ContentUnavailableView(
                        "Пока нет \(target.slot.pluralGenitive)",
                        systemImage: "fork.knife",
                        description: Text("Отметьте этот приём пищи в рецепте на вкладке «Рецепты».")
                    )
                }
            }
            .searchable(text: $searchText, prompt: "Название рецепта")
            .navigationTitle("\(target.slot.title), \(target.day.title.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
            .alert(
                "Не получилось",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var candidates: [Recipe] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.recipes.recipes.filter { recipe in
            recipe.mealTypes.contains(target.slot.mealType)
                && (query.isEmpty || recipe.title.lowercased().contains(query))
        }
    }

    private func rows(for status: RecipeStatus) -> [(recipe: Recipe, evaluation: RecipeEvaluation)] {
        candidates
            .map { (recipe: $0, evaluation: store.recipes.evaluation(for: $0)) }
            .filter { $0.evaluation.status == status }
            .sorted { left, right in
                if left.recipe.isSafe != right.recipe.isSafe { return left.recipe.isSafe }
                return left.recipe.title.localizedCompare(right.recipe.title) == .orderedAscending
            }
    }

    private func choose(_ recipe: Recipe) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.plan(recipe, on: target.day, slot: target.slot)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
