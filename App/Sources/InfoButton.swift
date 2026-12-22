import SwiftUI

/// v18: the ⓘ that opens details – grey on every platform (the borderless style tinted it like a link on the Mac), a
/// 44-pt target. The negative padding gives the extra room back to the layout, so the row keeps the glyph's height and
/// the glyph stays at the row's trailing edge; the hit area still covers the whole 44 × 44 pt.
struct InfoButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .imageScale(.medium)
                .foregroundStyle(Color.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -10)
        .padding(.trailing, -11)
        .help(label)
        .accessibilityLabel(label)
    }
}
