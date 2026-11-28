import SwiftUI

/// Разовая разметка «основ»: круп и гарниров.
/// Подбор плана не поставит одну основу дважды в один день.
struct BasesView: View {
    @Bindable var store: RecipesStore

    @State private var searchText = ""
    @State private var errorMessage: String?
    @State private var pendingIds: Set<UUID> = []

    var body: some View {
        List {
            Section {
                ForEach(bases) { row($0) }
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Отметьте крупы и гарниры: гречку, рис, булгур. В один день подбор не поставит одну и ту же основу дважды.")
                        .font(.footnote)
                        .textCase(nil)
                    Text("Основы")
                }
            } footer: {
                if bases.isEmpty {
                    Text("Пока ничего не отмечено.")
                }
            }

            if !groceries.isEmpty {
                Section("Бакалея") {
                    ForEach(groceries) { row($0) }
                }
            }

            if !others.isEmpty {
                Section("Остальное") {
                    ForEach(others) { row($0) }
                }
            }
        }
        .navigationTitle("Основы")
        .searchable(text: $searchText, prompt: "Продукт")
        .alert(
            "Не сохранилось",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func row(_ product: Product) -> some View {
        Toggle(product.name, isOn: Binding(
            get: { product.isBase },
            set: { toggle(product, to: $0) }
        ))
        .disabled(pendingIds.contains(product.id))
    }

    private var matching: [Product] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.products
            .filter { query.isEmpty || $0.name.lowercased().contains(query) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    private var bases: [Product] { matching.filter(\.isBase) }
    private var groceries: [Product] { matching.filter { !$0.isBase && $0.category == "бакалея" } }
    private var others: [Product] { matching.filter { !$0.isBase && $0.category != "бакалея" } }

    private func toggle(_ product: Product, to isBase: Bool) {
        pendingIds.insert(product.id)
        Task {
            defer { pendingIds.remove(product.id) }
            do {
                try await store.setBase(product, isBase: isBase)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
