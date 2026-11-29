import Foundation
import Supabase

/// Поток «что-то поменялось» в таблицах — с любого телефона и из Suddenly Hungry.
enum LiveChanges {
    static func stream(
        channel name: String,
        tables: [String],
        client: SupabaseClient = SupabaseManager.client
    ) -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                let channel = client.channel(name)
                let streams = tables.map {
                    channel.postgresChange(AnyAction.self, schema: "public", table: $0)
                }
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
