import Foundation
import Supabase

enum RecipeServiceError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case let .message(text): text
        }
    }

    /// Текст ошибки Postgres (из save_recipe он уже по-русски) или системный.
    static func wrap(_ error: Error) -> RecipeServiceError {
        if let postgrest = error as? PostgrestError {
            return .message(postgrest.message)
        }
        return .message(error.localizedDescription)
    }
}

struct RecipeService: Sendable {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseManager.client) {
        self.client = client
    }

    private static let recipeSelect = """
        *,
        recipe_required_ingredients (
          id, product_id, amount_note, products (*)
        ),
        recipe_ingredient_groups (
          id, label, sort_order,
          recipe_ingredient_group_options (
            id, product_id, amount_note, products (*)
          )
        )
        """

    func fetchRecipes() async throws -> [Recipe] {
        do {
            return try await client
                .from("recipes")
                .select(Self.recipeSelect)
                .order("sort_order")
                .order("created_at", ascending: false)
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Весь каталог: и холодос, и покупки, и отложенное.
    func fetchProducts() async throws -> [Product] {
        do {
            return try await client
                .from("products")
                .select()
                .order("name")
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Пишет рецепт одной транзакцией через `save_recipe`. Возвращает id.
    func save(_ draft: RecipeDraft) async throws -> UUID {
        do {
            return try await client
                .rpc("save_recipe", params: SaveRecipeParams(draft: draft))
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func deleteRecipe(id: UUID) async throws {
        do {
            try await client
                .from("recipes")
                .delete()
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Новый продукт из пикера ингредиентов. Если его нет дома, он уходит в покупки
    /// отложенным: в каталоге есть, но список покупок не засоряет, пока не понадобится.
    func createProduct(name: String, atHome: Bool) async throws -> Product {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            throw RecipeServiceError.message("Введите название продукта")
        }

        do {
            let existing: [Product] = try await client
                .from("products")
                .select()
                .ilike("name", pattern: normalized)
                .limit(1)
                .execute()
                .value
            if let product = existing.first {
                return product
            }

            return try await client
                .from("products")
                .insert(NewProductPayload(name: normalized, atHome: atHome))
                .select()
                .single()
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func setBase(productId: UUID, isBase: Bool) async throws {
        do {
            try await client
                .from("products")
                .update(BasePayload(isBase: isBase))
                .eq("id", value: productId.uuidString)
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }
}

// MARK: - Payloads

private struct SaveRecipeParams: Encodable {
    struct Ingredient: Encodable {
        let productId: UUID
        let amountNote: String

        enum CodingKeys: String, CodingKey {
            case productId = "product_id"
            case amountNote = "amount_note"
        }
    }

    struct Group: Encodable {
        let label: String
        let options: [Ingredient]
    }

    let recipeId: UUID?
    let title: String
    let mealTypes: [String]
    let energy: String
    let isSafe: Bool
    let instructions: String
    let cookTimeMinutes: Int
    let required: [Ingredient]
    let groups: [Group]

    enum CodingKeys: String, CodingKey {
        case recipeId = "p_recipe_id"
        case title = "p_title"
        case mealTypes = "p_meal_types"
        case energy = "p_energy"
        case isSafe = "p_is_safe"
        case instructions = "p_instructions"
        case cookTimeMinutes = "p_cook_time_minutes"
        case required = "p_required"
        case groups = "p_groups"
    }

    init(draft: RecipeDraft) {
        recipeId = draft.recipeId
        title = draft.title
        mealTypes = MealType.allCases.filter(draft.mealTypes.contains).map(\.rawValue)
        energy = draft.energy.rawValue
        isSafe = draft.isSafe
        instructions = draft.instructions
        cookTimeMinutes = draft.cookTimeMinutes
        required = draft.required.map { Ingredient(productId: $0.productId, amountNote: $0.amountNote) }
        groups = draft.groups.map { group in
            Group(
                label: group.label,
                options: group.options.map { Ingredient(productId: $0.productId, amountNote: $0.amountNote) }
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // p_recipe_id передаём всегда: null значит «новый рецепт».
        try container.encode(recipeId, forKey: .recipeId)
        try container.encode(title, forKey: .title)
        try container.encode(mealTypes, forKey: .mealTypes)
        try container.encode(energy, forKey: .energy)
        try container.encode(isSafe, forKey: .isSafe)
        try container.encode(instructions, forKey: .instructions)
        try container.encode(cookTimeMinutes, forKey: .cookTimeMinutes)
        try container.encode(required, forKey: .required)
        try container.encode(groups, forKey: .groups)
    }
}

private struct NewProductPayload: Encodable {
    let name: String
    let status: String
    let category: String
    let isPaused: Bool
    let finishedAt: String?

    enum CodingKeys: String, CodingKey {
        case name
        case status
        case category
        case isPaused = "is_paused"
        case finishedAt = "finished_at"
    }

    init(name: String, atHome: Bool) {
        self.name = name
        status = atHome ? ProductStatus.active.rawValue : ProductStatus.finished.rawValue
        category = CategoryDetector.detect(from: name)
        isPaused = !atHome
        finishedAt = atHome ? nil : Self.timestamp.string(from: Date())
    }

    private static let timestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private struct BasePayload: Encodable {
    let isBase: Bool

    enum CodingKeys: String, CodingKey {
        case isBase = "is_base"
    }
}
