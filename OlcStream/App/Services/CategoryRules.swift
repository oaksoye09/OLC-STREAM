import Foundation
import StreamCore

/// Kullanıcının gizlediği ve şifreyle kilitlediği hesap kategorileri.
struct CategoryRules: Equatable {
    static let hiddenKey = "gizliKategoriler"
    static let lockedKey = "kilitliKategoriler"
    /// Çocuk modunda görünecek kategoriler.
    static let childKey = "cocukKategorileri"

    private var hidden: [String: [String]]
    private var locked: [String: [String]]
    private var forChildren: [String: [String]]

    static var saved: CategoryRules {
        let defaults = UserDefaults.standard
        return CategoryRules(
            hidden: defaults.dictionary(forKey: hiddenKey) as? [String: [String]] ?? [:],
            locked: defaults.dictionary(forKey: lockedKey) as? [String: [String]] ?? [:],
            forChildren: defaults.dictionary(forKey: childKey) as? [String: [String]] ?? [:])
    }

    var hasLocks: Bool { locked.values.contains { !$0.isEmpty } }

    func hidden(in kind: MediaKind) -> Set<String> { Set(hidden[kind.rawValue] ?? []) }
    func locked(in kind: MediaKind) -> Set<String> { Set(locked[kind.rawValue] ?? []) }

    func forChildren(in kind: MediaKind) -> Set<String> { Set(forChildren[kind.rawValue] ?? []) }
    var hasChildCategories: Bool { forChildren.values.contains { !$0.isEmpty } }

    mutating func setForChildren(_ ids: Set<String>, in kind: MediaKind) { forChildren[kind.rawValue] = ids.sorted() }
    mutating func setHidden(_ ids: Set<String>, in kind: MediaKind) { hidden[kind.rawValue] = ids.sorted() }
    mutating func setLocked(_ ids: Set<String>, in kind: MediaKind) { locked[kind.rawValue] = ids.sorted() }
    mutating func removeLocks() { locked = [:] }

    func save() {
        UserDefaults.standard.set(hidden, forKey: Self.hiddenKey)
        UserDefaults.standard.set(locked, forKey: Self.lockedKey)
        UserDefaults.standard.set(forChildren, forKey: Self.childKey)
    }
}
