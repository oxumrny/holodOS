import SwiftUI

/// Рецепт, открытый из виджета. Отдельный тип: `UUID` на этом экране — блюдо плана.
struct RecipeRoute: Hashable {
    let recipeId: UUID
}

/// Стартовый экран: утренняя карточка, блюда на сегодня, «Нет сил?».
/// Устроен одинаково каждый день.
struct TodayView: View {
    @Bindable var store: PlanStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var chooserTarget: PlanTarget?
    @State private var answering: Set<UUID> = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if !store.morningEntries.isEmpty {
                morningCard
            }

            Section {
                ForEach(PlanSlot.allCases) { slot in
                    slotRow(slot)
                }
            } header: {
                Text(DayKey.today.dateTitle)
            }

            NoEnergySection(recipes: store.recipes)
        }
        .navigationTitle("Сегодня")
        .navigationDestination(for: UUID.self) { entryId in
            PlanEntryView(store: store, entryId: entryId)
        }
        .navigationDestination(for: RecipeRoute.self) { route in
            RecipeDetailView(store: store.recipes, recipeId: route.recipeId)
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
        .task {
            await store.load()
            await store.prepareMorning()
        }
        .refreshable {
            await store.refresh()
            await store.recipes.refresh()
        }
        // Новый день, пока приложение было свёрнуто: заново спрашиваем про вчера.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await store.refresh()
                await store.prepareMorning()
            }
        }
    }

    // MARK: - Утренняя карточка

    private var morningCard: some View {
        Section {
            ForEach(store.morningEntries) { entry in
                VStack(alignment: .leading, spacing: 10) {
                    Text("Вчерашний \(entry.slot.title.lowercased()) получился?")
                        .font(.headline)
                    Text(store.recipe(for: entry)?.title ?? "Блюдо")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("Да") { answer(entry, cooked: true) }
                            .buttonStyle(.borderedProminent)
                        Button("Перенести на сегодня") { answer(entry, cooked: false) }
                            .buttonStyle(.bordered)
                    }
                    .disabled(answering.contains(entry.id))
                }
                .padding(.vertical, 4)
            }
        } footer: {
            Text("Если не ответить, будет считаться, что получилось.")
        }
    }

    private func answer(_ entry: MealPlanEntry, cooked: Bool) {
        answering.insert(entry.id)
        Task {
            defer { answering.remove(entry.id) }
            do {
                try await store.answerMorning(entry, cooked: cooked)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Блюда дня

    @ViewBuilder
    private func slotRow(_ slot: PlanSlot) -> some View {
        let day = DayKey.today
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
}
