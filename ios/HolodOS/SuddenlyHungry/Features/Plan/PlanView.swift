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

    var body: some View {
        List {
            ForEach(Array(store.days.enumerated()), id: \.element) { index, day in
                Section {
                    ForEach(PlanSlot.allCases) { slot in
                        slotRow(day: day, slot: slot)
                    }
                } header: {
                    Text(day.title)
                } footer: {
                    if index == 0 {
                        Text("Смахните блюдо вправо, чтобы перенести на день. Долгое нажатие — другие действия.")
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
                    missing: store.missingProducts(for: entry)
                )
            }
            .swipeActions(edge: .leading) {
                Button {
                    run { try await store.postpone(entry) }
                } label: {
                    Label("Перенести", systemImage: "arrow.turn.down.right")
                }
                .tint(.indigo)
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
                        chooserTarget = PlanTarget(day: day, slot: slot)
                    } label: {
                        Label("Заменить", systemImage: "arrow.triangle.2.circlepath")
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
        if entry.portions == 4 {
            parts.append("На 4 порции")
        }
        if !missing.isEmpty {
            parts.append("Купить: " + missing.map(\.name).joined(separator: ", "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
