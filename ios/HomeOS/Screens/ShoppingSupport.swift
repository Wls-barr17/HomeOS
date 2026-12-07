import SwiftUI
import Combine
import HomeOSKit

// Helpers shared by the Shopping, Inventory and Meals screens.

/// Live query (Android's `vm.query`): publishes `query()` now and again after any write to `tables`
/// (local saves and Firestore sync). Updates after the first load are animated, so rows spring in and out.
///
///     @StateObject private var lists = ShoppingLiveQuery<[ListSummary]>([])
///     .onAppear { let c = app.container; lists.bind(c.store, c.shopping.tables) { try c.shopping.lists() } }
@MainActor
final class ShoppingLiveQuery<T: Equatable>: ObservableObject {
    @Published private(set) var value: T
    /// False until the first result arrives (avoids flashing empty states).
    @Published private(set) var loaded = false
    private var cancellable: AnyCancellable?
    private var key: String?

    init(_ initial: T) { value = initial }

    /// Subscribes once per `key`; calling it again with the same key is a no-op.
    func bind(_ store: Store, _ tables: Set<String>, key: String = "", _ query: @escaping () throws -> T) {
        if cancellable != nil && self.key == key { return }
        self.key = key
        cancellable = store.observe(tables, query).sink { [weak self] new in
            guard let self else { return }
            if !self.loaded {
                self.value = new
                self.loaded = true
            } else if self.value != new {
                Motion.animate { self.value = new }
            }
        }
    }
}

func pantryTrim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

/// Joins the non-empty parts with " · ".
func pantryJoin(_ parts: [String?]) -> String {
    parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
}

/// "1.5 kg", "3 pc".
func pantryQty(_ milli: Int64, _ unit: String) -> String { "\(Qty.format(milli)) \(Qty.unitLabel(unit))" }

/// Pull-to-refresh: runs a cloud sync when the session has one (lists refresh through their live queries).
@MainActor
func pantrySync(_ app: AppModel) async {
    if let sync = app.container.sync { _ = try? await sync.sync() }
}
