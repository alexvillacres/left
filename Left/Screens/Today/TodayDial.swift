import SwiftUI

/// Today's balance as a tick dial (Paper "Today · dial v2 A sheet"): the
/// day's total spending in a pill, a fixed needle over a tick wheel that turns as
/// the balance changes, today's amount on a curved surface that continues
/// into the spending list, and the day's allowance minus its spending tilted
/// above the rings: what the day adds to the balance that carries forward.
///
/// Motion tuning lives in `TodayDialMotion`.
struct TodayDial<Center: View>: View {
    /// The displayed day. Moving to another day snaps the wheel instead of
    /// spinning it through what could be thousands of dollars.
    let day: Date
    /// What's left today. Turns the wheel when it changes.
    let remaining: Decimal
    /// The day's allowance minus its spending, or nil to hide it.
    let dayGain: Decimal?
    /// Everything spent on the displayed day; the pill hides at zero.
    let spentToday: Decimal?
    @ViewBuilder var center: () -> Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            pill
                .frame(height: TodayDialMetrics.pillHeight)
                .padding(.top, TodayDialMetrics.pillTop)
            // Clear room for the tick rings above the surface's crown.
            Color.clear.frame(height: TodayDialMetrics.surfaceTop
                              - TodayDialMetrics.pillTop - TodayDialMetrics.pillHeight)
            center()
                .padding(.top, TodayDialMetrics.amountInset)
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            // The inner modifier wins, so a day change snaps even though
            // its balance changed too.
            DialFace(phase: wheelPhase)
                .animation(nil, value: day)
                .animation(reduceMotion ? nil : TodayDialMotion.wheel, value: wheelPhase)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .top) {
            dayGainLabel
        }
    }

    // MARK: - Wheel

    private var wheelPhase: Double {
        NSDecimalNumber(decimal: remaining).doubleValue
    }

    // MARK: - Pill

    private var showsPill: Bool { (spentToday ?? 0) > 0 }

    // The pill fades in with the first entry and out when the last one is
    // deleted. The fade is keyed on showing, not the amount, so it runs even
    // though the amount and the branch change in the same update.
    private var pill: some View {
        ZStack {
            pillContent
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.3), value: showsPill)
    }

    @ViewBuilder
    private var pillContent: some View {
        if let spentToday, spentToday > 0 {
            Text(-spentToday, format: TodayDialMetrics.currency(for: spentToday))
                .font(.dmSans(size: 17, relativeTo: .body))
                .monospacedDigit()
                .foregroundStyle(Color.leftPlanExpenses)
                .padding(.horizontal, AppSpacing.md - 2)
                .frame(minHeight: TodayDialMetrics.pillHeight)
                .background(Color.leftPlanExpenses.opacity(0.13),
                            in: RoundedRectangle(cornerRadius: AppSpacing.sm, style: .continuous))
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : TodayDialMotion.pill, value: spentToday)
                .accessibilityLabel("Spent this day, \(spentToday.formatted(.currency(code: "USD")))")
                // Past this size the pill outgrows the room above the rings;
                // VoiceOver still reads the full amount.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .transition(.opacity)
        } else {
            Color.clear
        }
    }

    // MARK: - Tomorrow

    @ViewBuilder
    private var dayGainLabel: some View {
        // At accessibility sizes the hero fills the crown, so the tilted
        // number would collide with it.
        if let dayGain, !dynamicTypeSize.isAccessibilitySize {
            GeometryReader { geometry in
                let angle = TodayDialMetrics.dayGainAngle
                let radius = TodayDialMetrics.radius + TodayDialMetrics.dayGainOffset
                let centerY = TodayDialMetrics.surfaceTop + TodayDialMetrics.radius
                let radians = angle * .pi / 180
                // Whole dollars, rounded down, so it never claims a cent more
                // than the day leaves (or a cent less than it overspent).
                Text(dayGain, format: .currency(code: "USD").sign(strategy: .always())
                    .precision(.fractionLength(0)).rounded(rule: .down))
                    .font(.dmSans(size: TodayDialMetrics.dayGainSize, relativeTo: .body))
                    .tracking(BudgetTypography.tracking(for: TodayDialMetrics.dayGainSize))
                    .monospacedDigit()
                    .foregroundStyle(Color.leftIconMuted)
                    .fixedSize()
                    .rotationEffect(.degrees(angle))
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : TodayDialMotion.wheel, value: dayGain)
                    // On the number itself, not the full-size reader, so
                    // VoiceOver's frame never covers the amount below.
                    .accessibilityLabel(dayGain < 0
                        ? "\((-dayGain).formatted(.currency(code: "USD"))) over this day's allowance"
                        : "\(dayGain.formatted(.currency(code: "USD"))) of this day's allowance unspent")
                    .position(x: geometry.size.width / 2 + radius * sin(radians),
                              y: centerY - radius * cos(radians))
            }
            .transition(.opacity)
        }
    }
}

// MARK: - Tuning

/// Motion for the dial. Adjust here while working on the animation.
enum TodayDialMotion {
    /// How far each ring turns per dollar of balance change; the sign sets
    /// the direction. Spending lowers the balance, so with these signs the
    /// gray ring turns left and the orange ring turns right, against each
    /// other. Gray ticks sit `TodayDialMetrics.grayStep` apart, so 0.5 moves
    /// one gray tick per $5.
    static let grayDegreesPerDollar: Double = 0.5
    static let accentDegreesPerDollar: Double = -0.5
    /// The wheel and the day's gain settle together.
    static let wheel: Animation = .spring(response: 0.7, dampingFraction: 0.78)
    static let pill: Animation = .spring(duration: 0.4)
}

