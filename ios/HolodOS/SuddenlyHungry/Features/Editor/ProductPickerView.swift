import SwiftUI

/// Выбор продукта из каталога для ингредиента. Если продукта нет — его можно создать.
struct ProductPickerView: View {
    let products: [Product]
    let excludedIds: Set<UUID>
    let onPick: (Product) -> Void
    let onCreate: (_ name: String, _ atHome: Bool) async throws -> Product

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var pendingName: String?
    @State private var errorMessage: String?
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            List {
                if canCreate {
                    Section {
                        Button {
                            pendingName = query
                        } label: {
                            Label("Создать «\(query)»", systemImage: "plus.circle")
                        }
                        .disabled(isCreating)
                    }
                }

                Section {
                    ForEach(filtered) { product in
                        Button {
                            onPick(product)
                            dismiss()
                        } label: {
                            HStack {
                                Text(product.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(product.isAtHome ? "дома" : "нет дома")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .tint(.primary)
                    }
                }
            }
            .overlay {
                if filtered.isEmpty && !canCreate {
                    ContentUnavailableView("Нет продуктов", systemImage: "basket")
                }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Найти или создать продукт"
            )
            .navigationTitle("Продукт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
            .confirmationDialog(
                "«\(pendingName ?? "")» сейчас есть дома?",
                isPresented: Binding(
                    get: { pendingName != nil },
                    set: { if !$0 { pendingName = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Есть дома") { create(atHome: true) }
                Button("Нет дома") { create(atHome: false) }
            } message: {
                Text("Если нет, продукт отложится и попадёт в покупки, только когда понадобится.")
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

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filtered: [Product] {
        products
            .filter { !excludedIds.contains($0.id) }
            .filter { query.isEmpty || $0.name.lowercased().contains(query) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    private var canCreate: Bool {
        !query.isEmpty && !products.contains { $0.name.lowercased() == query }
    }

    private func create(atHome: Bool) {
        guard let name = pendingName else { return }
        pendingName = nil
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                let product = try await onCreate(name, atHome)
                if excludedIds.contains(product.id) {
                    errorMessage = "«\(product.name)» уже есть в этом рецепте"
                    return
                }
                onPick(product)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
