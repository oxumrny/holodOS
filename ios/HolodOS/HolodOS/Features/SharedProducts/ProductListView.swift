import SwiftUI

struct ProductListView: View {
    let status: ProductStatus
    let title: String
    let emptyTitle: String
    let emptySystemImage: String
    let emptyDescription: String
    let swipeActionTitle: String
    var allowsPause: Bool = false
    /// «До завтра» в долгом нажатии и секция «Завтра утром». Только в покупках.
    var allowsSnooze: Bool = false
    var sectionsExpandedByDefault: Bool = true
    var showsShoppingProgress: Bool = false

    @Bindable var store: ProductsStore

    @State private var searchText = ""
    @State private var isShowingAddSheet = false
    @State private var newProductName = ""
    @State private var alertMessage: String?
    @State private var isShowingErrorAlert = false
    @State private var collapsedSectionIDs: Set<String> = []
    /// Последнее «До завтра» или «Почти» — для подсказки «Отменить».
    @State private var undoItem: UndoItem?
    /// Продукт, открытый в листе «Продукт».
    @State private var editingProduct: Product?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private var products: [Product] {
        store.products(for: status)
    }

    /// Продукты для блюд из плана — отдельной секцией сверху покупок, по дате.
    private var planProducts: [Product] {
        guard status == .finished else { return [] }
        return ProductGrouping.filtered(products, searchText: searchText)
            .filter { store.need(for: $0)?.reason == .mealPlan }
            .sorted { left, right in
                let leftDate = store.need(for: left)?.neededBy ?? ""
                let rightDate = store.need(for: right)?.neededBy ?? ""
                return leftDate == rightDate ? left.name < right.name : leftDate < rightDate
            }
    }

    private var sections: [ProductSection] {
        let planIds = Set(planProducts.map(\.id))
        return ProductGrouping.sections(
            from: ProductGrouping.filtered(products, searchText: searchText)
                .filter { !planIds.contains($0.id) }
        )
    }

    private var isLoading: Bool {
        store.isLoading(status)
    }

    private var errorMessage: String? {
        store.errorMessage(for: status)
    }

    private var hasPausedSection: Bool {
        allowsPause && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !store.visiblePausedProducts.isEmpty
    }

    private var hasSnoozedSection: Bool {
        allowsSnooze && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !store.snoozedShopping.isEmpty
    }

    private var hasExtraSections: Bool {
        hasPausedSection || hasSnoozedSection
    }

    private var isEmpty: Bool {
        !isLoading && errorMessage == nil && products.isEmpty && !hasExtraSections
    }

