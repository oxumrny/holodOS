import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ProductsStore {
    private let service: ProductService

    private(set) var fridgeProducts: [Product] = []
    private(set) var shoppingProducts: [Product] = []
    private(set) var pausedProducts: [Product] = []
    /// «Заканчивается»: дома, но видны и в покупках с подписью «ещё есть дома».
    private(set) var lowStockProducts: [Product] = []
    /// Почему продукт нужно купить: для рациона или для запаса. Ключ — id продукта.
    private(set) var needs: [UUID: ProductNeed] = [:]
    private var listenTask: Task<Void, Never>?
    /// Текущее время для «до завтра». Обновляется при загрузке, возврате в приложение и утром по таймеру.
    private(set) var now = Date()
    private var wakeTask: Task<Void, Never>?
    private(set) var isLoadingFridge = false
    private(set) var isLoadingShopping = false
    private(set) var fridgeError: String?
    private(set) var shoppingError: String?

    /// Секции холодоса, которые пользователь развернул в текущей сессии.
    var fridgeExpandedSectionIDs: Set<String> = []

    /// Куплено за сегодня; синхронизировано с UserDefaults до полуночи.
    private(set) var shoppingCompletedToday: Int = ShoppingProgressStorage.completedCount()

    init(service: ProductService = ProductService()) {
        self.service = service
    }

    func products(for status: ProductStatus) -> [Product] {
        status == .active ? fridgeProducts : visibleShopping
    }

    /// Покупки без отложенных «до завтра».
    var visibleShopping: [Product] {
        shoppingWithNeeds.filter { !$0.isSnoozed(at: now) }
    }

    /// «Завтра утром»: отложенные до завтра, по алфавиту.
    var snoozedShopping: [Product] {
        shoppingWithNeeds.filter { $0.isSnoozed(at: now) }.sorted { $0.name < $1.name }
    }

    /// Пересчитать «до завтра»: утро наступило — продукты возвращаются сами, без отметок.
    func tick() {
        let current = Date()
        let changed = shoppingWithNeeds.contains { $0.isSnoozed(at: now) != $0.isSnoozed(at: current) }
        if changed {
            withAnimation(.easeInOut(duration: 0.32)) { now = current }
        } else {
            now = current
        }
        scheduleWake()
    }

    /// Таймер на ближайшее утро, если приложение открыто в этот момент.
    private func scheduleWake() {
        wakeTask?.cancel()
        guard let next = shoppingWithNeeds.compactMap(\.snoozedUntil).filter({ $0 > now }).min() else {
            wakeTask = nil
            return
        }
        wakeTask = Task { [weak self] in
            let delay = max(next.timeIntervalSinceNow, 0) + 1
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    /// Покупки плюс отложенные продукты, которые нужны блюдам из плана или запасу,
    /// плюс «заканчивается» из холодоса.
    var shoppingWithNeeds: [Product] {
        let shoppingIds = Set(shoppingProducts.map(\.id))
        let neededPaused = pausedProducts.filter { needs[$0.id] != nil && !shoppingIds.contains($0.id) }
        let shownIds = shoppingIds.union(neededPaused.map(\.id))
        let low = lowStockProducts.filter { !shownIds.contains($0.id) }
        return shoppingProducts + neededPaused + low
    }

    /// «Отложено» без тех, что уже показаны в покупках как нужные.
    var visiblePausedProducts: [Product] {
        pausedProducts.filter { needs[$0.id] == nil }
    }

    /// Категории для листа «Продукт»: восемь основных в порядке покупок,
    /// дальше по алфавиту те, что уже есть у продуктов (например, заведённые на вебе).
    var knownCategories: [String] {
        ProductCategories.list(
            existing: (fridgeProducts + shoppingProducts + pausedProducts).map(\.category)
        )
    }

    func need(for product: Product) -> ProductNeed? {
        needs[product.id]
    }

    private func loadLowStock() async {
        lowStockProducts = await service.fetchLowStockProducts()
    }

    private func loadNeeds() async {
        let loaded = await service.fetchNeeds()
        needs = Dictionary(loaded.map { ($0.productId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Правки со второго телефона и из Suddenly Hungry приезжают сами.
    func startListening() {
        guard listenTask == nil else { return }
        listenTask = Task { [weak self] in
            let stream = LiveChanges.stream(
                channel: "holodos-products",
                tables: ["products", "meal_plan_entries", "meal_plan_group_choices"]
            )
            for await _ in stream {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                await self.refreshAll()
            }
            self?.listenTask = nil
        }
    }

    func isLoading(_ status: ProductStatus) -> Bool {
        status == .active ? isLoadingFridge : isLoadingShopping
    }

    func errorMessage(for status: ProductStatus) -> String? {
        status == .active ? fridgeError : shoppingError
    }

    var shoppingProgressFraction: Double {
        ShoppingProgressStorage.fraction(remaining: shoppingProducts.filter { !$0.isSnoozed(at: now) }.count)
    }

    private func syncShoppingProgressSession() {
        shoppingCompletedToday = ShoppingProgressStorage.completedCount()
    }

    func load(_ status: ProductStatus) async {
        syncShoppingProgressSession()
        setLoading(true, for: status)
        setError(nil, for: status)

        do {
            let products = try await service.fetchProducts(status: status)
            setProducts(products.visibleInMainList(), for: status)
            await loadPaused()
            await loadNeeds()
            await loadLowStock()
        } catch {
            setError(error.localizedDescription, for: status)
            setProducts([], for: status)
        }
        tick()

        setLoading(false, for: status)
    }

    func refresh(_ status: ProductStatus) async {
        setError(nil, for: status)

        do {
            let products = try await service.fetchProducts(status: status)
            setProducts(products.visibleInMainList(), for: status)
            await loadPaused()
            await loadNeeds()
            await loadLowStock()
        } catch {
            setError(error.localizedDescription, for: status)
        }
        tick()
    }

    func refreshAll() async {
        async let fridge: Void = refreshWithoutPaused(.active)
        async let shopping: Void = refreshWithoutPaused(.finished)
        async let paused: Void = loadPaused()
        async let needs: Void = loadNeeds()
        async let low: Void = loadLowStock()
        _ = await (fridge, shopping, paused, needs, low)
        tick()
    }

    func addProduct(name: String, to status: ProductStatus) async throws {
        try await service.addProduct(name: name, status: status)
        await refreshAll()
    }

    func markAsPurchased(_ product: Product) async throws {
        let previousShopping = shoppingProducts
        let previousCompleted = shoppingCompletedToday

        let previousPaused = pausedProducts
        let previousLow = lowStockProducts
        withAnimation(.easeInOut(duration: 0.32)) {
            shoppingProducts.removeAll { $0.id == product.id }
            pausedProducts.removeAll { $0.id == product.id }
            lowStockProducts.removeAll { $0.id == product.id }
        }
        playSuccessHaptic()
        let next = previousCompleted + 1
        ShoppingProgressStorage.setCompletedCount(next)
        shoppingCompletedToday = next

        do {
            try await service.restoreProduct(
                id: product.id,
                clearsSnooze: product.snoozedUntil != nil,
                clearsLowStock: product.lowSince != nil
            )
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
                lowStockProducts = previousLow
            }
            ShoppingProgressStorage.setCompletedCount(previousCompleted)
            shoppingCompletedToday = previousCompleted
            throw error
        }
    }

    func markAsFinished(_ product: Product) async throws {
        let previousFridge = fridgeProducts
        let previousLow = lowStockProducts
        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts.removeAll { $0.id == product.id }
            lowStockProducts.removeAll { $0.id == product.id }
        }
        playSuccessHaptic()

        do {
            try await service.markAsFinished(
                id: product.id,
                clearsSnooze: product.snoozedUntil != nil,
                clearsLowStock: product.lowSince != nil
            )
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
                lowStockProducts = previousLow
            }
            throw error
        }
    }

    func pauseProduct(_ product: Product) async throws {
        let previousFridge = fridgeProducts
        let previousShopping = shoppingProducts
        let previousPaused = pausedProducts

        let previousLow = lowStockProducts

        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts.removeAll { $0.id == product.id }
            shoppingProducts.removeAll { $0.id == product.id }
            lowStockProducts.removeAll { $0.id == product.id }
            if !previousPaused.contains(where: { $0.id == product.id }) {
                pausedProducts = [product] + previousPaused
            }
        }
        playSuccessHaptic()

        do {
            try await service.pauseProduct(id: product.id, clearsSnooze: product.snoozedUntil != nil)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
                lowStockProducts = previousLow
            }
            throw error
        }
    }

    func resumeProduct(_ product: Product) async throws {
        let previousPaused = pausedProducts
        withAnimation(.easeInOut(duration: 0.32)) {
            pausedProducts.removeAll { $0.id == product.id }
        }
        playSuccessHaptic()

        do {
            try await service.resumeProduct(id: product.id, clearsSnooze: product.snoozedUntil != nil)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                pausedProducts = previousPaused
            }
            throw error
        }
    }

    /// Лист «Продукт»: сохранить название и категорию.
    func updateProduct(_ product: Product, name: String, category: String) async throws {
        try await service.updateProduct(id: product.id, name: name, category: category)
        await refreshAll()
    }

    func recipeUsageCount(for product: Product) async -> Int? {
        await service.recipeUsageCount(productId: product.id)
    }

    /// Удалить навсегда: продукт пропадает из всех списков.
    func deleteProduct(_ product: Product) async throws {
        let previousFridge = fridgeProducts
        let previousShopping = shoppingProducts
        let previousPaused = pausedProducts
        let previousLow = lowStockProducts

        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts.removeAll { $0.id == product.id }
            shoppingProducts.removeAll { $0.id == product.id }
            pausedProducts.removeAll { $0.id == product.id }
            lowStockProducts.removeAll { $0.id == product.id }
        }

        do {
            try await service.deleteProduct(id: product.id)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
                lowStockProducts = previousLow
            }
            throw error
        }
    }

    /// «Почти»: продукт ещё дома, но пора докупить — виден и в покупках.
    func markLowStock(_ product: Product) async throws {
        try await setLowStock(product, since: Date())
    }

    /// «Ещё есть» или «Отменить» в подсказке: снять «заканчивается».
    func clearLowStock(_ product: Product) async throws {
        try await setLowStock(product, since: nil)
    }

    private func setLowStock(_ product: Product, since: Date?) async throws {
        let previousFridge = fridgeProducts
        let previousLow = lowStockProducts
        let updated = product.with(lowSince: since)

        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts = fridgeProducts.map { $0.id == product.id ? updated : $0 }
            lowStockProducts.removeAll { $0.id == product.id }
            if since != nil { lowStockProducts.append(updated) }
        }
        playSuccessHaptic()

        do {
            try await service.setLowStock(id: product.id, since: since)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
                lowStockProducts = previousLow
            }
            throw error
        }
    }

    /// «До завтра»: спрятать из покупок до утра следующего дня.
    func snoozeProduct(_ product: Product) async throws {
        try await setSnooze(product, until: SnoozeMorning.next(after: Date()))
    }

    /// «Вернуть» из «Завтра утром» или «Отменить» в подсказке.
    func unsnoozeProduct(_ product: Product) async throws {
        try await setSnooze(product, until: nil)
    }

    private func setSnooze(_ product: Product, until: Date?) async throws {
        let previousShopping = shoppingProducts
        let previousPaused = pausedProducts
        let previousLow = lowStockProducts

        now = Date()
        withAnimation(.easeInOut(duration: 0.32)) {
            shoppingProducts = shoppingProducts.map { $0.id == product.id ? $0.with(snoozedUntil: until) : $0 }
            pausedProducts = pausedProducts.map { $0.id == product.id ? $0.with(snoozedUntil: until) : $0 }
            lowStockProducts = lowStockProducts.map { $0.id == product.id ? $0.with(snoozedUntil: until) : $0 }
        }
        playSuccessHaptic()

        do {
            try await service.setSnooze(id: product.id, until: until)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
                lowStockProducts = previousLow
            }
            throw error
        }
    }

    private func refreshWithoutPaused(_ status: ProductStatus) async {
        setError(nil, for: status)

        do {
            let products = try await service.fetchProducts(status: status)
            setProducts(products.visibleInMainList(), for: status)
        } catch {
            setError(error.localizedDescription, for: status)
        }
    }

    private func loadPaused() async {
        do {
            pausedProducts = try await service.fetchPausedProducts()
        } catch {
            // Не блокируем main-списки; paused просто опустеет до следующего refresh.
            pausedProducts = []
        }
    }

    private func playSuccessHaptic() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    private func setProducts(_ products: [Product], for status: ProductStatus) {
        if status == .active {
            fridgeProducts = products
        } else {
            shoppingProducts = products
        }
    }

    private func setLoading(_ value: Bool, for status: ProductStatus) {
        if status == .active {
            isLoadingFridge = value
        } else {
            isLoadingShopping = value
        }
    }

    private func setError(_ message: String?, for status: ProductStatus) {
        if status == .active {
            fridgeError = message
        } else {
            shoppingError = message
        }
    }
}
