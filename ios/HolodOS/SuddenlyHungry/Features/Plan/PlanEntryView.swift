import SwiftUI

/// Блюдо в плане: рецепт под рукой, выбор варианта в группах и действия.
struct PlanEntryView: View {
    @Bindable var store: PlanStore
    let entryId: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var chooserTarget: PlanTarget?
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        if let entry = store.entries.first(where: { $0.id == entryId }) {
            content(for: entry)
        } else {
            ContentUnavailableView("Блюдо убрано из плана", systemImage: "calendar")
        }
    }

    private func content(for entry: MealPlanEntry) -> some View {
        let recipe = store.recipe(for: entry)
        let context = store.recipes.context
        let missing = store.missingProducts(for: entry)

        return List {
            Section {
                LabeledContent("Когда", value: "\(entry.plannedDate.title), \(entry.slot.title.lowercased())")
                if let base = store.repeatedBase(for: entry) {
                    Label("Второй раз за день \(base.name)", systemImage: "square.stack.3d.up")
                        .foregroundStyle(.secondary)
                }
                if entry.isLeftover {
                    Label("Остатки вчерашнего ужина — готовить не нужно", systemImage: "takeoutbag.and.cup.and.straw")
                } else if !missing.isEmpty {
                    LabeledContent("Купить", value: missing.map(\.name).joined(separator: ", "))
                    Link(destination: URL(string: "holodos://shopping")!) {
                        Label("Открыть покупки в holodOS", systemImage: "cart")
                    }
                }
                if let recipe {
                    NavigationLink {
                        RecipeDetailView(store: store.recipes, recipeId: recipe.id)
                    } label: {
                        Label("Открыть рецепт", systemImage: "book")
                    }
                }
            }

            if let recipe, !entry.isLeftover {
                ForEach(recipe.groups.filter { group in
                    group.options.filter { context.availability(of: $0) != .deleted }.count > 1
                }) { group in
                    Section {
                        ForEach(group.options.filter { context.availability(of: $0) != .deleted }) { option in
                            if let product = context.product(for: option) {
                                Button {
                                    choose(product, in: group, entry: entry)
                                } label: {
                                    HStack {
                                        Text(product.name)
                                        Spacer()
                                        Text(product.isAtHome ? "дома" : "нет дома")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if isChosen(product, group: group, entry: entry, context: context) {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .tint(.primary)
                                .disabled(isWorking)
                            }
                        }
                    } header: {
                        Text("\(group.label) — что берём")
                    }
                }
            }

            Section {
                if !entry.isLeftover {
                    Button {
                        run {
                            if try await !store.replaceWithAlternative(entry) {
                                errorMessage = "Других подходящих рецептов для этого места нет."
                            }
                        }
                    } label: {
                        Label("Другой вариант", systemImage: "shuffle")
                    }
                    Button {
                        chooserTarget = PlanTarget(day: entry.plannedDate, slot: entry.slot)
                    } label: {
                        Label("Выбрать из списка", systemImage: "list.bullet")
                    }
                }
                Button {
                    run { try await store.postpone(entry) }
                } label: {
                    Label("Перенести на день", systemImage: "arrow.turn.down.right")
                }
                if entry.slot == .dinner {
                    Toggle(isOn: Binding(
                        get: { entry.portions == 4 },
                        set: { isOn in run { try await store.setPortions(entry, to: isOn ? 4 : 2) } }
                    )) {
                        Label("На 4 порции — обед на завтра", systemImage: "takeoutbag.and.cup.and.straw")
                    }
                    .disabled(isWorking)
                }
                Button(role: .destructive) {
                    run {
                        try await store.remove(entry)
                        dismiss()
                    }
                } label: {
                    Label("Убрать из плана", systemImage: "minus.circle")
                }
            } footer: {
                Text("При переносе всё, что стоит в этот приём пищи дальше, сдвигается на день. Ничего не теряется.")
            }
            .disabled(isWorking)
        }
        .navigationTitle(recipe?.title ?? "Блюдо")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $chooserTarget) { target in
            RecipeChooserView(store: store, target: target)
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

    /// Выбран явно — или, если выбора нет, тот, что подобрался бы сейчас.
    private func isChosen(_ product: Product, group: IngredientGroup, entry: MealPlanEntry, context: RecipeStatusContext) -> Bool {
        if let chosen = entry.choice(for: group.id) {
            return chosen == product.id
        }
        let options = group.options.compactMap { context.product(for: $0) }
        return PlanChoices.preferred(options)?.id == product.id
    }

    private func choose(_ product: Product, in group: IngredientGroup, entry: MealPlanEntry) {
        run { try await store.choose(product, in: group, for: entry) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await action()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
