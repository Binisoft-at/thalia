import SwiftUI
import BinisoftKit

/// v18 (WP08): Thalia's own empty state – German throughout (the kit's `EmptyStateView` adds an English "Import my
/// data"). The symbol in the accent, a title, one plain sentence, the primary action as a prominent glass button and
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

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Brand.accent)
            }
        } description: {
            Text(message)
        } actions: {
            actions
        }
    }

    /// The primary action first, the second one under it.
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
    }
}
