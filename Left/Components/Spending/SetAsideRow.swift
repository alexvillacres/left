import SwiftUI

/// A set-aside in a spending list. It shares the row layout with spending,
/// but reads as money moved rather than money spent: an outlined mark
/// instead of a filled well, and a secondary-gray name and amount.
struct SetAsideRow: View {
    let setAside: SavingsAllocation
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 36

    var body: some View {
        ListRow(title: setAside.displayTitle,
                titleDetail: setAside.hasName ? "Set aside" : nil) {
            AppIcon(asset: "IconSavings", size: 20)
                .foregroundStyle(Color.leftIconSecondary)
                .frame(width: diameter, height: diameter)
                .overlay {
                    Circle().strokeBorder(Color.leftBorder, lineWidth: 1)
                }
                .accessibilityHidden(true)
        } trailing: {
            Text(setAside.amount.formatted(.currency(code: "USD")))
                .font(.dmSans(.body, weight: .medium))
                .foregroundStyle(Color.leftTextSecondary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .muted()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let amount = setAside.amount.formatted(.currency(code: "USD"))
        return setAside.hasName
            ? "\(setAside.displayTitle), set aside, \(amount), not spending"
            : "Set aside, \(amount), not spending"
    }
}

extension SavingsAllocation {
    var hasName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The name a row and the undo bar show: the user's name, else "Set aside".
    var displayTitle: String {
        hasName ? name : "Set aside"
    }
}
