import Foundation

/// План на ближайшие дни в готовом для виджета виде. Приложение и виджет хранят его
/// в общей папке: без сети виджет показывает последнее известное.
struct MealsSnapshot: Codable, Equatable, Sendable {
    struct Meal: Codable, Equatable, Sendable {
        let day: DayKey
        let slot: PlanSlot
        let title: String
        /// Что открыть по нажатию. nil — рецепт удалён.
        let recipeId: UUID?
        /// «На автопилоте», «Остатки вчерашнего ужина».
        let detail: String?
        /// «25 мин · на 4 порции».
        let timing: String?
        /// «сметана, крупа». Пусто — всё дома.
        let missing: String?
    }

    /// На сколько дней вперёд хватает сохранённого плана без сети.
    static let dayCount = 7

    let firstDay: DayKey
    let lastDay: DayKey
    let meals: [Meal]

    func meal(on day: DayKey, slot: PlanSlot) -> Meal? {
        meals.first { $0.day == day && $0.slot == slot }
    }

    /// Знаем ли мы план на этот день. Не знаем — нельзя говорить «не выбрано».
    func covers(_ day: DayKey) -> Bool {
        firstDay <= day && day <= lastDay
    }

    static func make(
        today: DayKey,
        entries: [MealPlanEntry],
        recipes: [Recipe],
        context: RecipeStatusContext
    ) -> MealsSnapshot {
        let lastDay = today.adding(days: dayCount - 1)
        let recipesById = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let meals = entries
            .filter { today <= $0.plannedDate && $0.plannedDate <= lastDay }
            .map { entry in
                meal(for: entry, recipe: entry.recipeId.flatMap { recipesById[$0] }, context: context)
            }
        return MealsSnapshot(firstDay: today, lastDay: lastDay, meals: meals)
    }

    private static func meal(for entry: MealPlanEntry, recipe: Recipe?, context: RecipeStatusContext) -> Meal {
        var detail: String?
        var timing: String?
        var missing: String?
        if entry.isLeftover {
            detail = "Остатки вчерашнего ужина"
        } else if let recipe {
            detail = recipe.energy.title
            let parts = [recipe.cookTimeMinutes.cookTimeLabel, entry.portions == 4 ? "на 4 порции" : nil]
                .compactMap { $0 }
            timing = parts.isEmpty ? nil : parts.joined(separator: " · ")
            let names = PlanChoices.missingProducts(for: recipe, entry: entry, in: context).map(\.name)
            missing = names.isEmpty ? nil : names.joined(separator: ", ")
        }
        return Meal(
            day: entry.plannedDate,
            slot: entry.slot,
            title: recipe?.title ?? "Рецепт удалён",
            recipeId: recipe?.id,
            detail: detail,
            timing: timing,
            missing: missing
        )
    }
}

/// Какой приём пищи показывает виджет. Часы одинаковые каждый день.
struct MealMoment: Equatable, Sendable {
    let day: DayKey
    let slot: PlanSlot
    /// «Сегодня» или «Завтра» — относительно момента показа, а не текущего времени:
    /// виджет рисуется заранее.
    let dayTitle: String

    var title: String { "\(dayTitle), \(slot.title.lowercased())" }

    static let lunchHour = 11
    static let dinnerHour = 16
    static let tomorrowHour = 21

    static func at(_ date: Date, calendar: Calendar = .current) -> MealMoment {
        let today = DayKey(date: date, calendar: calendar)
        switch calendar.component(.hour, from: date) {
        case ..<lunchHour: return MealMoment(day: today, slot: .breakfast, dayTitle: "Сегодня")
        case ..<dinnerHour: return MealMoment(day: today, slot: .lunch, dayTitle: "Сегодня")
        case ..<tomorrowHour: return MealMoment(day: today, slot: .dinner, dayTitle: "Сегодня")
        default:
            return MealMoment(
                day: today.adding(days: 1, calendar: calendar), slot: .breakfast, dayTitle: "Завтра"
            )
        }
    }

    /// Сейчас и все моменты смены на двое суток вперёд. Полночь — чтобы «Завтра» стало «Сегодня».
    static func timelineDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: now)
        let switches = (0...2).flatMap { offset -> [Date] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return [] }
            return [0, lunchHour, dinnerHour, tomorrowHour].compactMap {
                calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day)
            }
        }
        return [now] + switches.filter { $0 > now }
    }

    /// Когда снова сходить за планом: днём раз в полчаса, ночью — в 6 утра.
    static func nextRefresh(after now: Date, calendar: Calendar = .current) -> Date {
        let hour = calendar.component(.hour, from: now)
        if (6..<23).contains(hour) { return now.addingTimeInterval(30 * 60) }
        return calendar.nextDate(
            after: now, matching: DateComponents(hour: 6, minute: 0), matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(30 * 60)
    }
}

/// `suddenlyhungry://recipe?id=…` — открыть рецепт блюда из виджета.
enum RecipeLink {
    static func url(recipeId: UUID) -> URL {
        URL(string: "suddenlyhungry://recipe?id=\(recipeId.uuidString)")!
    }

    static func parse(_ url: URL) -> UUID? {
        guard url.host == "recipe" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "id" }?.value.flatMap(UUID.init(uuidString:))
    }
}

/// `suddenlyhungry://choose?day=2026-12-24&slot=dinner` — выбрать блюдо в пустое место плана.
enum ChooseMealLink {
    static func url(day: DayKey, slot: PlanSlot) -> URL {
        URL(string: "suddenlyhungry://choose?day=\(day.value)&slot=\(slot.rawValue)")!
    }

    /// Прошедший день не принимаем: виджет мог устареть.
    static func parse(_ url: URL, today: DayKey) -> (day: DayKey, slot: PlanSlot)? {
        guard url.host == "choose",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let day = items.first(where: { $0.name == "day" })?.value,
              day.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil,
              let slot = items.first(where: { $0.name == "slot" })?.value.flatMap(PlanSlot.init(rawValue:)),
              DayKey(day) >= today
        else { return nil }
        return (DayKey(day), slot)
    }
}
