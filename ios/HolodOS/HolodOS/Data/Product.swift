import Foundation

enum ProductStatus: String, Codable, Sendable {
    case active
    case finished
}

struct Product: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let status: ProductStatus
    let category: String
    let isFavorite: Bool
    let isPaused: Bool
    /// «Основа»: крупа или гарнир. Размечается в Suddenly Hungry.
    let isBase: Bool
    let createdAt: Date
    let finishedAt: Date?
    /// «До завтра»: до этого момента продукт спрятан из покупок. Прошло — снова виден.
    let snoozedUntil: Date?
    /// «Заканчивается»: с какого момента отмечен. Продукт ещё дома, но виден и в покупках.
    let lowSince: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case status
        case category
        case isFavorite = "is_favorite"
        case isPaused = "is_paused"
        case isBase = "is_base"
        case createdAt = "created_at"
        case finishedAt = "finished_at"
        case snoozedUntil = "snoozed_until"
        case lowSince = "low_since"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        status = try container.decode(ProductStatus.self, forKey: .status)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "прочее"
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        isBase = try container.decodeIfPresent(Bool.self, forKey: .isBase) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        finishedAt = try container.decodeIfPresent(Date.self, forKey: .finishedAt)
        // Колонки может ещё не быть в базе — тогда продукт просто не отложен.
        snoozedUntil = try container.decodeIfPresent(Date.self, forKey: .snoozedUntil)
        lowSince = try container.decodeIfPresent(Date.self, forKey: .lowSince)
    }

    init(
        id: UUID,
        name: String,
        status: ProductStatus,
        category: String = "прочее",
        isFavorite: Bool = false,
        isPaused: Bool = false,
        isBase: Bool = false,
        createdAt: Date = Date(),
        finishedAt: Date? = nil,
        snoozedUntil: Date? = nil,
        lowSince: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.category = category
        self.isFavorite = isFavorite
        self.isPaused = isPaused
        self.isBase = isBase
        self.createdAt = createdAt
        self.finishedAt = finishedAt
        self.snoozedUntil = snoozedUntil
        self.lowSince = lowSince
    }

    func with(snoozedUntil: Date?) -> Product {
        Product(
            id: id, name: name, status: status, category: category,
            isFavorite: isFavorite, isPaused: isPaused, isBase: isBase,
            createdAt: createdAt, finishedAt: finishedAt, snoozedUntil: snoozedUntil,
            lowSince: lowSince
        )
    }

    func with(lowSince: Date?) -> Product {
        Product(
            id: id, name: name, status: status, category: category,
            isFavorite: isFavorite, isPaused: isPaused, isBase: isBase,
            createdAt: createdAt, finishedAt: finishedAt, snoozedUntil: snoozedUntil,
            lowSince: lowSince
        )
    }

    /// Отложен «до завтра» и утро ещё не наступило.
    func isSnoozed(at now: Date = Date()) -> Bool {
        guard let snoozedUntil else { return false }
        return snoozedUntil > now
    }

    var isVisibleInMainList: Bool { !isPaused }

    /// «Заканчивается»: дома, не отложен, отмечен «почти».
    var isLowStock: Bool { lowSince != nil && isAtHome }

    /// Дома: в холодосе и не отложен. Отложенный продукт для рецептов считается «нет дома».
    var isAtHome: Bool { status == .active && !isPaused }
}

extension Array where Element == Product {
    func visibleInMainList() -> [Product] { filter(\.isVisibleInMainList) }
    func pausedOnly() -> [Product] { filter(\.isPaused) }
}

/// Когда возвращается продукт, отложенный «до завтра».
enum SnoozeMorning {
    static let hour = 5

    /// 05:00 следующего календарного дня. Отложенное ночью (в 01:00) возвращается
    /// не через пару часов, а утром следующего дня.
    static func next(after now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let morningDay = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: morningDay) ?? morningDay
    }
}

enum CategoryOrder {
    static let `default`: [String] = [
        "молочка",
        "овощи и фрукты",
        "мясо и рыба",
        "бакалея",
        "напитки",
        "заморозка",
        "бытовая химия",
        "прочее",
    ]
}

/// Список категорий для выбора в листе «Продукт».
enum ProductCategories {
    /// Восемь основных в порядке покупок, дальше по алфавиту остальные, что уже встречаются.
    static func list(existing: [String]) -> [String] {
        let known = Set(CategoryOrder.default)
        let extra = Set(existing)
            .filter { !known.contains($0) && !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted()
        return CategoryOrder.default + extra
    }
}

/// «в 1 блюде», «в 3 блюдах», «в 21 блюде».
enum DishCountWording {
    static func inDishes(_ count: Int) -> String {
        let mod10 = count % 10
        let mod100 = count % 100
        let word = (mod10 == 1 && mod100 != 11) ? "блюде" : "блюдах"
        return "в \(count) \(word)"
    }
}
