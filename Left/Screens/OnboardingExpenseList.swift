import SwiftUI

/// A bill listed during setup. It becomes a recurring expense when the user
/// finishes; bills left at zero are ignored.
struct SetupBill: Identifiable {
    let id = UUID()
    let name: String
    var amount: Decimal = 0

    static let starters = ["Rent", "Utilities", "WiFi"]
}

/// The recurring step's list. Tapping a row points the setup keypad at that
/// bill. Other bills are added later in Plan.
struct OnboardingExpenseList: View {
    let bills: [SetupBill]
    let activeBill: UUID?
    let onSelect: (UUID) -> Void
    let onUseTotal: () -> Void

    @ScaledMetric(relativeTo: .body) private var caretHeight: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            ForEach(bills) { bill in
                row(bill)
                    .id(bill.id)
            }
            OnboardingLinkButton(title: "Enter a total instead", action: onUseTotal)
                .padding(.top, AppSpacing.sm)
        }
        // The selected row's fill reaches past the text margin, so names and
        // amounts stay aligned with the rest of the screen.
        .padding(.horizontal, -AppSpacing.md)
    }

    private func row(_ bill: SetupBill) -> some View {
        let isActive = activeBill == bill.id
        return Button { onSelect(bill.id) } label: {
            AdaptiveValuePair {
                Text(bill.name).font(.dmSans(.body))
            } value: {
                HStack(spacing: 2) {
                    Text(formatted(bill.amount))
                        .font(.dmSans(.body, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(bill.amount == 0 ? Color.leftPlaceholder : Color.leftTextPrimary)
                        .contentTransition(.numericText())
                    if isActive {
                        OnboardingCaret(height: caretHeight, width: 2)
                    }
                }
            }
            .foregroundStyle(Color.leftTextPrimary)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs)
            .frame(minHeight: 50)
            .background(isActive ? Color.leftSurface : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(bill.name)
        .accessibilityValue(formatted(bill.amount))
        .accessibilityHint(isActive ? "Closes the keypad" : "Opens the keypad")
        .accessibilityAction { onSelect(bill.id) }
    }

    private func formatted(_ value: Decimal) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }
}

/// The quiet underlined link that switches between the list and one total.
struct OnboardingLinkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.dmSans(.subheadline, weight: .medium))
                .underline()
                .foregroundStyle(Color.leftTextSecondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
