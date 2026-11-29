import Foundation

/// Почему продукт нужен купить. Приходит из `product_needs_v` (Suddenly Hungry).
struct ProductNeed: Decodable, Equatable, Sendable {
    enum Reason: String, Decodable, Sendable {
        case mealPlan = "meal_plan"
        case snackStock = "snack_stock"
    }

    let productId: UUID
    let reason: Reason
    /// «2026-11-30» — к какому дню нужен продукт.
    let neededBy: String?
    let recipeTitles: String

    enum CodingKeys: String, CodingKey {
        case productId = "product_id"
        case reason
        case neededBy = "needed_by"
        case recipeTitles = "recipe_titles"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        productId = try container.decode(UUID.self, forKey: .productId)
        reason = try container.decode(Reason.self, forKey: .reason)
        neededBy = try container.decodeIfPresent(String.self, forKey: .neededBy)
        recipeTitles = try container.decodeIfPresent(String.self, forKey: .recipeTitles) ?? ""
    }

    /// «для рациона · к вторнику», «для рациона · сегодня», «для запаса».
    var label: String {
        switch reason {
        case .snackStock:
            return "для запаса"
        case .mealPlan:
            guard let when = whenLabel else { return "для рациона" }
            return "для рациона · \(when)"
        }
    }

    /// «к вторнику» / «сегодня» / «на завтра»; для прошедших дат — nil.
    var whenLabel: String? {
        guard let date = neededByDate else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = calendar.dateComponents([.day], from: today, to: date).day ?? 0
        switch days {
        case ..<0: return nil
        case 0: return "сегодня"
        case 1: return "на завтра"
        default: return "к " + Self.weekdayDative(for: date)
        }
    }

    var neededByDate: Date? {
        guard let neededBy else { return nil }
        let parts = neededBy.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func weekdayDative(for date: Date) -> String {
        // Дательный падеж: «к понедельнику», «к среде».
        let names = ["воскресенью", "понедельнику", "вторнику", "среде", "четвергу", "пятнице", "субботе"]
        let weekday = Calendar.current.component(.weekday, from: date)
        return names[(weekday - 1) % 7]
    }
}
