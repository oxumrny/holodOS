import Foundation

/// Сколько дней видно в плане. Счётчик живёт в телефоне, блюда — в базе.
/// Блюда за счётчиком не удаляются: их дни просто не показываются, внизу — подпись.
enum PlanHorizon {
    static let defaultCount = 3
    static let minCount = 1
    static let maxCount = 14

    /// Верхняя граница растёт, если блюда уже стоят дальше двух недель, — чтобы их можно было открыть.
    static func range(today: DayKey, plannedDates: [DayKey]) -> ClosedRange<Int> {
        minCount...max(maxCount, countToShow(today: today, plannedDates: plannedDates))
    }

    /// Сегодня и ещё `count - 1` дней.
    static func days(from today: DayKey, count: Int) -> [DayKey] {
        (0..<max(count, minCount)).map { today.adding(days: $0) }
    }

    /// Блюда после последнего видимого дня.
    static func hiddenDates(_ plannedDates: [DayKey], lastVisible: DayKey) -> [DayKey] {
        plannedDates.filter { $0 > lastVisible }.sorted()
    }

    /// Сколько дней нужно, чтобы стало видно всё, что стоит в плане.
    static func countToShow(today: DayKey, plannedDates: [DayKey]) -> Int {
        guard let last = plannedDates.max(), last >= today else { return minCount }
        var count = 1
        var day = today
        while day < last {
            day = day.adding(days: 1)
            count += 1
        }
        return count
    }

    /// «1 день», «3 дня», «5 дней».
    static func daysText(_ count: Int) -> String {
        "\(count) \(plural(count, one: "день", few: "дня", many: "дней"))"
    }

    /// «1 блюдо», «2 блюда», «5 блюд».
    static func mealsText(_ count: Int) -> String {
        "\(count) \(plural(count, one: "блюдо", few: "блюда", many: "блюд"))"
    }

    static func plural(_ count: Int, one: String, few: String, many: String) -> String {
        let tens = count % 100
        let units = count % 10
        if (11...14).contains(tens) { return many }
        switch units {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }
}
