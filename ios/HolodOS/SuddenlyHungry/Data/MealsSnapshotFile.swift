import Foundation

/// Последний известный план в общей папке приложения и виджета.
enum MealsSnapshotFile {
    static let widgetKind = "NextMeal"
    private static let appGroup = "group.com.xenbi.suddenlyhungry"

    private static var url: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "meals-snapshot.json")
    }

    static func read() -> MealsSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MealsSnapshot.self, from: data)
    }

    static func write(_ snapshot: MealsSnapshot) {
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        // Виджет на экране блокировки читает файл и до разблокировки телефона.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
