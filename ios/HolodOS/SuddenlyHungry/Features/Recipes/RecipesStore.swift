import Foundation
import Observation

@MainActor
@Observable
final class RecipesStore {
    private let service: RecipeService

    private(set) var recipes: [Recipe] = []
    private(set) var products: [Product] = []
    private(set) var isLoading = false
    private(set) var isLoaded = false
    private(set) var errorMessage: String?

    init(service: RecipeService = RecipeService()) {
        self.service = service
    }

    var context: RecipeStatusContext {
        RecipeStatusContext(products: products)
    }

    func recipe(id: UUID) -> Recipe? {
        recipes.first { $0.id == id }
    }

    func evaluation(for recipe: Recipe) -> RecipeEvaluation {
        RecipeEvaluator.evaluate(recipe, in: context)
    }

    func load() async {
        isLoading = recipes.isEmpty
        await refresh()
        isLoading = false
    }

    func refresh() async {
        do {
            async let recipesRequest = service.fetchRecipes()
            async let productsRequest = service.fetchProducts()
            let (loadedRecipes, loadedProducts) = try await (recipesRequest, productsRequest)
            recipes = loadedRecipes
            products = loadedProducts
            isLoaded = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func save(_ draft: RecipeDraft) async throws -> UUID {
        let id = try await service.save(draft)
        await refresh()
        return id
    }

    func delete(recipeId: UUID) async throws {
        try await service.deleteRecipe(id: recipeId)
        recipes.removeAll { $0.id == recipeId }
    }

    func createProduct(name: String, atHome: Bool) async throws -> Product {
        let product = try await service.createProduct(name: name, atHome: atHome)
        if !products.contains(where: { $0.id == product.id }) {
            products.append(product)
            products.sort { $0.name < $1.name }
        }
        return product
    }

    func setBase(_ product: Product, isBase: Bool) async throws {
        try await service.setBase(productId: product.id, isBase: isBase)
        products = try await service.fetchProducts()
    }
}
