import SwiftUI

/// The expanded, inline explanation beneath Today's balance.
struct TodayBalanceBreakdown: View {
    let day: BalanceDay
    /// Offered only on today, when something is left to move.
    var onSetAside: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isToday: Bool { Calendar.current.isDateInToday(day.date) }

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            step("Carried forward", amount: day.carriedForward)
            step(isToday ? "Today’s allowance" : "Day’s allowance",
                 amount: day.displayedAllowance, showsPlus: true)
            step(isToday ? "Logged today" : "Logged that day", amount: -day.displayedSpent)
            if day.displayedSetAside > 0 {
                step(isToday ? "Set aside today" : "Set aside that day", amount: -day.displayedSetAside)
            }
            Rectangle().fill(Color.leftDivider).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                if day.isOver {
                    Circle().fill(Color.leftFeedbackNegative)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
                Text(day.explanation)
                    .font(.dmSans(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onSetAside {
                setAsideButton(onSetAside)
            }
        }
        .foregroundStyle(Color.leftTextSecondary)
        .padding(AppSpacing.lg)
        .background(Color.leftNeutralFill.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    // Moves money out of what's left without logging it as spending.
    private func setAsideButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xs) {
                AppIcon(asset: "IconSavings", size: 16)
                    .accessibilityHidden(true)
                Text("Set aside")
            }
            .font(.dmSans(.subheadline, weight: .medium))
            .foregroundStyle(Color.leftTextPrimary)
            .padding(.horizontal, AppSpacing.md)
            .frame(maxWidth: .infinity, minHeight: 44)
            // The card is already a neutral fill; the surface color keeps
            // the action distinct from it in both appearances.
            .background(Color.leftSurface, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.leftBorder, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, AppSpacing.xs)
        .accessibilityHint("Moves money out of what’s left for savings or a larger purchase, without counting it as spending")
    }

    private func step(_ title: String, amount: Decimal, showsPlus: Bool = false) -> some View {
        AdaptiveValuePair {
            Text(title)
        } value: {
            HStack(spacing: 0) {
                if showsPlus && amount > 0 { Text("+") }
                MoneyText(amount: amount)
            }
            .foregroundStyle(Color.leftTextPrimary)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: amount)
            .fixedSize(horizontal: true, vertical: false)
        }
        .font(.dmSansSupporting())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(amount.formatted(.currency(code: "USD")))")
    }
}
