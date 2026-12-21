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
            // The steps add up to this, so the equation reads top to bottom.
            step("Balance", amount: day.displayedRemaining)
            // The modal's subtitle already says where the number comes from;
            // below zero, name what took the balance past it.
            if day.isOver || isCard {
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
            }

            if let onSetAside {
                setAsideButton(onSetAside)
            }
        }
        .foregroundStyle(Color.leftTextSecondary)
        .padding(isCard ? AppSpacing.lg : 0)
        .background(isCard ? Color.leftNeutralFill.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 16))
    }

    // Moves money out of what's left without logging it as spending. Uses
    // the app's secondary button (setup's Back): neutral fill, ink label.
    private func setAsideButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Set some aside")
                .font(.dmSans(size: 16, weight: .medium))
                .foregroundStyle(Color.leftAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.leftNeutralFill, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(OpaqueButtonStyle())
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
///
/// "Set some aside" swaps the card for set-aside entry in sequence: the
/// scrim stays, the balance card fades out, then the set-aside card fades in
/// at its full size. Nothing morphs, so nothing can stutter.
/// There is no confirm step; the button names the amount, saving closes the
/// modal, and Today offers Undo.
struct TodayBalanceModal: View {
    let day: BalanceDay
    let isToday: Bool
    /// How much can be set aside now; nil when Set aside isn't offered.
    var setAsideLimit: Decimal? = nil
    /// Saves a set-aside of the amount with the name; the caller offers Undo.
    var onSaveSetAside: (Decimal, String) -> Void = { _, _ in }
    /// Removes the cover; called after the modal has animated out.
    let onClose: () -> Void

    private enum Mode { case breakdown, setAside }

    @State private var isShown = false
    @State private var mode = Mode.breakdown
    /// Off between the two halves of a swap, while the card changes.
    @State private var isCardVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        isToday ? "Today’s balance" : day.date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var subtitle: String {
        "From your plan and what you’ve logged."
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
                .padding(.vertical, AppSpacing.md)
                .opacity(isShown && isCardVisible ? 1 : 0)
        }
        .presentationBackground(.clear)
        .onAppear {
            HapticFeedback.prepareLight()
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.25)) {
                isShown = true
            }
        }
    }

    // Sized to its content; scrolls only when that is taller than the
    // screen, as with large text or the keypad on a small phone.
    private var card: some View {
        ViewThatFits(in: .vertical) {
            cardContent
            ScrollView { cardContent }
                .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.leftSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            if mode == .setAside { show(.breakdown) } else { close() }
        }
    }

    private var cardContent: some View {
        ZStack(alignment: .top) {
            switch mode {
            case .breakdown:
                breakdownContent
            case .setAside:
                if let setAsideLimit {
                    TodayBalanceSetAside(limit: setAsideLimit,
                                         balance: day.displayedRemaining,
                                         onSave: save,
                                         onCancel: { show(.breakdown) })
                }
            }
        }
        .padding(AppSpacing.xl)
    }

    private var breakdownContent: some View {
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
            TodayBalanceBreakdown(day: day,
                                  onSetAside: setAsideLimit.map { _ -> () -> Void in { show(.setAside) } },
                                  isCard: false)
        }
    }

    // Out over 0.15 s easing out, then the new card in over 0.2 s easing in,
    // starting as the first finishes. The card changes while hidden, so its
    // height never animates.
    private func show(_ next: Mode) {
        guard mode != next, isCardVisible else { return }
        withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 0.15)) {
            isCardVisible = false
        } completion: {
            var swap = Transaction()
            swap.disablesAnimations = true
            withTransaction(swap) { mode = next }
            withAnimation(.easeIn(duration: reduceMotion ? 0.1 : 0.2)) {
                isCardVisible = true
            }
            AccessibilityNotification.ScreenChanged().post()
        }
    }

    private func save(_ amount: Decimal, name: String) {
        onSaveSetAside(amount, name)
        HapticFeedback.lightImpact()
        close()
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

/// Set-aside entry inside the balance card: the amount, typed cents-first,
/// a live line saying what stays in the balance, what it's for, and a
/// button that names the amount and saves at once.
private struct TodayBalanceSetAside: View {
    let limit: Decimal
    let balance: Decimal
    let onSave: (Decimal, String) -> Void
    let onCancel: () -> Void

    // Cents-first entry: raw digit string, so typing 6 5 0 → $6.50.
    @State private var digits = ""
    @State private var name = ""
    @FocusState private var isNameFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var amount: Decimal { Decimal(UInt64(digits) ?? 0) / 100 }
    private var isOverLimit: Bool { amount > limit }
    private var canSave: Bool { amount > 0 && !isOverLimit }

    private func usd(_ value: Decimal) -> String {
        value.formatted(.currency(code: "USD"))
    }

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            PlanSheetHeader(title: "Set aside", subtitle: "Move some of what’s left for savings or a larger purchase.")
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: AppSpacing.sm) {
                HeroMoneyText(amount: amount, size: 48)
                    .foregroundStyle(digits.isEmpty ? Color.leftTextSecondary : Color.leftTextPrimary)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .spring(duration: 0.2), value: amount)
                    .accessibilityLabel("Amount, \(usd(amount))")

                liveLine
            }

            TextField("What’s it for?", text: $name)
                .font(.dmSans(.body))
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .focused($isNameFocused)
                .padding(.horizontal, AppSpacing.md)
                .frame(minHeight: 52)
                .background(Color.leftNeutralFill, in: RoundedRectangle(cornerRadius: 14))

            VStack(spacing: AppSpacing.sm) {
                NumpadView(onDigit: appendDigit, onBackspace: backspace, keyFill: keyFill)
                    .allowsHitTesting(!isNameFocused)
                    .accessibilityHidden(isNameFocused)

                Button {
                    guard canSave else { return }
                    onSave(amount, name.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    Text(amount > 0 ? "Set aside \(usd(amount))" : "Set aside")
                        .font(.dmSans(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.leftTextOnAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.leftAccent, in: RoundedRectangle(cornerRadius: 14))
                        .opacity(canSave ? 1 : 0.35)
                }
                .buttonStyle(OpaqueButtonStyle())
                .disabled(!canSave)
                .accessibilityHint(canSave ? "" : (isOverLimit ? "Amount is more than is left" : "Enter an amount first"))

                Button(action: onCancel) {
                    Text("Not now")
                        .font(.dmSans(size: 16, weight: .medium))
                        .foregroundStyle(Color.leftAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.leftNeutralFill, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(OpaqueButtonStyle())
                .accessibilityHint("Back to today’s balance")
            }
        }
    }

    // Updates as digits are typed; turns to the negative color only when the
    // amount is more than can move.
    private var liveLine: some View {
        Text(isOverLimit
             ? "Only \(usd(limit)) is left to set aside."
             : "Not counted as spending. You’ll still have \(usd(max(balance - amount, 0))).")
            .font(.dmSansSupporting())
            .foregroundStyle(isOverLimit ? Color.leftFeedbackNegative : Color.leftTextSecondary)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    // Ink at a low opacity, matching the setup keypad on a light ground.
    private var keyFill: Color {
        Color.leftTextPrimary.opacity(colorScheme == .dark ? 0.12 : 0.06)
    }

    private func appendDigit(_ n: Int) {
        guard !(digits.isEmpty && n == 0) else { return } // no leading zeros
        guard digits.count < 7 else { return }            // cap at $99,999.99
        digits.append(String(n))
    }

    private func backspace() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
    }
}
