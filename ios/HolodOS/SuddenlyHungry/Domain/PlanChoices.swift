import Foundation

enum PlanChoices {
    /// Вариант в каждой группе «одно из» при постановке в план:
    /// сначала тот, что дома, потом мастхэв, потом купленный последним.
    static func defaults(for recipe: Recipe, in context: RecipeStatusContext) -> [UUID: UUID] {
        var result: [UUID: UUID] = [:]
        for group in recipe.groups {
            let candidates = group.options.compactMap { option -> Product? in
                guard context.availability(of: option) != .deleted else { return nil }
                return context.product(for: option)
            }
            if let pick = preferred(candidates) {
                result[group.id] = pick.id
            }
        }
        return result
    }

    static func preferred(_ products: [Product]) -> Product? {
        products.min { left, right in
            rank(left) < rank(right)
        }
    }

    private static func rank(_ product: Product) -> (Int, Int, TimeInterval) {
        (
            product.isAtHome ? 0 : 1,
            product.isFavorite ? 0 : 1,
            -(product.finishedAt?.timeIntervalSince1970 ?? 0)
        )
    }

    /// Чего не хватает для блюда в плане. В группе считается выбранный вариант,
    /// но если дома есть другой вариант этой группы — группа закрыта.
    static func missingProducts(
        for recipe: Recipe,
        entry: MealPlanEntry,
        in context: RecipeStatusContext
    ) -> [Product] {
        let evaluation = RecipeEvaluator.evaluate(recipe, in: context)
        var missing = evaluation.missingProducts

        for group in recipe.groups {
            let hasOptionAtHome = group.options.contains { context.availability(of: $0) == .atHome }
            guard !hasOptionAtHome else { continue }

            let chosenId = entry.choice(for: group.id)
            let chosen = group.options.first { $0.productId == chosenId && chosenId != nil }
                ?? group.options.first { context.availability(of: $0) != .deleted }
            if let chosen, let product = context.product(for: chosen) {
                missing.append(product)
            }
        }
        return missing
    }
}
