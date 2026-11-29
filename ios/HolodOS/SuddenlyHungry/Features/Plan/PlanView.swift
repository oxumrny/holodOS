import SwiftUI

/// Куда ставим блюдо из выбора рецепта.
struct PlanTarget: Identifiable, Hashable {
    let day: DayKey
    let slot: PlanSlot

    var id: String { "\(day.value)-\(slot.rawValue)" }
}

struct PlanView: View {
    @Bindable var store: PlanStore

    @State private var chooserTarget: PlanTarget?
    @State private var errorMessage: String?
    @State private var isAddingDay = false
    @State private var isSuggesting = false
    @State private var notice: String?

    var body: some View {
        List {
            noEnergySection

            if store.hasEmptySlots {
                Section {
                    Button {
                        suggest()
                    } label: {
                        HStack {
                            Label("Предложить блюда", systemImage: "wand.and.stars")
                            Spacer()
                            if isSuggesting { ProgressView() }
                        }
                    }
                    .disabled(isSuggesting)
                } footer: {
                    Text("Пустые места заполнятся по силам и вечеру. То, что уже стоит, не изменится.")
                }
            }

            ForEach(Array(store.days.enumerated()), id: \.element) { index, day in
                Section {
                    ForEach(PlanSlot.allCases) { slot in
                        slotRow(day: day, slot: slot)
                    }
                } header: {
                    dayHeader(day)
                } footer: {
                    if index == 0 {
                        Text("Смахните блюдо вправо: перенести или другой вариант. Долгое нажатие — все действия.")
                    }
                }
            }

            Section {
                Button {
                    addDay()
                } label: {
                    Label("Продлить на день", systemImage: "calendar.badge.plus")
                }
                .disabled(isAddingDay)
            }
        }
        .overlay {
            if store.isLoading {
                ProgressView()
            }
        }
        .navigationTitle("План")
        .navigationDestination(for: UUID.self) { entryId in
            PlanEntryView(store: store, entryId: entryId)
        }
        .sheet(item: $chooserTarget) { target in
            RecipeChooserView(store: store, target: target)
        }
        .alert(
            "Готово",
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
        ) {
            Button("Хорошо", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .alert(
            "Не получилось",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task { await store.load() }
        .refreshable {
            await store.refresh()
            await store.recipes.refresh()
        }
    }

    @ViewBuilder
    private func slotRow(day: DayKey, slot: PlanSlot) -> some View {
        if let entry = store.entry(on: day, slot: slot) {
            NavigationLink(value: entry.id) {
                PlanSlotRow(
                    slot: slot,
                    recipe: store.recipe(for: entry),
                    entry: entry,
                    missing: store.missingProducts(for: entry),
                    repeatedBase: store.repeatedBase(for: entry)
                )
            }
            .swipeActions(edge: .leading) {
                Button {
                    run { try await store.postpone(entry) }
                } label: {
                    Label("Перенести", systemImage: "arrow.turn.down.right")
                }
                .tint(.indigo)
                if !entry.isLeftover {
                    Button {
                        alternative(for: entry)
                    } label: {
                        Label("Другой", systemImage: "shuffle")
                    }
                    .tint(.teal)
                }
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    run { try await store.remove(entry) }
                } label: {
                    Label("Убрать", systemImage: "minus.circle")
                }
            }
            .contextMenu {
                if !entry.isLeftover {
                    Button {
                        alternative(for: entry)
                    } label: {
                        Label("Другой вариант", systemImage: "shuffle")
                    }
                    Button {
                        chooserTarget = PlanTarget(day: day, slot: slot)
                    } label: {
                        Label("Выбрать из списка", systemImage: "list.bullet")
                    }
                }
                Button {
                    run { try await store.postpone(entry) }
                } label: {
                    Label("Перенести на день", systemImage: "arrow.turn.down.right")
                }
                if slot == .dinner {
                    Button {
                        run { try await store.setPortions(entry, to: entry.portions == 4 ? 2 : 4) }
                    } label: {
                        Label(
                            entry.portions == 4 ? "На 2 порции" : "На 4 порции — обед на завтра",
                            systemImage: "takeoutbag.and.cup.and.straw"
                        )
                    }
                }
                Button(role: .destructive) {
                    run { try await store.remove(entry) }
                } label: {
                    Label("Убрать", systemImage: "minus.circle")
                }
            }
        } else {
            Button {
                chooserTarget = PlanTarget(day: day, slot: slot)
            } label: {
                HStack {
                    Text(slot.title)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Выбрать")
                        .foregroundStyle(Color.accentColor)
                }
                .contentShape(Rectangle())
            }
            .tint(.primary)
        }
    }

    /// «Нет сил?» — перекусы, которые можно съесть прямо сейчас.
    /// Если перекусов-рецептов нет совсем, блока нет: ничего не требуем.
    @ViewBuilder
    private var noEnergySection: some View {
        let snacks = store.recipes.recipes.filter { $0.mealTypes.contains(.snack) }
        let ready = snacks.filter { store.recipes.evaluation(for: $0).status == .ready }
        if !snacks.isEmpty {
            Section {
                if ready.isEmpty {
                    Text("Сейчас под рукой ничего нет. Продукты для перекусов уже в покупках с пометкой «для запаса».")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ready) { recipe in
                        NavigationLink {
                            RecipeDetailView(store: store.recipes, recipeId: recipe.id)
                        } label: {
                            RecipeRowView(recipe: recipe, evaluation: store.recipes.evaluation(for: recipe))
                        }
                    }
                }
            } header: {
                Label("Нет сил?", systemImage: "leaf")
            }
        }
    }

    private func dayHeader(_ day: DayKey) -> some View {
        let evening = store.evening(on: day)
        return HStack {
            Text(day.title)
            Spacer()
            Menu {
                Picker("Вечер", selection: Binding(
                    get: { evening },
                    set: { newValue in run { try await store.setEvening(newValue, on: day) } }
                )) {
                    ForEach(Evening.allCases) { option in
                        Label(option.title, systemImage: option.symbolName).tag(option)
                    }
                }
            } label: {
                Label("Вечер: \(evening.title.lowercased())", systemImage: evening.symbolName)
                    .font(.footnote)
            }
            .textCase(nil)
        }
    }

    private func suggest() {
        isSuggesting = true
        run {
            defer { isSuggesting = false }
            let count = try await store.suggestEmpty()
            if count == 0 {
                notice = "Подходящих рецептов не нашлось. Проверьте, какие приёмы пищи отмечены в рецептах."
            }
        }
    }

    private func alternative(for entry: MealPlanEntry) {
        run {
            let replaced = try await store.replaceWithAlternative(entry)
            if !replaced {
                notice = "Других подходящих рецептов для этого места нет."
            }
        }
    }

    private func addDay() {
        isAddingDay = true
        run {
            defer { isAddingDay = false }
            try await store.addDay()
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct PlanSlotRow: View {
    let slot: PlanSlot
    let recipe: Recipe?
    let entry: MealPlanEntry
    let missing: [Product]
    var repeatedBase: Product? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(slot.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(recipe?.title ?? "Рецепт удалён")
                    .foregroundStyle(recipe == nil ? .secondary : .primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let recipe, !entry.isLeftover {
                EnergyIcon(energy: recipe.energy)
                    .accessibilityLabel(recipe.energy.title)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String? {
        if entry.isLeftover {
            return "Остатки вчерашнего ужина"
        }
        var parts: [String] = []
        if let repeatedBase {
            parts.append("Второй раз за день \(repeatedBase.name) — можно взять другой вариант")
        }
        if entry.portions == 4 {
            parts.append("На 4 порции")
        }
        if !missing.isEmpty {
            parts.append("Купить: " + missing.map(\.name).joined(separator: ", "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
