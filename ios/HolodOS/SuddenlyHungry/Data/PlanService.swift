import Foundation
import Supabase

struct PlanService: Sendable {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseManager.client) {
        self.client = client
    }

    /// Запланированные блюда с даты `from` и дальше.
    func fetchEntries(from day: DayKey) async throws -> [MealPlanEntry] {
        do {
            return try await client
                .from("meal_plan_entries")
                .select("*, meal_plan_group_choices (group_id, product_id)")
                .eq("status", value: "planned")
                .gte("planned_date", value: day.value)
                .order("planned_date")
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Вчерашние обед и ужин, на которые ещё не ответили (для утренней карточки).
    func fetchUnansweredMeals(on day: DayKey) async throws -> [MealPlanEntry] {
        do {
            return try await client
                .from("meal_plan_entries")
                .select("*, meal_plan_group_choices (group_id, product_id)")
                .eq("status", value: "planned")
                .eq("planned_date", value: day.value)
                .in("slot", values: [PlanSlot.lunch.rawValue, PlanSlot.dinner.rawValue])
                .is("leftover_of", value: nil)
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Карточка достаётся тому, кто первым открыл приложение в этот день.
    func claimMorningCard(today: DayKey) async throws -> Bool {
        do {
            return try await client
                .rpc("claim_morning_card", params: TodayParams(today: today.value))
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// «Не ответили — считаем приготовленным» для всего, что уже не спросят.
    func settlePastMeals(today: DayKey) async throws {
        do {
            try await client
                .rpc("settle_past_meals", params: TodayParams(today: today.value))
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func markCooked(entryId: UUID) async throws {
        do {
            try await client
                .rpc("mark_meal_cooked", params: CookedParams(entryId: entryId))
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func fetchDays(from day: DayKey) async throws -> [PlanDay] {
        do {
            return try await client
                .from("plan_days")
                .select("day, evening")
                .gte("day", value: day.value)
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func planMeal(day: DayKey, slot: PlanSlot, recipeId: UUID, choices: [UUID: UUID]) async throws {
        let params = PlanMealParams(
            date: day.value,
            slot: slot.rawValue,
            recipeId: recipeId,
            choices: choices.map { PlanMealParams.Choice(groupId: $0.key, productId: $0.value) }
        )
        do {
            let _: UUID = try await client.rpc("plan_meal", params: params).execute().value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func postpone(entryId: UUID, today: DayKey) async throws {
        do {
            try await client
                .rpc("postpone_meal", params: PostponeParams(entryId: entryId, today: today.value))
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func setPortions(entryId: UUID, portions: Int) async throws {
        do {
            try await client
                .rpc("set_meal_portions", params: PortionsParams(entryId: entryId, portions: portions))
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func remove(entryId: UUID) async throws {
        do {
            try await client
                .from("meal_plan_entries")
                .delete()
                .eq("id", value: entryId.uuidString)
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func setChoice(entryId: UUID, groupId: UUID, productId: UUID) async throws {
        do {
            try await client
                .from("meal_plan_group_choices")
                .upsert(
                    ChoicePayload(entryId: entryId, groupId: groupId, productId: productId),
                    onConflict: "entry_id,group_id"
                )
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Подобранные блюда одной транзакцией, только в пустые слоты. Возвращает, сколько встало.
    @discardableResult
    func planMeals(_ suggestions: [PlanSuggester.Suggestion]) async throws -> Int {
        let items = suggestions.map { suggestion in
            PlanMealsItem(
                date: suggestion.day.value,
                slot: suggestion.slot.rawValue,
                recipeId: suggestion.recipeId,
                choices: suggestion.choices.map { PlanMealParams.Choice(groupId: $0.key, productId: $0.value) }
            )
        }
        do {
            return try await client
                .rpc("plan_meals", params: PlanMealsParams(items: items))
                .execute()
                .value
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    func setEvening(_ evening: Evening, on day: DayKey) async throws {
        do {
            try await client
                .from("plan_days")
                .upsert(EveningPayload(day: day.value, evening: evening.rawValue), onConflict: "day")
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// «Продлить на день»: день появляется в плане у обоих телефонов, даже пустой.
    func addDay(_ day: DayKey) async throws {
        do {
            try await client
                .from("plan_days")
                .upsert(DayPayload(day: day.value), onConflict: "day", ignoreDuplicates: true)
                .execute()
        } catch {
            throw RecipeServiceError.wrap(error)
        }
    }

    /// Поток «что-то поменялось» по плану и продуктам — с любого телефона.
    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                let channel = client.channel("suddenly-hungry-plan")
                let streams = [
                    channel.postgresChange(AnyAction.self, schema: "public", table: "meal_plan_entries"),
                    channel.postgresChange(AnyAction.self, schema: "public", table: "meal_plan_group_choices"),
                    channel.postgresChange(AnyAction.self, schema: "public", table: "plan_days"),
                    channel.postgresChange(AnyAction.self, schema: "public", table: "products"),
                ]
                do {
                    try await channel.subscribeWithError()
                } catch {
                    continuation.finish()
                    return
                }
                await withTaskGroup(of: Void.self) { group in
                    for stream in streams {
                        group.addTask {
                            for await _ in stream {
                                continuation.yield(())
                            }
                        }
                    }
                }
                await client.removeChannel(channel)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Payloads

private struct PlanMealParams: Encodable {
    struct Choice: Encodable {
        let groupId: UUID
        let productId: UUID

        enum CodingKeys: String, CodingKey {
            case groupId = "group_id"
            case productId = "product_id"
        }
    }

    let date: String
    let slot: String
    let recipeId: UUID
    let choices: [Choice]

    enum CodingKeys: String, CodingKey {
        case date = "p_date"
        case slot = "p_slot"
        case recipeId = "p_recipe_id"
        case choices = "p_choices"
    }
}

private struct PostponeParams: Encodable {
    let entryId: UUID
    let today: String

    enum CodingKeys: String, CodingKey {
        case entryId = "p_entry_id"
        case today = "p_today"
    }
}

private struct PortionsParams: Encodable {
    let entryId: UUID
    let portions: Int

    enum CodingKeys: String, CodingKey {
        case entryId = "p_entry_id"
        case portions = "p_portions"
    }
}

private struct ChoicePayload: Encodable {
    let entryId: UUID
    let groupId: UUID
    let productId: UUID

    enum CodingKeys: String, CodingKey {
        case entryId = "entry_id"
        case groupId = "group_id"
        case productId = "product_id"
    }
}

private struct TodayParams: Encodable {
    let today: String

    enum CodingKeys: String, CodingKey {
        case today = "p_today"
    }
}

private struct CookedParams: Encodable {
    let entryId: UUID

    enum CodingKeys: String, CodingKey {
        case entryId = "p_entry_id"
    }
}

private struct DayPayload: Encodable {
    let day: String
}

private struct EveningPayload: Encodable {
    let day: String
    let evening: String
}

private struct PlanMealsItem: Encodable {
    let date: String
    let slot: String
    let recipeId: UUID
    let choices: [PlanMealParams.Choice]

    enum CodingKeys: String, CodingKey {
        case date
        case slot
        case recipeId = "recipe_id"
        case choices
    }
}

private struct PlanMealsParams: Encodable {
    let items: [PlanMealsItem]

    enum CodingKeys: String, CodingKey {
        case items = "p_items"
    }
}