    private var hasNoSearchResults: Bool {
        !isLoading
            && errorMessage == nil
            && !products.isEmpty
            && sections.isEmpty
            && planProducts.isEmpty
            && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsList: Bool {
        !products.isEmpty || hasExtraSections
    }

    var body: some View {
        Group {
            if isLoading && products.isEmpty && !hasExtraSections {
                ProgressView("Загрузка…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, products.isEmpty && !hasExtraSections {
                ContentUnavailableView {
                    Label("Не удалось загрузить", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Повторить") {
                        Task { await store.load(status) }
                    }
                }
            } else if isEmpty {
                ContentUnavailableView(
                    emptyTitle,
                    systemImage: emptySystemImage,
                    description: Text(emptyDescription)
                )
            } else if hasNoSearchResults {
                ContentUnavailableView.search(text: searchText)
            } else if showsList {
                productList
            }
        }
        .navigationTitle(title)
        .searchable(text: $searchText, prompt: "Поиск")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newProductName = ""
                    isShowingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Добавить продукт")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsShoppingProgress {
                ProgressView(value: store.shoppingProgressFraction)
                    .progressViewStyle(.linear)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .accessibilityLabel("Прогресс покупок")
                    .accessibilityValue("\(Int(store.shoppingProgressFraction * 100)) процентов")
                    .animation(.easeInOut(duration: 0.25), value: store.shoppingProgressFraction)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let undoItem {
                UndoBanner(item: undoItem) {
                    self.undoItem = nil
                    Task { await undo(undoItem) }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: undoItem)
        .task(id: undoItem) {
            guard undoItem != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            undoItem = nil
        }
        // Таймер подсказки стоит, пока вкладка не видна, — не оставлять её висеть.
        .onDisappear { undoItem = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.tick() }
        }
        .sheet(isPresented: $isShowingAddSheet) {
            AddProductSheet(listTitle: title, productName: $newProductName) {
                try await store.addProduct(name: newProductName, to: status)
                newProductName = ""
            }
        }
        .sheet(item: $editingProduct) { product in
            ProductEditSheet(product: product, store: store)
        }
        .alert("Ошибка", isPresented: $isShowingErrorAlert, presenting: alertMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .refreshable {
            await store.refresh(status)
        }
        .task {
            await store.load(status)
        }
    }

    private var productList: some View {
        List {
            if !planProducts.isEmpty {
                Section {
                    ForEach(planProducts) { product in
                        productRow(product)
                    }
                } header: {
                    HStack {
                        Text("Для рациона")
                        Spacer()
                        Button("План") {
                            openURL(URL(string: "suddenlyhungry://plan")!)
                        }
                        .font(.footnote)
                        .textCase(nil)
                    }
                } footer: {
                    Text("Нужно для блюд из Suddenly Hungry. Купили — метка исчезнет сама.")
                }
            }

            ForEach(sections) { section in
                Section {
                    if isSectionExpanded(section.id) {
                        ForEach(section.products) { product in
                            productRow(product)
                        }
                    }
                } header: {
                    CollapsibleSectionHeader(
                        title: section.title,
                        isExpanded: isSectionExpanded(section.id)
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            toggleSection(section.id)
                        }
                    }
                }
            }

            if hasSnoozedSection {
                SnoozedProductsSection(
                    products: store.snoozedShopping,
                    note: { note(for: $0) },
                    onOpen: { editingProduct = $0 }
                ) { product in
                    Task { await unsnooze(product) }
                }
            }

            if hasPausedSection {
                PausedProductsSection(
                    products: store.visiblePausedProducts,
                    onOpen: { editingProduct = $0 }
                ) { product in
                    Task { await resume(product) }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func isSectionExpanded(_ id: String) -> Bool {
        if sectionsExpandedByDefault {
            return !collapsedSectionIDs.contains(id)
        }
        return store.fridgeExpandedSectionIDs.contains(id)
    }

    private func toggleSection(_ id: String) {
        if sectionsExpandedByDefault {
            if collapsedSectionIDs.contains(id) {
                collapsedSectionIDs.remove(id)
            } else {
                collapsedSectionIDs.insert(id)
            }
        } else if store.fridgeExpandedSectionIDs.contains(id) {
            store.fridgeExpandedSectionIDs.remove(id)
        } else {
            store.fridgeExpandedSectionIDs.insert(id)
        }
    }

    @ViewBuilder
    private func productRow(_ product: Product) -> some View {
        ProductRowView(product: product, note: note(for: product))
            .onTapGesture { editingProduct = product }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Открыть продукт")
            .swipeActions(edge: swipeEdge, allowsFullSwipe: true) {
                // Первая кнопка — крайняя, её же включает свайп до конца.
                Button {
                    Task { await performSwipe(for: product) }
                } label: {
                    Label(swipeActionTitle, systemImage: swipeSystemImage)
                }
                .tint(swipeTint)

                if allowsLowStock {
                    Button {
                        Task { await toggleLowStock(product) }
                    } label: {
                        Label(lowStockTitle(for: product), systemImage: lowStockImage(for: product))
                    }
                    .tint(.gray)
                }
            }
            .contextMenu {
                if allowsLowStock {
                    Button(
                        product.isLowStock ? "Ещё есть" : "Заканчивается",
                        systemImage: lowStockImage(for: product)
                    ) {
                        Task { await toggleLowStock(product) }
                    }
                }
                if allowsSnooze {
                    Button("До завтра", systemImage: "moon") {
                        Task { await snooze(product) }
                    }
                    .accessibilityLabel("Отложить до завтрашнего утра")
                }
                if allowsPause {
                    Button("Отложить", systemImage: "pause.circle") {
                        Task { await pause(product) }
                    }
                    .accessibilityLabel("Отложить продукт")
                }
            }
            .accessibilityAction(named: swipeActionTitle) {
                Task { await performSwipe(for: product) }
            }
            .accessibilityActions {
                if allowsLowStock {
                    Button(lowStockTitle(for: product)) {
                        Task { await toggleLowStock(product) }
                    }
                }
            }
    }

    /// «Почти» / «Ещё есть» — только в холодосе.
    private var allowsLowStock: Bool {
        status == .active
    }

    private func lowStockTitle(for product: Product) -> String {
        product.isLowStock ? "Ещё есть" : "Почти"
    }

    private func lowStockImage(for product: Product) -> String {
        product.isLowStock ? "arrow.uturn.backward" : "hourglass.bottomhalf.filled"
    }

    /// Подпись под названием: «для рациона · …», «заканчивается», «ещё есть дома».
    private func note(for product: Product) -> String? {
        var parts: [String] = []
        if let label = store.need(for: product)?.label { parts.append(label) }
        if product.isLowStock {
            parts.append(status == .active ? "заканчивается" : "ещё есть дома")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var swipeEdge: HorizontalEdge {
        status == .finished ? .leading : .trailing
    }

    private var swipeSystemImage: String {
        status == .finished ? "checkmark" : "cart"
    }

    private var swipeTint: Color {
        status == .finished ? .green : .orange
    }

    private func performSwipe(for product: Product) async {
        do {
            if status == .finished {
                try await store.markAsPurchased(product)
            } else {
                try await store.markAsFinished(product)
            }
        } catch {
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func pause(_ product: Product) async {
        do {
            try await store.pauseProduct(product)
        } catch {
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func snooze(_ product: Product) async {
        undoItem = UndoItem(product: product, kind: .snooze)
        do {
            try await store.snoozeProduct(product)
        } catch {
            undoItem = nil
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func toggleLowStock(_ product: Product) async {
        let marking = !product.isLowStock
        if marking { undoItem = UndoItem(product: product, kind: .lowStock) }
        do {
            if marking {
                try await store.markLowStock(product)
            } else {
                try await store.clearLowStock(product)
            }
        } catch {
            if marking { undoItem = nil }
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func undo(_ item: UndoItem) async {
        switch item.kind {
        case .snooze:
            await unsnooze(item.product)
        case .lowStock:
            do {
                try await store.clearLowStock(item.product)
            } catch {
                alertMessage = error.localizedDescription
                isShowingErrorAlert = true
            }
        }
    }

    private func unsnooze(_ product: Product) async {
        do {
            try await store.unsnoozeProduct(product)
        } catch {
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }

    private func resume(_ product: Product) async {
        do {
            try await store.resumeProduct(product)
        } catch {
            alertMessage = error.localizedDescription
            isShowingErrorAlert = true
        }
    }
}

/// Что можно отменить в подсказке внизу.
private struct UndoItem: Equatable {
    enum Kind: Equatable {
        case snooze
        case lowStock
    }

    let product: Product
    let kind: Kind
}

/// «… — до утра · Отменить» после «До завтра», «… — заканчивается · Отменить» после «Почти».
private struct UndoBanner: View {
    let item: UndoItem
    let onUndo: () -> Void

    private var systemImage: String {
        item.kind == .snooze ? "moon" : "hourglass.bottomhalf.filled"
    }

    /// Что случилось; не обрезается — обрезается только длинное название.
    private var suffix: String {
        switch item.kind {
        case .snooze: return " — до утра"
        case .lowStock: return " — заканчивается"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                Text("«\(item.product.name)»")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(suffix)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            Button("Отменить", action: onUndo)
                .fontWeight(.semibold)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Отменить") { onUndo() }
    }
}
