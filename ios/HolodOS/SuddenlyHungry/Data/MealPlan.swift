import Foundation

/// День в календаре телефона без времени: «2026-11-28». В базе это `date`.
struct DayKey: Hashable, Comparable, Sendable, Codable, Identifiable {
    let value: String

    var id: String { value }

    init(_ value: String) {
        self.value = value
    }

    init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        value = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    init(from decoder: Decoder) throws {
        value = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    static var today: DayKey { DayKey(date: Date()) }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool { lhs.value < rhs.value }

    func date(calendar: Calendar = .current) -> Date {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? Date()
    }

    func adding(days: Int, calendar: Calendar = .current) -> DayKey {
        DayKey(date: calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? Date())
    }

    /// «Сегодня», «Завтра», дальше «Понедельник, 1 декабря».
    var title: String {
        let today = DayKey.today
        if self == today { return "Сегодня" }
        if self == today.adding(days: 1) { return "Завтра" }
        let text = Self.formatter.string(from: date())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «Воскресенье, 29 ноября» — без «Сегодня/Завтра».
    var dateTitle: String {
        let text = Self.formatter.string(from: date())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «7 декабря».
    var dayMonthTitle: String {
        Self.dayMonthFormatter.string(from: date())
    }

    private static let dayMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.setLocalizedDateFormatFromTemplate("dMMMM")
        return formatter
    }()

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()
}

/// Слот плана. Перекус в план не ставится.
enum PlanSlot: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast
    case lunch
    case dinner

    var id: String { rawValue }

    var title: String { mealType.title }

    /// «Пока нет ужинов».
    var pluralGenitive: String {
        switch self {
        case .breakfast: "завтраков"
        case .lunch: "обедов"
        case .dinner: "ужинов"
        }
    }

    var mealType: MealType {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        }
    }
}

struct GroupChoice: Equatable, Sendable, Decodable {
    let groupId: UUID
    let productId: UUID?

    init(groupId: UUID, productId: UUID?) {
        self.groupId = groupId
        self.productId = productId
    }

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case productId = "product_id"
    }
}

struct MealPlanEntry: Identifiable, Equatable, Sendable, Decodable {
    let id: UUID
    let plannedDate: DayKey
    let slot: PlanSlot
    let recipeId: UUID?
    let portions: Int
    let leftoverOf: UUID?
    let choices: [GroupChoice]

    var isLeftover: Bool { leftoverOf != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case plannedDate = "planned_date"
        case slot
        case recipeId = "recipe_id"
        case portions
        case leftoverOf = "leftover_of"
        case choices = "meal_plan_group_choices"
    }

    init(
        id: UUID = UUID(),
        plannedDate: DayKey,
        slot: PlanSlot,
        recipeId: UUID?,
        portions: Int = 2,
        leftoverOf: UUID? = nil,
        choices: [GroupChoice] = []
    ) {
        self.id = id
        self.plannedDate = plannedDate
        self.slot = slot
        self.recipeId = recipeId
        self.portions = portions
        self.leftoverOf = leftoverOf
        self.choices = choices
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        plannedDate = try container.decode(DayKey.self, forKey: .plannedDate)
        slot = try container.decode(PlanSlot.self, forKey: .slot)
        recipeId = try container.decodeIfPresent(UUID.self, forKey: .recipeId)
        portions = try container.decodeIfPresent(Int.self, forKey: .portions) ?? 2
        leftoverOf = try container.decodeIfPresent(UUID.self, forKey: .leftoverOf)
        choices = try container.decodeIfPresent([GroupChoice].self, forKey: .choices) ?? []
    }

    func choice(for groupId: UUID) -> UUID? {
        choices.first { $0.groupId == groupId }?.productId
    }
}

/// Вечер дня: от него зависит, какой ужин подберётся.
enum Evening: String, Codable, CaseIterable, Identifiable, Sendable {
    case busy
    case normal
    case free

    var id: String { rawValue }

    var title: String {
        switch self {
        case .busy: "Занят"
        case .normal: "Обычный"
        case .free: "Свободен"
        }
    }

    var symbolName: String {
        switch self {
        case .busy: "moon.zzz"
        case .normal: "moon"
        case .free: "moon.stars"
        }
    }

    /// Какие рецепты подходят на ужин в такой вечер.
    var allowedDinnerEnergy: Set<Energy> {
        switch self {
        case .busy: [.autopilot]
        case .normal: [.autopilot, .normal]
        case .free: [.autopilot, .normal, .resource]
        }
    }
}

struct PlanDay: Equatable, Sendable, Decodable {
    let day: DayKey
    let evening: Evening

    enum CodingKeys: String, CodingKey {
        case day
        case evening
    }

    init(day: DayKey, evening: Evening) {
        self.day = day
        self.evening = evening
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        day = try container.decode(DayKey.self, forKey: .day)
        let raw = try container.decodeIfPresent(String.self, forKey: .evening)
        evening = Evening(rawValue: raw ?? "") ?? .normal
    }
}
