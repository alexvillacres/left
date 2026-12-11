import SwiftUI

/// A set-aside in a spending list. It shares the row layout with spending
/// but names itself, since it lowers the balance without being spending.
struct SetAsideRow: View {
    let setAside: SavingsAllocation
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 36

    var body: some View {
        ListRow(title: setAside.displayTitle,
                titleDetail: setAside.hasName ? "Set aside" : nil) {
            AppIcon(asset: "IconSavings", size: 20)
                .foregroundStyle(Color.leftIconSecondary)
                .frame(width: diameter, height: diameter)
                .background(Color.leftIconWell, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.leftBorder, lineWidth: 1)
                }
                .accessibilityHidden(true)
        } trailing: {
            RowAmount(spending: setAside.amount)
        }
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
