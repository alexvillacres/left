import SwiftUI

/// How a day's balance adds up: inline under the headline, or inside
/// `TodayBalanceSheet` when Today shows the dial.
struct TodayBalanceBreakdown: View {
    let day: BalanceDay
    /// Offered only on today, when something is left to move.
    var onSetAside: (() -> Void)? = nil
    /// Draws its own card. Off inside the modal, which is already the card:
    /// a card nested in a card reads as clutter.
    var isCard = true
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
        .padding(isCard ? AppSpacing.lg : 0)
        .background(isCard ? Color.leftNeutralFill.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 16))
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

/// The breakdown as a centered modal card over a dimmed screen, opened from
/// the dial's amount. Presented in a full-screen cover without the system
/// slide; it fades itself in and out. Depth comes from the scrim and the
/// card's color, never a shadow. Tapping the dimmed area,
/// the close button, or Escape closes it.
struct TodayBalanceModal: View {
    let day: BalanceDay
    let isToday: Bool
    /// Marks that Set aside should open once the modal has gone.
    var onSetAside: (() -> Void)? = nil
    /// Removes the cover; called after the modal has animated out.
    let onClose: () -> Void

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        isToday ? "Today’s balance" : day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var subtitle: String {
        "\(day.headlineAmount.formatted(.currency(code: "USD"))) \(day.isOver ? "over" : "left")"
    }

    var body: some View {
        ZStack {
            Color.leftScrim
                .ignoresSafeArea()
                .opacity(isShown ? 1 : 0)
                .onTapGesture { close() }
                .accessibilityHidden(true)

            card
                .padding(.horizontal, AppSpacing.lg)
                .opacity(isShown ? 1 : 0)
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.25)) {
                isShown = true
            }
        }
    }

    private var card: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                HStack(alignment: .top) {
                    PlanSheetHeader(title: title, subtitle: subtitle)
                    Spacer(minLength: AppSpacing.sm)
                    Button(action: close) {
                        AppIcon(asset: "IconClose", size: 16)
                            .foregroundStyle(Color.leftTextSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -AppSpacing.sm)
                    .padding(.trailing, -AppSpacing.sm)
                    .accessibilityLabel("Close")
                }
                TodayBalanceBreakdown(day: day, onSetAside: onSetAside.map { mark in
                    { mark(); close() }
                }, isCard: false)
            }
            .padding(AppSpacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.leftSheet, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    private func close() {
        guard isShown else { return }
        withAnimation(reduceMotion ? .easeIn(duration: 0.12) : .easeIn(duration: 0.18)) {
            isShown = false
        } completion: {
            onClose()
        }
    }
}
