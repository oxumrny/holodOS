import SwiftUI

/// Фильтр списка: все рецепты или один приём пищи.
private enum MealFilter: Hashable {
    case all
    case meal(MealType)

    var title: String {
        switch self {
        case .all: "Все"
        case let .meal(type): type.title
        }
    }
}

struct RecipesListView: View {
    @Bindable var store: RecipesStore

    @State private var searchText = ""
    @State private var filter: MealFilter = .all
    @State private var editorDraft: RecipeDraft?

    var body: some View {
        List {
            Section {
                filterPicker
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            .listSectionSpacing(.compact)

            ForEach(RecipeStatus.allCases, id: \.self) { status in
                let rows = rows(for: status)
                if !rows.isEmpty {
                    Section(status.sectionTitle) {
                        ForEach(rows, id: \.recipe.id) { row in
                            NavigationLink(value: row.recipe.id) {
                                RecipeRowView(recipe: row.recipe, evaluation: row.evaluation)
                            }
                        }
                    }
                }
            }
        }
        .overlay { emptyState }
        .navigationTitle("Рецепты")
        .navigationDestination(for: UUID.self) { recipeId in
            RecipeDetailView(store: store, recipeId: recipeId)
        }
        .searchable(text: $searchText, prompt: "Название рецепта")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    BasesView(store: store)
                } label: {
                    Label("Основы", systemImage: "square.stack.3d.up")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    var draft = RecipeDraft()
                    if case let .meal(type) = filter {
                        draft.mealTypes = [type]
                    }
                    editorDraft = draft
                } label: {
                    Label("Новый рецепт", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editorDraft) { draft in
            RecipeEditorView(store: store, draft: draft)
        }
        .task { await store.load() }
        .refreshable { await store.refresh() }
    }

    private var filterPicker: some View {
        Picker("Приём пищи", selection: $filter) {
            Text(MealFilter.all.title).tag(MealFilter.all)
            ForEach(MealType.allCases) { type in
                Text(type.title).tag(MealFilter.meal(type))
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var emptyState: some View {
        if store.isLoading {
            ProgressView()
        } else if let message = store.errorMessage, store.recipes.isEmpty {
            ContentUnavailableView {
                Label("Не загрузилось", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Повторить") { Task { await store.load() } }
            }
        } else if store.recipes.isEmpty {
            ContentUnavailableView(
                "Рецептов пока нет",
                systemImage: "fork.knife",
                description: Text("Добавьте первый кнопкой «+».")
            )
        } else if filteredRecipes.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private var filteredRecipes: [Recipe] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.recipes.filter { recipe in
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case let .meal(type): matchesFilter = recipe.mealTypes.contains(type)
            }
            let matchesSearch = query.isEmpty || recipe.title.lowercased().contains(query)
            return matchesFilter && matchesSearch
        }
    }

    private func rows(for status: RecipeStatus) -> [(recipe: Recipe, evaluation: RecipeEvaluation)] {
        filteredRecipes
            .map { ($0, store.evaluation(for: $0)) }
            .filter { $0.1.status == status }
            .sorted { left, right in
                if left.1.missingProducts.count + left.1.missingGroupLabels.count
                    != right.1.missingProducts.count + right.1.missingGroupLabels.count {
                    return left.1.missingProducts.count + left.1.missingGroupLabels.count
                        < right.1.missingProducts.count + right.1.missingGroupLabels.count
                }
                return left.0.title.localizedCompare(right.0.title) == .orderedAscending
            }
            .map { (recipe: $0.0, evaluation: $0.1) }
    }
}

extension RecipeDraft: Identifiable {
    var id: UUID { recipeId ?? Self.newDraftId }
    private static let newDraftId = UUID()
}
