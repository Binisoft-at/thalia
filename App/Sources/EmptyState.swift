import SwiftUI
import BinisoftKit

/// v18 (WP08): Thalia's own empty state – German throughout (the kit's `EmptyStateView` adds an English "Import my
/// data"). The buddy (v19; the symbol in the accent with „Ruhig“), a title, one plain sentence, the primary action as a prominent glass button and
/// an optional second one in plain glass.
/// `ThaliaEmptyState(symbol: "target", title: "Noch keine Jahresziele", message: "…", primaryTitle: "…", primary: { … })`.
struct ThaliaEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    let primaryTitle: String
    let primary: () -> Void
    var secondaryTitle: String? = nil
    var secondary: (() -> Void)? = nil
    /// Kv12 wave 2: an optional third action in plain glass under the second (Ziele: „Meine Struktur einrichten“).
    var tertiaryTitle: String? = nil
    var tertiary: (() -> Void)? = nil
    /// v19 (Unison Buddy, EmptyState): Thalia with her flag instead of the symbol – the symbol again with „Ruhig“.
    @AppStorage(BuddyPresence.storageKey) private var presence: BuddyPresence = .compact

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                if presence.showsBuddy {
                    BuddyFigure(pose: .idle, size: presence == .full ? 120 : 88)
                } else {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Brand.accent)
                }
            }
        } description: {
            Text(message)
        } actions: {
            actions
        }
    }

    /// The primary action first, the second one under it (Kv12 wave 2: and a third).
    @ViewBuilder
    private var actions: some View {
        Button(action: primary) {
            Text(primaryTitle)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.accentFill)
        if let secondaryTitle, let secondary {
            Button(action: secondary) {
                Text(secondaryTitle)
            }
            .buttonStyle(.glass)
        }
        if let tertiaryTitle, let tertiary {
            Button(action: tertiary) {
                Text(tertiaryTitle)
            }
            .buttonStyle(.glass)
        }
    }
}
