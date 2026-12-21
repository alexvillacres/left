import SwiftUI
import SwiftData

struct OnboardingView: View {
    let plan: MonthPlan
    var onComplete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var caretHeight: CGFloat = 50
    @State private var step = 0
    @State private var amountText = ""
    @State private var saveError: String?
    @State private var usesPercent = false
    @State private var flatSavings: Decimal = 0
    @State private var percentSavings: Decimal = 20
    @State private var draft: MonthPlan

    init(plan: MonthPlan, onComplete: @escaping () -> Void) {
        self.plan = plan
        self.onComplete = onComplete
        // A detached draft uses the same calculations without changing the store
        // until the user finishes. Existing itemized plans are retained on save.
        let draft = MonthPlan(monthStart: plan.calendarMonth, monthlyIncome: plan.incomeTotal,
                              savingsGoal: plan.savingsAmount, createdAt: plan.createdAt)
        draft.fixedExpenses = [FixedExpense(name: "Recurring expenses", amount: plan.fixedTotal)]
        draft.carriedGross = plan.carriedGross
        draft.carriedAllocated = plan.carriedAllocated
        _draft = State(initialValue: draft)
        let percent = plan.savingsGoals.count == 1 ? plan.savingsGoals.first?.percent :
            (plan.savingsGoals.isEmpty ? plan.savingsPercent : nil)
        _usesPercent = State(initialValue: percent != nil)
        _flatSavings = State(initialValue: plan.savingsAmount)
        _percentSavings = State(initialValue: percent ?? 20)
        draft.savingsPercent = percent
    }

    private var isTeaching: Bool { step < 3 }
    private var isApplying: Bool { (3...5).contains(step) }
    // The introduction and setup sit on the neutral screen ground; the
    // illustrations and the plan bar carry the color.
    private var background: Color { step < 6 ? .leftBackground : .leftSurface }

    var body: some View {
        Group {
            if isApplying && hasItemizedPlan {
                PlanView(plan: plan, isOnboarding: true, onBack: { step = 2 }, onComplete: {
                    draft.monthlyIncome = plan.incomeTotal
                    draft.fixedExpenses.first?.amount = plan.fixedTotal
                    flatSavings = plan.savingsAmount
                    usesPercent = false
                    draft.savingsPercent = nil
                    draft.savingsGoal = plan.savingsAmount
                    step = 6
                })
            } else {
                flow
            }
        }
    }

    private var hasItemizedPlan: Bool {
        plan.incomeSources.count > 1 || plan.fixedExpenses.count > 1 || plan.savingsGoals.count > 1
            || plan.incomeSources.contains { !$0.covers(month: plan.calendarMonth) }
            || plan.fixedExpenses.contains { !$0.covers(month: plan.calendarMonth) }
    }

