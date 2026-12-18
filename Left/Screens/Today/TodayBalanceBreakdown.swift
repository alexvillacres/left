import SwiftUI

/// How a day's balance adds up: inline under the headline, or inside
/// `TodayBalanceSheet` when Today shows the dial.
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

/// The breakdown on a short sheet, opened from the dial's amount so the
/// screen beneath never shifts.
struct TodayBalanceSheet: View {
    let day: BalanceDay
    let isToday: Bool
    var onSetAside: (() -> Void)? = nil
    @State private var contentHeight: CGFloat = 360
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var title: String {
        isToday ? "Today’s balance" : day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var subtitle: String {
        "\(day.headlineAmount.formatted(.currency(code: "USD"))) \(day.isOver ? "over" : "left")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                PlanSheetHeader(title: title, subtitle: subtitle)
                TodayBalanceBreakdown(day: day, onSetAside: onSetAside)
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.top, AppSpacing.xl)
            .padding(.bottom, AppSpacing.lg)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: TodayBalanceSheetHeight.self, value: proxy.size.height)
            })
        }
        .scrollBounceBehavior(.basedOnSize)
        .onPreferenceChange(TodayBalanceSheetHeight.self) { height in
            if height > 0 { contentHeight = height }
        }
        .background(Color.leftSheet.ignoresSafeArea())
        .presentationBackground(Color.leftSheet)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
    }
}

private struct TodayBalanceSheetHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