/// Geometry from the Paper frame, in points.
enum TodayDialMetrics {
    static let radius: CGFloat = 400
    /// Top of the surface's crown, from the top of the dial.
    static let surfaceTop: CGFloat = 98
    static let pillTop: CGFloat = 10
    static let pillHeight: CGFloat = 29
    static let amountInset: CGFloat = 32

    // Ring offsets outward from the surface edge.
    static let grayRing: ClosedRange<CGFloat> = 5...19
    static let accentRing: ClosedRange<CGFloat> = 33...41
    static let needle: ClosedRange<CGFloat> = 4...23

    static let grayStep: Double = 2.5
    static let accentStep: Double = 1.25
    /// The accent ring fades out by this many degrees from the needle.
    static let accentSpan: Double = 24
    static let graySpan: Double = 40

    /// The day's gain rides above the rings on the gray ground, clear of
    /// however long today's amount grows.
    static let dayGainAngle: Double = 16
    /// How far outside the surface edge the day's gain sits, past the
    /// orange ring.
    static let dayGainOffset: CGFloat = 68
    static let dayGainSize: CGFloat = 17

    /// Whole amounts drop the cents, as in the design; others keep them.
    static func currency(for amount: Decimal) -> Decimal.FormatStyle.Currency {
        let isWhole = amount.rounded(scale: 0, mode: .plain) == amount.rounded(scale: 2, mode: .bankers)
        return .currency(code: "USD").precision(.fractionLength(isWhole ? 0 : 2))
    }
}

// MARK: - Face

/// The surface, both tick rings and the needle. Animatable so the rings turn
/// smoothly between balances while the needle and fades stay put.
private struct DialFace: View, Animatable {
    /// The balance in dollars; each ring converts it to its own turn.
    var phase: Double

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let r = TodayDialMetrics.radius
            let center = CGPoint(x: size.width / 2, y: TodayDialMetrics.surfaceTop + r)

            context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r,
                                                width: r * 2, height: r * 2)),
                         with: .color(.leftSurface))

            func tick(_ degrees: Double, _ ring: ClosedRange<CGFloat>) -> Path {
                let radians = degrees * .pi / 180
                let dx = CGFloat(sin(radians)), dy = CGFloat(cos(radians))
                var path = Path()
                path.move(to: CGPoint(x: center.x + (r + ring.lowerBound) * dx,
                                      y: center.y - (r + ring.lowerBound) * dy))
                path.addLine(to: CGPoint(x: center.x + (r + ring.upperBound) * dx,
                                         y: center.y - (r + ring.upperBound) * dy))
                return path
            }

            // Gray ring: turns with the balance; skips the slot under the needle.
            let grayStep = TodayDialMetrics.grayStep
            let grayOffset = (phase * TodayDialMotion.grayDegreesPerDollar)
                .truncatingRemainder(dividingBy: grayStep)
            var gray = Path()
            var angle = -TodayDialMetrics.graySpan + grayOffset
            while angle <= TodayDialMetrics.graySpan + grayStep {
                if abs(angle) > grayStep * 0.35 {
                    gray.addPath(tick(angle, TodayDialMetrics.grayRing))
                }
                angle += grayStep
            }
            context.stroke(gray, with: .color(.leftHandle), lineWidth: 1.5)

            // Accent ring: turns too, fading toward the edges.
            let accentStep = TodayDialMetrics.accentStep
            let span = TodayDialMetrics.accentSpan
            let accentOffset = (phase * TodayDialMotion.accentDegreesPerDollar)
                .truncatingRemainder(dividingBy: accentStep)
            var accentAngle = -span - accentStep + accentOffset
            while accentAngle <= span + accentStep {
                let t = min(1, abs(accentAngle) / span)
                let opacity = max(0, 1 - pow(t, 1.6))
                if opacity > 0.02 {
                    context.stroke(tick(accentAngle, TodayDialMetrics.accentRing),
                                   with: .color(.leftPlanExpenses.opacity(opacity)),
                                   lineWidth: 1.5)
                }
                accentAngle += accentStep
            }

            context.stroke(tick(0, TodayDialMetrics.needle),
                           with: .color(.leftPlanExpenses), lineWidth: 2)
        }
    }
}

#Preview("Dial") {
    struct Demo: View {
        @State private var remaining: Decimal = 104
        @State private var latest: Decimal? = nil
        @State private var spentToday: Decimal = 0

        var body: some View {
            VStack(spacing: 0) {
                TodayDial(day: .now, remaining: remaining, dayGain: 91 - spentToday, spentToday: spentToday) {
                    VStack(spacing: AppSpacing.xxs) {
                        HeroMoneyText(amount: remaining, size: 44, weight: .medium,
                                      showsCents: false)
                            .contentTransition(.numericText())
                            .animation(.spring(duration: 0.4), value: remaining)
                        Text("left today")
                            .font(.dmSans(size: 15, relativeTo: .subheadline))
                            .foregroundStyle(Color.leftTextTertiary)
                    }
                }
                Color.leftSurface
                    .overlay {
                        HStack {
                            Button("Spend $5") { spend(5) }
                            Button("Spend $32") { spend(32) }
                            Button("Undo") {
                                remaining += latest ?? 0
                                spentToday -= latest ?? 0
                                latest = nil
                            }
                        }
                        .buttonStyle(.bordered)
                    }
            }
            .background(Color.leftBackground)
        }

        private func spend(_ amount: Decimal) {
            latest = amount
            remaining -= amount
            spentToday += amount
        }
    }
    return Demo()
}
