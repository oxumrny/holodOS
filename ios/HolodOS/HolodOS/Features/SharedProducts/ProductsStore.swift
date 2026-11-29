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
    /// Почему продукт нужно купить: для рациона или для запаса. Ключ — id продукта.
    private(set) var needs: [UUID: ProductNeed] = [:]
    private var listenTask: Task<Void, Never>?
    private(set) var isLoadingFridge = false
    private(set) var isLoadingShopping = false
    private(set) var fridgeError: String?
    private(set) var shoppingError: String?

    /// Секции покупок, которые пользователь развернул в текущей сессии.
    var shoppingExpandedSectionIDs: Set<String> = []

    /// Куплено за сегодня; синхронизировано с UserDefaults до полуночи.
    private(set) var shoppingCompletedToday: Int = ShoppingProgressStorage.completedCount()

    init(service: ProductService = ProductService()) {
        self.service = service
    }

    func products(for status: ProductStatus) -> [Product] {
        status == .active ? fridgeProducts : shoppingWithNeeds
    }

    /// Покупки плюс отложенные продукты, которые нужны блюдам из плана или запасу.
    var shoppingWithNeeds: [Product] {
        let shoppingIds = Set(shoppingProducts.map(\.id))
        let neededPaused = pausedProducts.filter { needs[$0.id] != nil && !shoppingIds.contains($0.id) }
        return shoppingProducts + neededPaused
    }

    /// «Отложено» без тех, что уже показаны в покупках как нужные.
    var visiblePausedProducts: [Product] {
        pausedProducts.filter { needs[$0.id] == nil }
    }

    func need(for product: Product) -> ProductNeed? {
        needs[product.id]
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
        ShoppingProgressStorage.fraction(remaining: shoppingProducts.count)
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
        } catch {
            setError(error.localizedDescription, for: status)
            setProducts([], for: status)
        }

        setLoading(false, for: status)
    }

    func refresh(_ status: ProductStatus) async {
        setError(nil, for: status)

        do {
            let products = try await service.fetchProducts(status: status)
            setProducts(products.visibleInMainList(), for: status)
            await loadPaused()
            await loadNeeds()
        } catch {
            setError(error.localizedDescription, for: status)
        }
    }

    func refreshAll() async {
        async let fridge: Void = refreshWithoutPaused(.active)
        async let shopping: Void = refreshWithoutPaused(.finished)
        async let paused: Void = loadPaused()
        async let needs: Void = loadNeeds()
        _ = await (fridge, shopping, paused, needs)
    }

    func addProduct(name: String, to status: ProductStatus) async throws {
        try await service.addProduct(name: name, status: status)
        await refreshAll()
    }

    func markAsPurchased(_ product: Product) async throws {
        let previousShopping = shoppingProducts
        let previousCompleted = shoppingCompletedToday

        let previousPaused = pausedProducts
        withAnimation(.easeInOut(duration: 0.32)) {
            shoppingProducts.removeAll { $0.id == product.id }
            pausedProducts.removeAll { $0.id == product.id }
        }
        playSuccessHaptic()
        let next = previousCompleted + 1
        ShoppingProgressStorage.setCompletedCount(next)
        shoppingCompletedToday = next

        do {
            try await service.restoreProduct(id: product.id)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
            }
            ShoppingProgressStorage.setCompletedCount(previousCompleted)
            shoppingCompletedToday = previousCompleted
            throw error
        }
    }

    func markAsFinished(_ product: Product) async throws {
        let previousFridge = fridgeProducts
        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts.removeAll { $0.id == product.id }
        }
        playSuccessHaptic()

        do {
            try await service.markAsFinished(id: product.id)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
            }
            throw error
        }
    }

    func pauseProduct(_ product: Product) async throws {
        let previousFridge = fridgeProducts
        let previousShopping = shoppingProducts
        let previousPaused = pausedProducts

        withAnimation(.easeInOut(duration: 0.32)) {
            fridgeProducts.removeAll { $0.id == product.id }
            shoppingProducts.removeAll { $0.id == product.id }
            if !previousPaused.contains(where: { $0.id == product.id }) {
                pausedProducts = [product] + previousPaused
            }
        }
        playSuccessHaptic()

        do {
            try await service.pauseProduct(id: product.id)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                fridgeProducts = previousFridge
                shoppingProducts = previousShopping
                pausedProducts = previousPaused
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
            try await service.resumeProduct(id: product.id)
            await refreshAll()
        } catch {
            withAnimation(.easeInOut(duration: 0.25)) {
                pausedProducts = previousPaused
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
