import SwiftUI
import WidgetKit

@main
struct NextMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MealsSnapshotFile.widgetKind, provider: NextMealProvider()) { entry in
            NextMealView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Что едим")
        .description("Ближайшее блюдо из плана. Большой размер — весь день.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct NextMealView: View {
    let entry: NextMealEntry
    @Environment(\.widgetFamily) private var family

    private var moment: MealMoment { entry.moment }
    private var isKnown: Bool { entry.snapshot?.covers(moment.day) ?? false }
    private var meal: MealsSnapshot.Meal? { entry.snapshot?.meal(on: moment.day, slot: moment.slot) }

    var body: some View {
        content.widgetURL(tapURL)
    }

    /// Блюдо — его рецепт, пустое место — выбор. В большом у каждой строки своя ссылка,
    /// а мимо строк — «Сегодня».
    private var tapURL: URL? {
        let today = URL(string: "suddenlyhungry://today")
        guard family != .systemLarge, isKnown else { return today }
        guard let meal else { return ChooseMealLink.url(day: moment.day, slot: moment.slot) }
        return meal.recipeId.map(RecipeLink.url) ?? today
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Text("\(shortTitle(moment)): \(meal?.title ?? emptyText(isKnown))")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(shortTitle(moment))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(meal?.title ?? emptyText(isKnown))
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            SmallMealView(title: shortTitle(moment), meal: meal, isKnown: isKnown)
        case .systemLarge:
            DayMealsView(moment: moment, snapshot: isKnown ? entry.snapshot : nil)
        default:
            MediumMealView(moment: moment, meal: meal, isKnown: isKnown)
        }
    }

    /// На экране блокировки мало места: «Ужин», но «Завтра, завтрак».
    private func shortTitle(_ moment: MealMoment) -> String {
        moment.day == DayKey(date: entry.date) ? moment.slot.title : moment.title
    }

    private func emptyText(_ isKnown: Bool) -> String {
        isKnown ? "пока не выбрано" : "откройте приложение"
    }
}

private struct SmallMealView: View {
    let title: String
    let meal: MealsSnapshot.Meal?
    let isKnown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let meal {
                Text(meal.title)
                    .font(.headline)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Spacer(minLength: 0)
                MealDetails(meal: meal, isCompact: true, missingLines: 1)
            } else if isKnown {
                Text("Пока не выбрано")
                    .font(.headline)
                Spacer(minLength: 0)
                // В маленьком размере нажатие одно на весь виджет, поэтому это только вид кнопки.
                ChooseLabel()
            } else {
                NoPlanText()
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MediumMealView: View {
    let moment: MealMoment
    let meal: MealsSnapshot.Meal?
    let isKnown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(moment.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let meal {
                Text(meal.title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Spacer(minLength: 0)
                MealDetails(meal: meal)
            } else if isKnown {
                Text("Пока не выбрано")
                    .font(.title2.weight(.semibold))
                Spacer(minLength: 0)
                ChooseLink(day: moment.day, slot: moment.slot)
            } else {
                NoPlanText()
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct DayMealsView: View {
    let moment: MealMoment
    let snapshot: MealsSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(moment.dayTitle)
                .font(.headline)
                .foregroundStyle(.secondary)
            if let snapshot {
                ForEach(PlanSlot.allCases) { slot in
                    Divider()
                    let meal = snapshot.meal(on: moment.day, slot: slot)
                    if let recipeId = meal?.recipeId {
                        Link(destination: RecipeLink.url(recipeId: recipeId)) {
                            row(slot, meal: meal)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    } else {
                        row(slot, meal: meal)
                    }
                }
            } else {
                NoPlanText()
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ slot: PlanSlot, meal: MealsSnapshot.Meal?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(meal?.title ?? "Пока не выбрано")
                    .font(.body.weight(.medium))
                    .foregroundStyle(meal == nil ? .secondary : .primary)
                    .lineLimit(1)
                if let meal {
                    MealDetails(meal: meal, missingLines: 1)
                }
            }
            if meal == nil {
                Spacer(minLength: 8)
                ChooseLink(day: moment.day, slot: slot)
            }
        }
    }
}

private struct MealDetails: View {
    let meal: MealsSnapshot.Meal
    /// Маленький размер: силы и время на разных строках.
    var isCompact = false
    var missingLines = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(detailLines, id: \.self) { line in
                Text(line)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let missing = meal.missing {
                Text("Купить: \(missing)")
                    .lineLimit(missingLines)
            }
        }
        .font(isCompact ? .caption : .subheadline)
        .foregroundStyle(.secondary)
    }

    private var detailLines: [String] {
        let parts = [meal.detail, meal.timing].compactMap { $0 }
        return isCompact || parts.isEmpty ? parts : [parts.joined(separator: " · ")]
    }
}

private struct ChooseLink: View {
    let day: DayKey
    let slot: PlanSlot

    var body: some View {
        Link(destination: ChooseMealLink.url(day: day, slot: slot)) {
            ChooseLabel()
        }
        .accessibilityLabel("Выбрать \(slot.title.lowercased())")
    }
}

private struct ChooseLabel: View {
    /// `Color.accentColor` в виджете синий, поэтому цвет берём по имени.
    private static let accent = Color("AccentColor")

    var body: some View {
        Text("Выбрать")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Self.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Self.accent.opacity(0.15), in: Capsule())
    }
}

private struct NoPlanText: View {
    var body: some View {
        Text("Откройте Suddenly Hungry, и план появится здесь")
            .font(.body)
            .foregroundStyle(.secondary)
    }
}
