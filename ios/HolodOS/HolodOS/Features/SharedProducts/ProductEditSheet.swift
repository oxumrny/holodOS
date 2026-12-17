import SwiftUI

/// Лист «Продукт»: название, категория, удаление. Открывается нажатием на строку.
struct ProductEditSheet: View {
    let product: Product
    let store: ProductsStore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var category: String
    @State private var hint: String?
    @State private var isSaving = false
    @State private var isCheckingRecipes = false
    @State private var deleteQuestion: DeleteQuestion?

    init(product: Product, store: ProductsStore) {
        self.product = product
        self.store = store
        _name = State(initialValue: product.name)
        _category = State(initialValue: product.category)
    }

    private var categories: [String] {
        let list = store.knownCategories
        return list.contains(product.category) ? list : list + [product.category]
    }

    private var normalizedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var hasChanges: Bool {
        normalizedName != product.name || category != product.category
    }

    private var isSaveDisabled: Bool {
        isSaving || normalizedName.isEmpty || !hasChanges
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { Task { await save() } }
                        .onChange(of: name) { _, _ in hint = nil }
                } header: {
                    Text("Название")
                } footer: {
                    if let hint {
                        Text(hint)
                    }
                }

                Section {
                    NavigationLink {
                        CategoryPickerView(categories: categories, selection: $category)
                    } label: {
                        LabeledContent("Категория", value: category)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task { await askDelete() }
                    } label: {
                        HStack {
                            Text("Удалить продукт")
                            if isCheckingRecipes {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isCheckingRecipes || isSaving)
                }
            }
            .navigationTitle("Продукт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        Task { await save() }
                    }
                    .disabled(isSaveDisabled)
                }
            }
            .alert(
                deleteQuestion?.title ?? "",
                isPresented: Binding(
                    get: { deleteQuestion != nil },
                    set: { if !$0 { deleteQuestion = nil } }
                ),
                presenting: deleteQuestion
            ) { question in
                if question.offersPause {
                    Button("Отложить") {
                        Task { await pause() }
                    }
                }
                Button("Удалить", role: .destructive) {
                    Task { await delete() }
                }
                Button("Отмена", role: .cancel) {}
            } message: { question in
                Text(question.message)
            }
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        guard !isSaveDisabled else { return }
        isSaving = true
        hint = nil
        do {
            try await store.updateProduct(product, name: name, category: category)
            dismiss()
        } catch {
            hint = error.localizedDescription
        }
        isSaving = false
    }

    private func askDelete() async {
        isCheckingRecipes = true
        let count = await store.recipeUsageCount(for: product)
        isCheckingRecipes = false
        deleteQuestion = DeleteQuestion(
            productName: product.name,
            recipeCount: count,
            canPause: !product.isPaused
        )
    }

    private func pause() async {
        do {
            try await store.pauseProduct(product)
            dismiss()
        } catch {
            hint = error.localizedDescription
        }
    }

    private func delete() async {
        do {
            try await store.deleteProduct(product)
            dismiss()
        } catch {
            hint = error.localizedDescription
        }
    }
}

/// Полный список категорий — отдельным экраном внутри листа. Выбор сразу возвращает назад.
private struct CategoryPickerView: View {
    let categories: [String]
    @Binding var selection: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(categories, id: \.self) { item in
            Button {
                selection = item
                dismiss()
            } label: {
                HStack {
                    Text(item)
                        .foregroundStyle(.primary)
                    Spacer()
                    if item == selection {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(item == selection ? .isSelected : [])
        }
        .navigationTitle("Категория")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Что спросить перед удалением: есть ли продукт в рецептах Suddenly Hungry.
private struct DeleteQuestion {
    let productName: String
    /// `nil` — проверить рецепты не получилось.
    let recipeCount: Int?
    let canPause: Bool

    private var mayBreakRecipes: Bool {
        recipeCount != 0
    }

    var offersPause: Bool {
        canPause && mayBreakRecipes
    }

    var title: String {
        switch recipeCount {
        case 0:
            return "Удалить «\(productName)»?"
        case let count?:
            return "«\(productName)» есть \(DishCountWording.inDishes(count)) из Suddenly Hungry"
        case nil:
            return "Удалить «\(productName)»?"
        }
    }

    var message: String {
        let pauseTip = offersPause ? " Можно просто отложить." : ""
        switch recipeCount {
        case 0:
            return "Продукт исчезнет из холодоса и покупок."
        case 1:
            return "После удаления блюдо нужно будет поправить.\(pauseTip)"
        case .some:
            return "После удаления их нужно будет поправить.\(pauseTip)"
        case nil:
            return "Не получилось проверить рецепты. Если продукт в них есть, их нужно будет поправить.\(pauseTip)"
        }
    }
}
