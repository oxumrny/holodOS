import SwiftUI

struct PausedProductRowView: View {
    let product: Product

    var body: some View {
        HStack {
            Image(systemName: product.status == .active ? "refrigerator" : "cart")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)

            Text(product.name)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            if product.isFavorite {
                Image(systemName: "star.fill")
                    .font(.footnote)
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Мастхэв")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let location = product.status == .active ? "холодос" : "покупки"
        return "\(product.name), \(location)"
    }
}

struct PausedProductsSection: View {
    let products: [Product]
    /// Нажатие на строку — лист «Продукт».
    let onOpen: (Product) -> Void
    let onResume: (Product) -> Void

    @State private var isExpanded = false

    var body: some View {
        if !products.isEmpty {
            Section {
                if isExpanded {
                    ForEach(products) { product in
                        PausedProductRowView(product: product)
                            .contentShape(Rectangle())
                            .onTapGesture { onOpen(product) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("Открыть продукт")
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    onResume(product)
                                } label: {
                                    Label("Вернуть", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.blue)
                            }
                            .accessibilityAction(named: "Вернуть в списки") {
                                onResume(product)
                            }
                    }
                }
            } header: {
                CollapsibleSectionHeader(
                    title: "Отложено (\(products.count))",
                    isExpanded: isExpanded
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                }
            }
        }
    }
}

/// «Завтра утром»: отложенные «до завтра». Утром возвращаются в покупки сами.
struct SnoozedProductsSection: View {
    let products: [Product]
    let note: (Product) -> String?
    /// Нажатие на строку — лист «Продукт».
    let onOpen: (Product) -> Void
    let onReturn: (Product) -> Void

    @State private var isExpanded = false

    var body: some View {
        if !products.isEmpty {
            Section {
                if isExpanded {
                    ForEach(products) { product in
                        ProductRowView(product: product, note: note(product))
                            .foregroundStyle(.secondary)
                            .onTapGesture { onOpen(product) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("Открыть продукт")
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    onReturn(product)
                                } label: {
                                    Label("Вернуть", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.blue)
                            }
                            .accessibilityAction(named: "Вернуть в покупки") {
                                onReturn(product)
                            }
                    }
                }
            } header: {
                CollapsibleSectionHeader(
                    title: "Завтра утром (\(products.count))",
                    isExpanded: isExpanded
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                }
            } footer: {
                if isExpanded {
                    Text("Вернутся в покупки сами утром.")
                }
            }
        }
    }
}