    private var flow: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if isApplying {
                    progress
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                }
                ScrollView {
                    Group {
                        if isTeaching {
                            teaching(minHeight: max(0, geometry.size.height - 84), width: geometry.size.width)
                        } else if isApplying {
                            // The keypad is up on every setup step, so short
                            // screens tighten the gaps rather than scroll.
                            application(compact: geometry.size.height < 720)
                        } else {
                            summary(minHeight: max(0, geometry.size.height - 84))
                        }
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                // When large text overflows a setup step, open on the amount and
                // caption; the question scrolls up above them.
                .defaultScrollAnchor(isApplying ? .bottom : .top)
                .id(step)

                if isApplying {
                    NumpadView(onDigit: { enter(amountText + String($0)) },
                               onBackspace: { enter(String(amountText.dropLast())) },
                               keyFill: keyFill)
                        // On short screens the keys stay at their standard size
                        // so large text goes to the question and the amount.
                        .dynamicTypeSize(...(geometry.size.height < 720 ? DynamicTypeSize.large : .xxxLarge))
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                }
                navigation
            }
        }
        .foregroundStyle(Color.leftAccent)
        .background(background.ignoresSafeArea())
        .interactiveDismissDisabled()
        .toolbar(.hidden, for: .navigationBar)
        .alert("Couldn't save your plan", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "Please try again.")
        }
    }

    // Each illustration is drawn on a 390 × 480 frame directly under the status
    // bar, with the copy right below it. Smaller screens and larger text scale
    // the frame down so the copy stays above the buttons.
    private func teaching(minHeight: CGFloat, width: CGFloat) -> some View {
        let share: CGFloat = dynamicTypeSize.isAccessibilitySize ? 0.4 : 0.72
        let artHeight = min(480, width * 480 / 390, minHeight * share)
        return VStack(spacing: 0) {
            ZStack {
                Image(onboardingArtwork + "Colored")
                    .resizable()
                    .scaledToFit()
                Image(onboardingArtwork)
                    .resizable()
                    .scaledToFit()
                    .modifier(OnboardingArtworkContrast(isDark: colorScheme == .dark))
            }
                .frame(height: artHeight)
                .padding(.horizontal, -24)
                .accessibilityHidden(true)
            VStack(spacing: step == 2 ? 4 : 8) {
                Text(title)
                    .font(.dmSans(size: 28, weight: .medium, relativeTo: .title))
                    .tracking(-0.84)
                    .foregroundStyle(Color.leftTextPrimary)
                    .frame(maxWidth: step == 0 ? 220 : step == 2 ? 320 : 270)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.dmSans(size: 16, relativeTo: .callout))
                    .foregroundStyle(Color.leftTextSecondary)
                    .lineSpacing(2)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, step == 2 ? 8 : 0)
            .padding(.bottom, 24)
            Spacer(minLength: 0)
        }
        .frame(minHeight: minHeight, alignment: .top)
    }

    private var onboardingArtwork: String {
        switch step {
        case 0: "OnboardingPromise"
        case 1: "OnboardingProtection"
        default: "OnboardingRollover"
        }
    }

    // Three thin segments under the status bar, one per setup step.
    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(3..<6, id: \.self) { index in
                Capsule()
                    .fill(index <= step ? Color.leftAccent : Color.leftDivider)
                    .frame(height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step - 2) of 3")
    }

    private func application(compact: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text(title)
                    .font(.dmSans(size: 28, weight: .medium, relativeTo: .title))
                    .tracking(-0.84)
                    .foregroundStyle(Color.leftTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.dmSans(size: 16, relativeTo: .callout))
                    .tracking(-0.16)
                    .foregroundStyle(Color.leftTextSecondary)
                    .lineSpacing(2)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.top, compact ? 12 : 40)

            VStack(spacing: 20) {
                if step == 5 {
                    SegmentedControl(options: [false, true], selection: $usesPercent) {
                        $0 ? "% of income" : "Amount"
                    }
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 240)
                    .onChange(of: usesPercent) {
                        draft.savingsGoal = flatSavings
                        draft.savingsPercent = usesPercent ? percentSavings : nil
                        amountText = enteredText(for: amount)
                    }
                }
                amountField
                planBar
                Text(caption.text)
                    .font(.dmSans(size: 13, relativeTo: .footnote))
                    .tracking(-0.13)
                    .foregroundStyle(caption.isWarning ? Color.leftFeedbackNegative : Color.leftTextTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -8)
                    .contentTransition(.numericText())
            }
            .padding(.top, step == 5 ? (compact ? 12 : 28) : (compact ? 16 : 40))
        }
        .padding(.bottom, 24)
        .onAppear {
            amountText = enteredText(for: amount)
        }
    }

    // The amount is drawn in the design's type with its own caret and typed on
    // the app's keypad, the same one used to log spending. Plan amounts are
    // whole dollars, so the keypad has no decimal key.
    // Ink at a low opacity so the keys sit quietly on the grey ground: 6% in
    // light mode, and 12% of the light ink in dark mode.
    private var keyFill: Color {
        Color.leftTextPrimary.opacity(colorScheme == .dark ? 0.12 : 0.06)
    }

    private var amountField: some View {
        ZStack {
            HStack(spacing: 3) {
                Text(displayedAmount)
                    .font(.dmSans(size: 56, weight: .medium, relativeTo: .largeTitle))
                    .tracking(-1.68)
                    .monospacedDigit()
                    .foregroundStyle(amountText.isEmpty ? Color.leftPlaceholder : Color.leftTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                OnboardingCaret(height: caretHeight)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step == 3 ? "Monthly income" : step == 4 ? "Monthly recurring expenses"
                            : usesPercent ? "Savings, percent of income" : "Monthly savings")
        .accessibilityValue(displayedAmount)
    }

    private var displayedAmount: String {
        if step == 5 && usesPercent {
            return (percentSavings / 100).formatted(.percent.precision(.fractionLength(0)))
        }
        return amount.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    private func enteredText(for value: Decimal) -> String {
        value > 0 ? NSDecimalNumber(decimal: value).stringValue : ""
    }

    private func enter(_ text: String) {
        let digits = String(text.filter { ("0"..."9").contains($0) }.prefix(9))
        var cleaned = String(digits.drop { $0 == "0" })
        if cleaned.isEmpty && !digits.isEmpty { cleaned = "0" }
        if step == 5 && usesPercent, let percent = Int(cleaned), percent > 100 { cleaned = "100" }
        amountText = cleaned
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            setAmount(Decimal(string: cleaned) ?? 0)
        }
    }

    // What the number means for the rest of the plan, updated as it is typed.
    private var caption: (text: String, isWarning: Bool) {
        func money(_ value: Decimal) -> String {
            value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
        }
        switch step {
        case 3:
            return ("Everything else in your plan comes out of this", false)
        case 4:
            if draft.fixedTotal > draft.incomeTotal {
                return ("That’s more than your \(money(draft.incomeTotal)) income", true)
            }
            return ("\(money(draft.fixedTotal)) of \(money(draft.incomeTotal)) is already spoken for", false)
        default:
            guard canContinue else {
                return ("This plan leaves no money for daily spending. Lower savings or go back to adjust income and recurring expenses.", true)
            }
            let daily = "about \(money(draft.dailyRate)) a day"
            return usesPercent
                ? ("\(money(draft.savingsAmount)) this month · leaves \(daily)", false)
                : ("Leaves \(money(draft.monthlySpendable)) to spend · \(daily)", false)
        }
    }

    private func summary(minHeight: CGFloat) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 24)
            VStack(spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .firstTextBaseline, spacing: 4) { summaryAmount; summarySuffix }
                    }
                    VStack(spacing: 4) { summaryAmount; summarySuffix }
                }
                .accessibilityElement(children: .combine)
                Text("This is what’s available for everyday spending based on the plan you just made.")
                    .font(.dmSansSupporting())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                planBar
            }
            VStack(spacing: 14) {
                receiptRow("Income", amount: draft.incomeTotal)
                receiptRow("Recurring expenses", amount: -draft.fixedTotal)
                receiptRow(usesPercent ? "Savings (\(percentSavings.formatted(.number))%)" : "Savings", amount: -draft.savingsAmount)
                Divider()
                receiptRow("Monthly spending budget", amount: draft.monthlySpendable)
                AdaptiveValuePair {
                    Text("÷ \(draft.daysInMonth()) days").foregroundStyle(.secondary)
                } value: {
                    Text("\(draft.dailyRate, format: .currency(code: "USD"))/day")
                        .font(.dmSans(size: 19, weight: .bold))
                        .foregroundStyle(Color.leftPlanSpendableText)
                        .monospacedDigit()
                }
                if draft.firstActiveDay > 1 {
                    Text("Starting \(firstActiveDate.formatted(.dateTime.month(.wide).day())), you’ll accrue \(draft.plannedSpend, format: .currency(code: "USD")) for spending through \(monthEndDate.formatted(.dateTime.month(.wide).day())).")
                        .font(.dmSans(size: 14))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.dmSansSupporting())
            .padding(16)
            .background(Color.leftBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.leftNeutralFill, lineWidth: 0.5))
            Spacer(minLength: 36)
            Text("Money you don't spend rolls over to tomorrow.")
                .font(.dmSans(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 36)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: minHeight, alignment: .top)
    }

    private var summaryAmount: some View {
        HeroMoneyText(amount: draft.remainingToday(on: .now, spentAsOf: plan.spent()), size: 64)
    }
    private var firstActiveDate: Date {
        Calendar.current.date(byAdding: .day, value: draft.firstActiveDay - 1, to: draft.calendarMonth)!
    }
    private var monthEndDate: Date {
        Calendar.current.date(byAdding: .day, value: draft.daysInMonth() - 1, to: draft.calendarMonth)!
    }
    private var summarySuffix: some View {
        Text("left today").font(.dmSans(size: 20, weight: .medium)).foregroundStyle(.secondary)
    }

    private func receiptRow(_ title: String, amount: Decimal) -> some View {
        AdaptiveValuePair {
            Text(title).foregroundStyle(.secondary)
        } value: {
            MoneyText(amount: amount, showsCents: amount != Decimal(NSDecimalNumber(decimal: amount).intValue))
                .font(.dmSans(.subheadline, weight: .medium))
        }
    }

    // The plan's split as a thin bar. Income is the neutral whole; each step
    // claims its share in its plan color, and spendable is what remains.
    private var planBar: some View {
        let segments = planSegments
        let total = segments.reduce(0) { $0 + $1.value }
        return GeometryReader { geometry in
            let available = max(0, geometry.size.width - CGFloat(segments.count - 1) * 4)
            HStack(spacing: 4) {
                ForEach(segments, id: \.id) { segment in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: available * segment.value / total)
                }
            }
        }
        .frame(maxWidth: 280)
        .frame(height: 10)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: segments.map(\.value))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Monthly allocation: recurring expenses, savings, and spendable")
        .accessibilityValue("\(draft.fixedTotal.formatted(.currency(code: "USD"))), \(draft.savingsAmount.formatted(.currency(code: "USD"))), \(draft.monthlySpendable.formatted(.currency(code: "USD")))")
    }

    private var planSegments: [(id: String, color: Color, value: CGFloat)] {
        func share(_ value: Decimal) -> CGFloat { CGFloat(NSDecimalNumber(decimal: max(0, value)).doubleValue) }
        guard step > 3, draft.incomeTotal > 0 else { return [("open", .leftDivider, 1)] }
        let segments: [(id: String, color: Color, value: CGFloat)] = step == 4
            ? [("expenses", .leftPlanExpenses, share(draft.fixedTotal)),
               ("open", .leftDivider, share(draft.incomeTotal - draft.fixedTotal))]
            : [("expenses", .leftPlanExpenses, share(draft.fixedTotal)),
               ("savings", .leftPlanSavings, share(draft.savingsAmount)),
               ("spendable", .leftPlanSpendable, share(draft.monthlySpendable))]
        let visible = segments.filter { $0.value > 0 }
        return visible.isEmpty ? [("open", .leftDivider, 1)] : visible
    }

    private var navigation: some View {
        navigationLayout {
            if step > 0 {
                actionButton("Back", primary: false) { move(by: -1) }
                    .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 92)
            }
            actionButton(step == 2 ? "Set up my month" : step == 5 ? "See today’s budget"
                         : step == 6 ? "Start using Left" : "Continue", primary: true) {
                if step == 6 { save() } else { move(by: 1) }
            }
            .disabled(!canContinue)
        }
        .transition(.opacity)
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    private var navigationLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private func actionButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.dmSans(size: 16, weight: primary ? .semibold : .medium))
                .foregroundStyle(primary && !canContinue ? Color.leftDisabledForeground : primary ? Color.leftTextOnAccent : Color.leftAccent)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(primary && !canContinue ? Color.leftDisabledFill : primary ? Color.leftAccent : Color.leftNeutralFill,
                            in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(OpaqueButtonStyle())
    }

    private var canContinue: Bool {
        switch step {
        case 3: draft.incomeTotal > 0
        case 5, 6: draft.monthlySpendable > 0
        default: true
        }
    }
    private var amount: Decimal {
        switch step {
        case 3: draft.incomeTotal
        case 4: draft.fixedTotal
        default: usesPercent ? percentSavings : flatSavings
        }
    }

    private func setAmount(_ value: Decimal) {
        switch step {
        case 3: draft.monthlyIncome = value
        case 4: draft.fixedExpenses.first?.amount = value
        default:
            if usesPercent { percentSavings = min(100, value) } else { flatSavings = value }
            draft.savingsGoal = flatSavings
            draft.savingsPercent = usesPercent ? percentSavings : nil
        }
    }

    private func move(by delta: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            step += delta
        }
    }

    private func save() {
        guard canContinue else { return }
        // Preserve existing itemized data. A resumed legacy onboarding with
        // multiple items uses the established editors instead of flattening it.
        if !hasItemizedPlan {
            if plan.incomeTotal != draft.incomeTotal {
                if let source = plan.incomeSources.first {
                    source.amount = draft.incomeTotal
                    source.affirmedAt = .now
                } else {
                    plan.incomeSources.append(IncomeSource(name: "Income", amount: draft.incomeTotal))
                }
            }
            if plan.fixedTotal != draft.fixedTotal {
                if let expense = plan.fixedExpenses.first {
                    expense.amount = draft.fixedTotal * expense.effectiveCadence.divisorToMonthly
                } else if draft.fixedTotal > 0 {
                    plan.fixedExpenses.append(FixedExpense(name: "Recurring expenses", amount: draft.fixedTotal))
                }
            }
            if plan.savingsAmount != draft.savingsAmount || plan.savingsGoals.first?.percent != draft.savingsPercent {
                if let goal = plan.savingsGoals.first {
                    goal.amount = flatSavings
                    goal.percent = draft.savingsPercent
                } else {
                    plan.savingsGoals.append(SavingsGoal(name: "Savings", amount: flatSavings, percent: draft.savingsPercent))
                }
            }
        }
        do {
            try modelContext.save()
            HapticFeedback.lightImpact()
            onComplete()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private var title: String {
        switch step {
        case 0: "Know what you can spend today"
        case 1: "Protect the important stuff first."
        case 2: "Use it today,\nor keep it for later."
        case 3: "What's coming in?"
        case 4: "What's recurring every month?"
        default: "What are you saving?"
        }
    }
    private var detail: String {
        switch step {
        case 0: "Left turns your monthly plan into one clear number for everyday spending."
        case 1: "Bills in your plan are already covered. You only log everyday purchases."
        case 2: "Whatever you don’t spend carries forward. Larger days use what you’ve built up, and Left adjusts automatically."
        case 3: "Take-home pay you expect this month. You can split it into sources later."
        case 4: "Rent, utilities, insurance. A rough total is fine. You can itemize it in Plan."
        default: "A flat amount, or a share of income so it eases off in a lighter month."
        }
    }
}

// Each illustration is a flat color shape under a pencil layer drawn for a
// light ground. In dark mode only the pencil layer is inverted, so its lines
// read on the dark ground and the color shape stays as drawn.
private struct OnboardingArtworkContrast: ViewModifier {
    let isDark: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isDark {
            content.colorInvert()
        } else {
            content
        }
    }
}

// The amount's caret, a 3pt bar that blinks like the system's. It holds steady
// with Reduce Motion.
private struct OnboardingCaret: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.leftTextPrimary)
            .frame(width: 3, height: height)
            .opacity(isDimmed ? 0 : 1)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.5).repeatForever()) { isDimmed = true }
            }
    }
}
