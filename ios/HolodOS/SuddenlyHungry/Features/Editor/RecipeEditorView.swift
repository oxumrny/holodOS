import SwiftUI

/// Куда добавляется продукт из пикера.
private enum PickerTarget: Identifiable {
    case required
    case group(UUID)

    var id: String {
        switch self {
        case .required: "required"
        case let .group(id): id.uuidString
        }
    }
}

struct RecipeEditorView: View {
    @Bindable var store: RecipesStore

    @Environment(\.dismiss) private var dismiss
    @State private var draft: RecipeDraft
    @State private var pickerTarget: PickerTarget?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false

    init(store: RecipesStore, draft: RecipeDraft) {
        self.store = store
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $draft.title)
                        .font(.headline)
                } footer: {
                    if draft.droppedBrokenSlots > 0 {
                        Text("Удалённые продукты (\(draft.droppedBrokenSlots)) уберутся из рецепта при сохранении.")
                    }
                }

                Section("Приём пищи") {
                    ForEach(MealType.allCases) { type in
                        Toggle(type.title, isOn: mealTypeBinding(type))
                    }
                }

                Section {
                    Picker("Сколько сил нужно", selection: $draft.energy) {
                        ForEach(Energy.allCases) { energy in
                            Label {
                                Text(energy.title)
                            } icon: {
                                EnergyIcon(energy: energy)
                            }
                            .tag(energy)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Сколько сил нужно")
                }

                Section {
                    Stepper(value: $draft.cookTimeMinutes, in: 0...600, step: 5) {
                        LabeledContent("Время", value: draft.cookTimeMinutes.cookTimeLabel ?? "не указано")
                    }
                    Toggle(isOn: $draft.isSafe) {
                        Label("Безопасное блюдо", systemImage: "checkmark.shield")
                    }
                } footer: {
                    Text("Безопасное блюдо всегда заходит. Подбор будет ставить его чаще.")
                }

                requiredSection

                ForEach($draft.groups) { $group in
                    groupSection($group)
                }

                Section {
                    Button {
                        draft.groups.append(.init(label: "", options: []))
                    } label: {
                        Label("Добавить группу «одно из»", systemImage: "square.stack")
                    }
                } footer: {
                    Text("Например, «Крупа»: гречка или рис. Рецепт можно приготовить, если дома есть хоть один вариант.")
                }

                Section("Как готовить") {
                    TextEditor(text: $draft.instructions)
                        .frame(minHeight: 160)
                }

                if !draft.isNew {
                    Section {
                        Button("Удалить рецепт", role: .destructive) {
                            isConfirmingDelete = true
                        }
                    }
                }
            }
            .navigationTitle(draft.isNew ? "Новый рецепт" : "Рецепт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Готово") { save() }
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
            .sheet(item: $pickerTarget) { target in
                ProductPickerView(
                    products: store.products,
                    excludedIds: draft.usedProductIds,
                    onPick: { add($0, to: target) },
                    onCreate: { name, atHome in try await store.createProduct(name: name, atHome: atHome) }
                )
            }
            .confirmationDialog("Удалить рецепт?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { delete() }
            } message: {
                Text("Продукты в каталоге останутся.")
            }
            .alert(
                "Не сохранилось",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Sections

    private var requiredSection: some View {
        Section {
            ForEach($draft.required) { $ingredient in
                IngredientEditorRow(ingredient: $ingredient)
            }
            .onDelete { draft.required.remove(atOffsets: $0) }

            Button {
                pickerTarget = .required
            } label: {
                Label("Добавить продукт", systemImage: "plus")
            }
        } header: {
            Text("Обязательные ингредиенты")
        } footer: {
            Text("Справа можно написать граммовку. На учёт продуктов в холодосе она не влияет.")
        }
    }

    private func groupSection(_ group: Binding<RecipeDraft.Group>) -> some View {
        let groupId = group.wrappedValue.id

        return Section {
            TextField("Название группы, например «Крупа»", text: group.label)

            ForEach(group.options) { $option in
                IngredientEditorRow(ingredient: $option)
            }
            .onDelete { group.wrappedValue.options.remove(atOffsets: $0) }

            Button {
                pickerTarget = .group(groupId)
            } label: {
                Label("Добавить вариант", systemImage: "plus")
            }

            Button("Убрать группу", role: .destructive) {
                draft.groups.removeAll { $0.id == groupId }
            }
        } header: {
            Text("Одно из")
        }
    }

    // MARK: - Actions

    private func mealTypeBinding(_ type: MealType) -> Binding<Bool> {
        Binding(
            get: { draft.mealTypes.contains(type) },
            set: { isOn in
                if isOn {
                    draft.mealTypes.insert(type)
                } else {
                    draft.mealTypes.remove(type)
                }
            }
        )
    }

    private func add(_ product: Product, to target: PickerTarget) {
        let ingredient = RecipeDraft.Ingredient(productId: product.id, name: product.name, amountNote: "")
        switch target {
        case .required:
            draft.required.append(ingredient)
        case let .group(groupId):
            guard let index = draft.groups.firstIndex(where: { $0.id == groupId }) else { return }
            draft.groups[index].options.append(ingredient)
        }
    }

    private func save() {
        if let message = draft.validationMessage {
            errorMessage = message
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.save(draft)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let recipeId = draft.recipeId else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.delete(recipeId: recipeId)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct IngredientEditorRow: View {
    @Binding var ingredient: RecipeDraft.Ingredient

    var body: some View {
        HStack {
            Text(ingredient.name)
            Spacer(minLength: 12)
            TextField("сколько", text: $ingredient.amountNote)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 140)
        }
    }
}
