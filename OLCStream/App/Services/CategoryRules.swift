import Foundation
import StreamCore

/// Kullanıcının gizlediği ve şifreyle kilitlediği hesap kategorileri.
struct CategoryRules: Equatable {
    static let hiddenKey = "gizliKategoriler"
    static let lockedKey = "kilitliKategoriler"

    private var hidden: [String: [String]]
    private var locked: [String: [String]]

    static var saved: CategoryRules {
        let defaults = UserDefaults.standard
        return CategoryRules(
            hidden: defaults.dictionary(forKey: hiddenKey) as? [String: [String]] ?? [:],
            locked: defaults.dictionary(forKey: lockedKey) as? [String: [String]] ?? [:])
    }

    var hasLocks: Bool { locked.values.contains { !$0.isEmpty } }

    func hidden(in kind: MediaKind) -> Set<String> { Set(hidden[kind.rawValue] ?? []) }
    func locked(in kind: MediaKind) -> Set<String> { Set(locked[kind.rawValue] ?? []) }

    mutating func setHidden(_ ids: Set<String>, in kind: MediaKind) { hidden[kind.rawValue] = ids.sorted() }
    mutating func setLocked(_ ids: Set<String>, in kind: MediaKind) { locked[kind.rawValue] = ids.sorted() }
    mutating func removeLocks() { locked = [:] }

    func save() {
        UserDefaults.standard.set(hidden, forKey: Self.hiddenKey)
        UserDefaults.standard.set(locked, forKey: Self.lockedKey)
    }
}
