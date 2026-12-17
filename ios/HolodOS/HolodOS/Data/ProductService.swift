import Foundation
import Supabase

enum ProductServiceError: LocalizedError, Equatable {
    case emptyName
    case duplicate(name: String, location: String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Введите название продукта"
        case let .duplicate(name, location):
            return "«\(name)» уже \(location)"
        case let .message(text):
            return text
        }
    }
}

struct ProductService: Sendable {
    private let client: SupabaseClient

    init(client: SupabaseClient = SupabaseManager.client) {
        self.client = client
    }

    func fetchProducts(status: ProductStatus) async throws -> [Product] {
        let orderColumn = status == .finished ? "finished_at" : "created_at"

        do {
            return try await client
                .from("products")
                .select()
                .eq("status", value: status.rawValue)
                .order(orderColumn, ascending: false)
                .execute()
                .value
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    func fetchPausedProducts() async throws -> [Product] {
        do {
            return try await client
                .from("products")
                .select()
                .eq("is_paused", value: true)
                .order("name")
                .execute()
                .value
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    /// «Заканчивается»: дома, не отложены, отмечены «почти». Раньше отмеченные — первыми.
    /// До миграции `low_since` — пустой список, остальное работает как раньше.
    func fetchLowStockProducts() async -> [Product] {
        do {
            return try await client
                .from("products")
                .select()
                .eq("status", value: ProductStatus.active.rawValue)
                .eq("is_paused", value: false)
                .not("low_since", operator: .is, value: "null")
                .order("low_since")
                .execute()
                .value
        } catch {
            return []
        }
    }

    /// Что нужно купить для плана и запаса перекусов (view из Suddenly Hungry).
    /// Если view ещё нет в базе — пустой список, список покупок работает как раньше.
    func fetchNeeds() async -> [ProductNeed] {
        do {
            return try await client
                .from("product_needs_v")
                .select()
                .execute()
                .value
        } catch {
            return []
        }
    }

    func addProduct(name: String, status: ProductStatus) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProductServiceError.emptyName
        }

        let normalizedName = trimmed.lowercased()

        let matches: [ExistingProduct]
        do {
            matches = try await client
                .from("products")
                .select("id, status, name")
                .ilike("name", pattern: normalizedName)
                .limit(1)
                .execute()
                .value
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }

        if let existing = matches.first {
            let location = existing.status == .active
                ? "в холодосе"
                : "в списке покупок"
            throw ProductServiceError.duplicate(name: existing.name, location: location)
        }

        var payload = NewProductPayload(
            name: normalizedName,
            status: status.rawValue,
            category: CategoryDetector.detect(from: normalizedName),
            finishedAt: nil
        )

        if status == .finished {
            payload.finishedAt = ISO8601DateFormatter.supabase.string(from: Date())
        }

        do {
            try await client
                .from("products")
                .insert(payload)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    /// `clearsSnooze` — снять «до завтра». Передаём только для отложенного продукта,
    /// чтобы до миграции `snoozed_until` запросы шли без этой колонки.
    /// `clearsLowStock` — снять «заканчивается»; так же передаём, только если отметка была.
    func markAsFinished(id: UUID, clearsSnooze: Bool = false, clearsLowStock: Bool = false) async throws {
        let payload = StatusUpdatePayload(
            status: ProductStatus.finished.rawValue,
            finishedAt: ISO8601DateFormatter.supabase.string(from: Date()),
            isPaused: false,
            clearsSnooze: clearsSnooze,
            clearsLowStock: clearsLowStock
        )

        do {
            try await client
                .from("products")
                .update(payload)
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    func restoreProduct(id: UUID, clearsSnooze: Bool = false, clearsLowStock: Bool = false) async throws {
        let payload = RestorePayload(
            status: ProductStatus.active.rawValue,
            finishedAt: nil,
            isPaused: false,
            clearsSnooze: clearsSnooze,
            clearsLowStock: clearsLowStock
        )

        do {
            try await client
                .from("products")
                .update(payload)
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    func pauseProduct(id: UUID, clearsSnooze: Bool = false) async throws {
        do {
            try await client
                .from("products")
                .update(PausePayload(isPaused: true, clearsSnooze: clearsSnooze))
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    func resumeProduct(id: UUID, clearsSnooze: Bool = false) async throws {
        do {
            try await client
                .from("products")
                .update(PausePayload(isPaused: false, clearsSnooze: clearsSnooze))
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    /// Лист «Продукт»: новое название и категория. Название — в нижнем регистре, без дублей.
    func updateProduct(id: UUID, name: String, category: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProductServiceError.emptyName
        }

        let normalizedName = trimmed.lowercased()

        let matches: [ExistingProduct]
        do {
            matches = try await client
                .from("products")
                .select("id, status, name")
                .ilike("name", pattern: normalizedName)
                .neq("id", value: id.uuidString)
                .limit(1)
                .execute()
                .value
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }

        if let existing = matches.first {
            let location = existing.status == .active
                ? "в холодосе"
                : "в списке покупок"
            throw ProductServiceError.duplicate(name: existing.name, location: location)
        }

        do {
            try await client
                .from("products")
                .update(EditPayload(name: normalizedName, category: category))
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    /// В скольких рецептах продукт обязателен или стоит вариантом в группе «одно из».
    /// `nil` — проверить не получилось.
    func recipeUsageCount(productId: UUID) async -> Int? {
        do {
            let required: [RecipeRef] = try await client
                .from("recipe_required_ingredients")
                .select("recipe_id")
                .eq("product_id", value: productId.uuidString)
                .execute()
                .value

            let options: [GroupRef] = try await client
                .from("recipe_ingredient_group_options")
                .select("group_id")
                .eq("product_id", value: productId.uuidString)
                .execute()
                .value

            var recipeIds = Set(required.map(\.recipeId))

            let groupIds = Array(Set(options.map(\.groupId)))
            if !groupIds.isEmpty {
                let groups: [RecipeRef] = try await client
                    .from("recipe_ingredient_groups")
                    .select("recipe_id")
                    .in("id", values: groupIds.map(\.uuidString))
                    .execute()
                    .value
                recipeIds.formUnion(groups.map(\.recipeId))
            }

            return recipeIds.count
        } catch {
            return nil
        }
    }

    /// Удалить навсегда. Ссылки в рецептах и плане база обнуляет сама (`on delete set null`).
    func deleteProduct(id: UUID) async throws {
        let deleted: [DeletedRow]
        do {
            deleted = try await client
                .from("products")
                .delete()
                .eq("id", value: id.uuidString)
                .select("id")
                .execute()
                .value
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }

        if deleted.isEmpty {
            throw ProductServiceError.message("Не удалось удалить продукт")
        }
    }

    /// «Почти»: `since` — момент отметки; `nil` — «Ещё есть», снять отметку.
    func setLowStock(id: UUID, since: Date?) async throws {
        do {
            try await client
                .from("products")
                .update(LowStockPayload(lowSince: since.map { ISO8601DateFormatter.supabase.string(from: $0) }))
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }

    /// «До завтра»: `until` — утро, когда продукт вернётся; `nil` — вернуть сейчас.
    func setSnooze(id: UUID, until: Date?) async throws {
        do {
            try await client
                .from("products")
                .update(SnoozePayload(snoozedUntil: until.map { ISO8601DateFormatter.supabase.string(from: $0) }))
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            throw ProductServiceError.message(error.localizedDescription)
        }
    }
}

private struct ExistingProduct: Decodable {
    let id: UUID
    let status: ProductStatus
    let name: String
}

private struct RecipeRef: Decodable {
    let recipeId: UUID

    enum CodingKeys: String, CodingKey {
        case recipeId = "recipe_id"
    }
}

private struct GroupRef: Decodable {
    let groupId: UUID

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
    }
}

private struct DeletedRow: Decodable {
    let id: UUID
}

private struct EditPayload: Encodable {
    let name: String
    let category: String
}

private struct NewProductPayload: Encodable {
    let name: String
    let status: String
    let category: String
    var finishedAt: String?

    enum CodingKeys: String, CodingKey {
        case name
        case status
        case category
        case finishedAt = "finished_at"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(status, forKey: .status)
        try container.encode(category, forKey: .category)
        try container.encodeIfPresent(finishedAt, forKey: .finishedAt)
    }
}

private struct StatusUpdatePayload: Encodable {
    let status: String
    let finishedAt: String
    let isPaused: Bool
    let clearsSnooze: Bool
    let clearsLowStock: Bool

    enum CodingKeys: String, CodingKey {
        case status
        case finishedAt = "finished_at"
        case isPaused = "is_paused"
        case snoozedUntil = "snoozed_until"
        case lowSince = "low_since"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(finishedAt, forKey: .finishedAt)
        try container.encode(isPaused, forKey: .isPaused)
        if clearsSnooze { try container.encodeNil(forKey: .snoozedUntil) }
        if clearsLowStock { try container.encodeNil(forKey: .lowSince) }
    }
}

private struct RestorePayload: Encodable {
    let status: String
    let finishedAt: String?
    let isPaused: Bool
    let clearsSnooze: Bool
    let clearsLowStock: Bool

    enum CodingKeys: String, CodingKey {
        case status
        case finishedAt = "finished_at"
        case isPaused = "is_paused"
        case snoozedUntil = "snoozed_until"
        case lowSince = "low_since"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeNil(forKey: .finishedAt)
        try container.encode(isPaused, forKey: .isPaused)
        if clearsSnooze { try container.encodeNil(forKey: .snoozedUntil) }
        if clearsLowStock { try container.encodeNil(forKey: .lowSince) }
    }
}

private struct PausePayload: Encodable {
    let isPaused: Bool
    let clearsSnooze: Bool

    enum CodingKeys: String, CodingKey {
        case isPaused = "is_paused"
        case snoozedUntil = "snoozed_until"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isPaused, forKey: .isPaused)
        if clearsSnooze { try container.encodeNil(forKey: .snoozedUntil) }
    }
}

private struct LowStockPayload: Encodable {
    let lowSince: String?

    enum CodingKeys: String, CodingKey {
        case lowSince = "low_since"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let lowSince {
            try container.encode(lowSince, forKey: .lowSince)
        } else {
            try container.encodeNil(forKey: .lowSince)
        }
    }
}

private struct SnoozePayload: Encodable {
    let snoozedUntil: String?

    enum CodingKeys: String, CodingKey {
        case snoozedUntil = "snoozed_until"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let snoozedUntil {
            try container.encode(snoozedUntil, forKey: .snoozedUntil)
        } else {
            try container.encodeNil(forKey: .snoozedUntil)
        }
    }
}

private extension ISO8601DateFormatter {
    static let supabase: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
