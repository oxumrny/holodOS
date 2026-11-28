import Foundation

/// Редактируемая копия рецепта. Сломанные слоты (удалённые продукты) в черновик
/// не попадают: при сохранении они исчезают, а редактор об этом предупреждает.
struct RecipeDraft: Equatable {
    struct Ingredient: Identifiable, Equatable {
        let id = UUID()
        let productId: UUID
        let name: String
        var amountNote: String
    }

    struct Group: Identifiable, Equatable {
        let id = UUID()
        var label: String
        var options: [Ingredient]
    }

    var recipeId: UUID?
    var title = ""
    var mealTypes: Set<MealType> = [.lunch]
    var energy: Energy = .normal
    var isSafe = false
    var cookTimeMinutes = 0
    var instructions = ""
    var required: [Ingredient] = []
    var groups: [Group] = []
    /// Сколько сломанных слотов уберёт сохранение.
    private(set) var droppedBrokenSlots = 0

    var isNew: Bool { recipeId == nil }

    init() {}

    init(recipe: Recipe, context: RecipeStatusContext) {
        recipeId = recipe.id
        title = recipe.title
        mealTypes = Set(recipe.mealTypes)
        energy = recipe.energy
        isSafe = recipe.isSafe
        cookTimeMinutes = recipe.cookTimeMinutes
        instructions = recipe.instructions

        func draftIngredient(_ ingredient: RecipeIngredient) -> Ingredient? {
            guard context.availability(of: ingredient) != .deleted,
                  let productId = ingredient.productId,
                  let product = context.product(for: ingredient)
            else { return nil }
            return Ingredient(productId: productId, name: product.name, amountNote: ingredient.amountNote)
        }

        required = recipe.required.compactMap(draftIngredient)
        groups = recipe.groups.map { group in
            Group(label: group.label, options: group.options.compactMap(draftIngredient))
        }

        let allSlots = recipe.required.count + recipe.groups.reduce(0) { $0 + $1.options.count }
        let keptSlots = required.count + groups.reduce(0) { $0 + $1.options.count }
        droppedBrokenSlots = allSlots - keptSlots
    }

    /// Продукты, уже стоящие в рецепте: второй раз их добавить нельзя.
    var usedProductIds: Set<UUID> {
        Set(required.map(\.productId) + groups.flatMap { $0.options.map(\.productId) })
    }

    /// Те же правила, что у `save_recipe` в базе. Проверяем заранее, чтобы ответить сразу.
    var validationMessage: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Введите название рецепта"
        }
        if mealTypes.isEmpty {
            return "Выберите хотя бы один приём пищи"
        }
        for group in groups {
            let label = group.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty {
                return "Укажите название группы"
            }
            if Set(group.options.map(\.productId)).count < 2 {
                return "В группе «\(label)» нужно минимум 2 продукта"
            }
        }
        if required.isEmpty && groups.isEmpty {
            return "Добавьте обязательные ингредиенты или группу «одно из» с двумя продуктами"
        }
        return nil
    }
}
