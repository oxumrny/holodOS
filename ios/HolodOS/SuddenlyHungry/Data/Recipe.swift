import Foundation

/// Приём пищи. Перекус в план не ставится, но рецепт может им быть.
enum MealType: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast
    case lunch
    case dinner
    case snack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: "Завтрак"
        case .lunch: "Обед"
        case .dinner: "Ужин"
        case .snack: "Перекус"
        }
    }
}

/// Сколько сил нужно на рецепт. Не равно времени: рагу томится долго, но на автопилоте.
enum Energy: String, Codable, CaseIterable, Identifiable, Sendable {
    case autopilot
    case normal
    case resource

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autopilot: "На автопилоте"
        case .normal: "Нормально"
        case .resource: "Есть ресурс"
        }
    }

    var symbolName: String {
        switch self {
        case .autopilot: "battery.25percent"
        case .normal: "battery.50percent"
        case .resource: "battery.100percent"
        }
    }
}

/// Ингредиент рецепта: обязательный или вариант в группе «одно из».
/// `productId == nil` — продукт удалили из каталога, слот сломан.
struct RecipeIngredient: Identifiable, Equatable, Sendable, Decodable {
    let id: UUID
    let productId: UUID?
    let amountNote: String
    let product: Product?

    enum CodingKeys: String, CodingKey {
        case id
        case productId = "product_id"
        case amountNote = "amount_note"
        case product = "products"
    }

    init(id: UUID, productId: UUID?, amountNote: String, product: Product?) {
        self.id = id
        self.productId = productId
        self.amountNote = amountNote
        self.product = product
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        productId = try container.decodeIfPresent(UUID.self, forKey: .productId)
        amountNote = try container.decodeIfPresent(String.self, forKey: .amountNote) ?? ""
        product = try container.decodeIfPresent(Product.self, forKey: .product)
    }
}

struct IngredientGroup: Identifiable, Equatable, Sendable, Decodable {
    let id: UUID
    let label: String
    let sortOrder: Int
    let options: [RecipeIngredient]

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case sortOrder = "sort_order"
        case options = "recipe_ingredient_group_options"
    }

    init(id: UUID, label: String, sortOrder: Int, options: [RecipeIngredient]) {
        self.id = id
        self.label = label
        self.sortOrder = sortOrder
        self.options = options
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        label = try container.decode(String.self, forKey: .label)
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        options = try container.decodeIfPresent([RecipeIngredient].self, forKey: .options) ?? []
    }
}

struct Recipe: Identifiable, Equatable, Sendable, Decodable {
    let id: UUID
    let title: String
    let mealTypes: [MealType]
    let energy: Energy
    let isSafe: Bool
    let instructions: String
    let cookTimeMinutes: Int
    let sortOrder: Int
    let required: [RecipeIngredient]
    let groups: [IngredientGroup]

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case mealType = "meal_type"
        case mealTypes = "meal_types"
        case energy
        case isSafe = "is_safe"
        case instructions
        case cookTimeMinutes = "cook_time_minutes"
        case sortOrder = "sort_order"
        case required = "recipe_required_ingredients"
        case groups = "recipe_ingredient_groups"
    }

    init(
        id: UUID,
        title: String,
        mealTypes: [MealType],
        energy: Energy,
        isSafe: Bool,
        instructions: String,
        cookTimeMinutes: Int,
        sortOrder: Int,
        required: [RecipeIngredient],
        groups: [IngredientGroup]
    ) {
        self.id = id
        self.title = title
        self.mealTypes = mealTypes
        self.energy = energy
        self.isSafe = isSafe
        self.instructions = instructions
        self.cookTimeMinutes = cookTimeMinutes
        self.sortOrder = sortOrder
        self.required = required
        self.groups = groups
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)

        // meal_types появились на этапе 1; до миграции берём старое meal_type.
        let rawTypes = try container.decodeIfPresent([String].self, forKey: .mealTypes) ?? []
        let parsedTypes = rawTypes.compactMap(MealType.init(rawValue:))
        if parsedTypes.isEmpty {
            let legacy = try container.decodeIfPresent(String.self, forKey: .mealType)
            mealTypes = [MealType(rawValue: legacy ?? "") ?? .lunch]
        } else {
            mealTypes = MealType.allCases.filter(parsedTypes.contains)
        }

        let rawEnergy = try container.decodeIfPresent(String.self, forKey: .energy)
        energy = Energy(rawValue: rawEnergy ?? "") ?? .normal
        isSafe = try container.decodeIfPresent(Bool.self, forKey: .isSafe) ?? false
        instructions = try container.decodeIfPresent(String.self, forKey: .instructions) ?? ""
        cookTimeMinutes = try container.decodeIfPresent(Int.self, forKey: .cookTimeMinutes) ?? 0
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        required = try container.decodeIfPresent([RecipeIngredient].self, forKey: .required) ?? []
        groups = (try container.decodeIfPresent([IngredientGroup].self, forKey: .groups) ?? [])
            .sorted { $0.sortOrder < $1.sortOrder }
    }
}

extension Int {
    /// «25 мин», «1 ч 10 мин». Ноль — nil.
    var cookTimeLabel: String? {
        guard self > 0 else { return nil }
        let hours = self / 60
        let minutes = self % 60
        switch (hours, minutes) {
        case (0, _): return "\(minutes) мин"
        case (_, 0): return "\(hours) ч"
        default: return "\(hours) ч \(minutes) мин"
        }
    }
}
