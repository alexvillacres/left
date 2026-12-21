import SwiftUI
import SwiftData
import UIKit

struct TodayView: View {
    @Query(sort: \MonthPlan.monthStart, order: .reverse) private var plans: [MonthPlan]
    @State private var activeSpendingSheet: ActiveSpendingSheet?
    @State private var isSettingAside = false
    @State private var isShowingBalance = false
    // Set aside opens full screen once the balance modal has gone.
    // The one-time hint under the balance retires the first time the
    // breakdown is opened, and never returns.
    @AppStorage("hasOpenedBalanceBreakdown") private var hasOpenedBalanceBreakdown = false
    @State private var balanceBreakdownHeight: CGFloat = 0
    @State private var pastDate: Date? = nil
    @State private var hasStartedAddButtonEntrance = false
    @State private var isAddButtonExpanded = false
    @State private var isAddButtonOpaque = false
    @Namespace private var addSpendingMorph
    private static let addSpendingMorphID = "add-spending"
    var animateAddButtonEntrance = false
    // Owned by the root so it can also cover the tab bar.
    var coversZoomCorners: Binding<Bool> = .constant(false)
    var onSetUpIncome: () -> Void = {}
    @Environment(\.deleteSpending) private var deleteSpending
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let addButtonSize: CGFloat = 56
    private static let listFadeHeight: CGFloat = 140

    /// Presents or removes a full-screen cover without the system slide.
    /// SwiftUI's flag alone still lets UIKit slide the cover up, so UIKit
    /// animation is paused around the change and resumed once the cover is
    /// presented or removed. The modal fades itself in SwiftUI.
    static func withoutCoverAnimation(_ change: () -> Void) {
        UIView.setAnimationsEnabled(false)
        var transaction = SwiftUI.Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            UIView.setAnimationsEnabled(true)
        }
    }
    // HeroMoneyText's font already scales with Dynamic Type.
    private let heroSize: CGFloat = 44
    // Chevron after "left", proportioned from Paper "Normal · reserved slot"
    // and scaled from the "left" size (heroSize × 2/3) with Dynamic Type:
    // glyph 0.44× as wide as that size, ink 0.72× after the word, centered
    // 0.34× above the baseline (the middle of the "l", not the baseline).
    // IconChevronDown's glyph fills 56% of its frame, which sets the frame.
    @ScaledMetric(relativeTo: .largeTitle) private var heroChevronSize: CGFloat = 44 * 2 / 3 * 0.79
    @ScaledMetric(relativeTo: .largeTitle) private var heroChevronGap: CGFloat = 44 * 2 / 3 * 0.55
    @ScaledMetric(relativeTo: .largeTitle) private var heroChevronLift: CGFloat = 44 * 2 / 3 * 0.34
    // The dial's chevron after "left today", sized from its 15-point label
    // by the same 0.79 ratio as the hero chevron.
    @ScaledMetric(relativeTo: .subheadline) private var dialChevronSize: CGFloat = 15 * 0.79

    private struct ActiveSpendingSheet: Identifiable {
        let id = UUID()
        var transaction: Transaction?
    }

    private typealias DaySnapshot = BalanceDay

    private var plan: MonthPlan? {
        planContaining(displayedDate)
    }

    private var displayedDate: Date { pastDate ?? .now }
    private var isToday: Bool { pastDate == nil }

    private var balanceDate: Date {
        guard let pastDate else { return .now }
        let startOfNextDay = Calendar.current.date(byAdding: .day, value: 1, to: pastDate)!
        return startOfNextDay.addingTimeInterval(-1)
    }

    private var transactionDate: Date {
        guard let pastDate else { return .now }
        let calendar = Calendar.current
        let currentTime = calendar.dateComponents([.hour, .minute, .second], from: .now)
        return calendar.date(bySettingHour: currentTime.hour ?? 0,
                             minute: currentTime.minute ?? 0,
                             second: currentTime.second ?? 0,
                             of: pastDate) ?? pastDate
    }

    var body: some View {
        let snapshot = plan.map(makeSnapshot)
        let showsDial = snapshot != nil && plan?.needsIncomeSetup == false

        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    if let plan, let snapshot, showsDial {
                        dialSection(plan: plan, snapshot: snapshot)
                    } else {
                        heroSection(plan: plan, snapshot: snapshot,
                                    maxBreakdownHeight: geometry.size.height * 0.45)
                    }
                    VStack(spacing: 0) {
                        if let snapshot, snapshot.transactions.isEmpty {
                            TodayEmptyState(isToday: isToday, needsIncomeSetup: plan?.needsIncomeSetup ?? false)
                        } else {
                            transactionsSection(snapshot?.transactions ?? [], crossingEntry: snapshot?.crossingEntry,
                                                onSurface: showsDial)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(showsDial ? Color.leftSurface : Color.leftBackground)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            }
            .accessibilityAction(named: "Previous day") {
                shiftDay(-1)
            }
            .accessibilityAction(named: "Next day") {
                shiftDay(1)
            }
            .overlay(alignment: .bottomTrailing) {
                if plan != nil {
                    addSpendingButton
                }
            }
            .background(Color.leftBackground.ignoresSafeArea())
        }
        .onChange(of: activeSpendingSheet?.id) { _, id in
            if id == nil { coversZoomCorners.wrappedValue = false }
        }
        .fullScreenCover(item: $activeSpendingSheet) { sheet in
            if let plan {
                AddSpendingView(plan: plan, date: transactionDate, transaction: sheet.transaction)
                // Editing opens from a list row, which is not the morph source.
                .morphDestination(id: Self.addSpendingMorphID,
                                  in: addSpendingMorph,
                                  active: sheet.transaction == nil && !reduceMotion)
            }
        }
        // With the dial, the breakdown is a centered modal over the whole
        // screen, tab bar included, so nothing beneath shifts. The cover's
        // own slide is turned off; the modal fades and scales itself.
        .fullScreenCover(isPresented: Binding(get: { showsDial && isShowingBalance },
                                              set: { isShowingBalance = $0 })) {
            if let snapshot {
                TodayBalanceModal(day: snapshot, isToday: isToday,
                                  setAsideLimit: canSetAside ? plan?.setAsideLimit(on: .now) : nil,
                                  onSaveSetAside: saveSetAside,
                                  onClose: { Self.withoutCoverAnimation { isShowingBalance = false } })
            }
        }
        .fullScreenCover(isPresented: $isSettingAside) {
            if let plan {
                SetAsideView(plan: plan)
            }
        }
    }

    // MARK: - Date

    @ViewBuilder
    private var periodRow: some View {
        PeriodNavigationRow(
            stepper: PeriodStepper(previousLabel: "Previous day",
                                   nextLabel: "Next day",
                                   canGoPrevious: navigationTarget(for: -1) != nil,
                                   canGoNext: navigationTarget(for: 1) != nil,
                                   onPrevious: { shiftDay(-1) },
                                   onNext: { shiftDay(1) })
        ) {
            PeriodPill(
                label: dayLabel(displayedDate),
                isEnabled: selectableDays.count > 1,
                cornerRadius: AppSpacing.xs,
                accessibilityLabel: isToday
                    ? "Today, \(displayedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()))"
                    : displayedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()),
                accessibilityHint: "Choose another day this month"
            ) {
                if !isToday {
                    Button("Return to Today") { selectDay(.now) }
                    Divider()
                }
                ForEach(selectableDays, id: \.self) { day in
                    Button {
                        selectDay(day)
                    } label: {
                        if Calendar.current.isDate(day, inSameDayAs: displayedDate) {
                            Label(dayLabel(day), image: "IconCheckmark")
                        } else {
                            Text(dayLabel(day))
                        }
                    }
                }
            }
        }
    }

    private func dayLabel(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    // The days the pill can reach: this plan's month from the day the plan
    // started up to today, newest first.
    private var selectableDays: [Date] {
        guard let plan else { return [] }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        guard let range = calendar.range(of: .day, in: .month, for: plan.calendarMonth) else { return [] }

        return range.compactMap { offset -> Date? in
            guard let day = calendar.date(byAdding: .day, value: offset - 1, to: plan.calendarMonth) else {
                return nil
            }
            let start = calendar.startOfDay(for: day)
            return start <= todayStart && start >= plan.firstActiveDate ? start : nil
        }
        .reversed()
    }

    private func selectDay(_ day: Date) {
        let calendar = Calendar.current
        guard !calendar.isDate(day, inSameDayAs: displayedDate) else { return }
        let todayStart = calendar.startOfDay(for: .now)

        withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) {
            pastDate = day >= todayStart ? nil : day
        }
        HapticFeedback.lightImpact()
    }

    private func shiftDay(_ delta: Int) {
        guard let target = navigationTarget(for: delta) else { return }

        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        let newPastDate: Date? = target >= todayStart ? nil : target
        if let oldDate = pastDate, let newPastDate, calendar.isDate(oldDate, inSameDayAs: newPastDate) {
            return
        }
        guard pastDate != nil || newPastDate != nil else { return }

        withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) {
            pastDate = newPastDate
        }
        HapticFeedback.lightImpact()
    }

    private func navigationTarget(for delta: Int) -> Date? {
        guard delta != 0, !plans.isEmpty else { return nil }

        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        guard let adjacentDay = calendar.date(byAdding: .day,
                                              value: delta,
                                              to: calendar.startOfDay(for: displayedDate)),
              adjacentDay <= todayStart else { return nil }

        if let adjacentPlan = planContaining(adjacentDay) {
            // A plan that started mid-month has no days before its start:
            // going back crosses to the previous plan, if there is one.
            if adjacentDay >= adjacentPlan.firstActiveDate { return adjacentDay }
            if delta > 0 { return adjacentPlan.firstActiveDate }
        }

        // A plan is only created when the app runs in a given month. If the app
        // skipped a month, one step crosses the gap instead of trapping the
        // user on the edge of the nearest stored plan.
        let adjacentMonthStart = calendar.leftMonthStart(for: adjacentDay)
        if delta < 0 {
            guard let previousPlan = plans
                .filter({ $0.calendarMonth < adjacentMonthStart })
                .max(by: { $0.calendarMonth < $1.calendarMonth }),
                  let nextMonth = calendar.date(byAdding: .month,
                                                value: 1,
                                                to: previousPlan.calendarMonth),
                  let lastDay = calendar.date(byAdding: .day, value: -1, to: nextMonth) else {
                return nil
            }
            return lastDay
        }

        return plans
            .filter({ $0.calendarMonth > adjacentMonthStart && $0.calendarMonth <= todayStart })
            .min(by: { $0.calendarMonth < $1.calendarMonth })?
            .calendarMonth
    }

    private func planContaining(_ date: Date) -> MonthPlan? {
        plans.first {
            Calendar.current.isDate($0.calendarMonth, equalTo: date, toGranularity: .month)
        }
    }

    // MARK: - Hero

    private func heroSection(plan: MonthPlan?, snapshot: DaySnapshot?,
                             maxBreakdownHeight: CGFloat) -> some View {
        let overspent = plan.map { !$0.needsIncomeSetup } == true && isOverspent(snapshot)
        let needsIncome = plan?.needsIncomeSetup == true
        return ScreenHeader {
            periodRow

            ScreenHeadlineSlot {
                if let plan, needsIncome {
                    incomeSetup(plan)
                } else {
                    VStack(spacing: AppSpacing.sm) {
                        heroAmount(snapshot: snapshot)
                            // Expanding the explanation must not compress the headline.
                            .fixedSize(horizontal: false, vertical: true)

                        if overspent, let plan, let snapshot {
                            if let caption = overspentCaption(plan: plan, snapshot: snapshot) {
                                Text(caption)
                                    .font(.dmSansSupporting(weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .transition(.opacity)
                            }
                        } else if showsBreakdownHint(plan: plan, snapshot: snapshot) {
                            // Decorative: VoiceOver already hears the button's hint.
                            Text("Tap to see how it adds up")
                                .font(.dmSansSupporting())
                                .foregroundStyle(Color.leftTextTertiary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                                .transition(.opacity)
                        }
                    }
                }
            }

            if !needsIncome {
                if let snapshot {
                    // Grow the ground to move spending down. At larger text
                    // sizes, scroll the explanation so spending stays reachable.
                    ScrollView {
                        balanceBreakdown(snapshot)
                            .fixedSize(horizontal: false, vertical: true)
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: BalanceBreakdownHeightKey.self,
                                                           value: geometry.size.height)
                                }
                            }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: isShowingBalance ? min(balanceBreakdownHeight, maxBreakdownHeight) : 0)
                    .opacity(isShowingBalance ? 1 : 0)
                    .accessibilityHidden(!isShowingBalance)
                    .padding(.top, isShowingBalance ? AppSpacing.xl : 0)
                    .padding(.bottom, isShowingBalance ? AppSpacing.sm : 0)
                    .onPreferenceChange(BalanceBreakdownHeightKey.self) { height in
                        balanceBreakdownHeight = height
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: overspent)
    }

    // The dial replaces the header once there is a balance to show; setup
    // and income gaps keep the plain headline.
    private func dialSection(plan: MonthPlan, snapshot: DaySnapshot) -> some View {
        let overspent = isOverspent(snapshot)
        return VStack(spacing: 0) {
            periodRow
                .padding(.horizontal, AppSpacing.xl)
                .padding(.top, AppSpacing.xs)
                .foregroundStyle(Color.leftTextPrimary, Color.leftTextSecondary, Color.leftTextSecondary)
                .environment(\.periodPillFill, Color.leftNeutralFill)

            // The day, not the moment: snapshot.date is now, which changes on
            // every render and would make the dial snap instead of turn.
            TodayDial(day: Calendar.current.startOfDay(for: snapshot.date),
                      remaining: snapshot.displayedRemaining,
                      dayGain: snapshot.allowanceLeft,
                      spentToday: snapshot.displayedSpent) {
                VStack(spacing: AppSpacing.xxs) {
                    dialAmount(snapshot: snapshot)

                    if overspent {
                        if let caption = overspentCaption(plan: plan, snapshot: snapshot) {
                            Text(caption)
                                .font(.dmSansSupporting(weight: .medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, AppSpacing.xxs)
                                .transition(.opacity)
                        }
                    } else if showsBreakdownHint(plan: plan, snapshot: snapshot) {
                        Text("Tap to see how it adds up")
                            .font(.dmSansSupporting())
                            .foregroundStyle(Color.leftTextTertiary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, AppSpacing.xxs)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.bottom, AppSpacing.sm)
            }
        }
        .background(Color.leftBackground)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: overspent)
    }

    private func dialAmount(snapshot: DaySnapshot) -> some View {
        let amount = snapshot.headlineAmount
        let isWhole = amount.rounded(scale: 0, mode: .plain) == amount
        let state = snapshot.isOver ? "over" : "left"
        return Button {
            Self.withoutCoverAnimation { isShowingBalance = true }
            hasOpenedBalanceBreakdown = true
        } label: {
            VStack(spacing: 0) {
                HeroMoneyText(amount: amount, size: heroSize, weight: .medium, showsCents: !isWhole)
                    .foregroundStyle(Color.leftTextPrimary)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .spring(duration: 0.4), value: snapshot.remaining)
                // The chevron says the number opens, as on the old headline.
                HStack(spacing: AppSpacing.xxs) {
                    Text(isToday ? "\(state) today" : state)
                        .font(.dmSans(size: 15, relativeTo: .subheadline))
                        .foregroundStyle(snapshot.isOver ? Color.leftFeedbackNegative : Color.leftTextTertiary)
                    AppIcon(asset: "IconChevronDown", size: dialChevronSize)
                        .foregroundStyle(Color.leftIconMuted)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(amount.formatted(.currency(code: "USD"))) \(state)\(isToday ? (snapshot.isOver ? " today" : " to spend today") : " on " + snapshot.date.formatted(.dateTime.month(.wide).day()))")
        .accessibilityHint("Shows how your balance adds up: the allowance, carried-forward balance, and logged spending based on your plan, and lets you set money aside")
    }

    // Shown once there is spending to explain, until the breakdown is opened.
    private func showsBreakdownHint(plan: MonthPlan?, snapshot: DaySnapshot?) -> Bool {
        guard !hasOpenedBalanceBreakdown, !isShowingBalance, snapshot != nil,
              let plan, !plan.transactions.isEmpty else { return false }
        return true
    }

    // Compare at display precision so a fractional-cent deficit that shows as
    // $0.00 never shows a negative state.
    private func isOverspent(_ snapshot: DaySnapshot?) -> Bool {
        snapshot?.isOver ?? false
    }

    private func overspentCaption(plan: MonthPlan, snapshot: DaySnapshot) -> String? {
        plan.deficitCaption(for: snapshot)
    }

    private func balanceBreakdown(_ snapshot: DaySnapshot) -> some View {
        TodayBalanceBreakdown(day: snapshot, onSetAside: canSetAside ? { isSettingAside = true } : nil)
    }

    // Saved from the balance card with no confirm step, so Today offers
    // Undo instead.
    private func saveSetAside(_ amount: Decimal, name: String) {
        guard let plan else { return }
        let entry = SavingsAllocation(name: name, amount: amount, date: .now)
        plan.savingsAllocations.append(entry)
        deleteSpending.offerUndoForNewSetAside(entry)
    }

    // Setting aside happens now, so it is offered only on today and only
    // when there is at least a cent left to move.
    private var canSetAside: Bool {
        guard isToday, let plan, !plan.needsIncomeSetup else { return false }
        return plan.setAsideLimit(on: .now) > 0
    }

    @ViewBuilder
    private func heroAmount(snapshot: DaySnapshot?) -> some View {
        if let snapshot {
            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.12)) {
                    isShowingBalance.toggle()
                    hasOpenedBalanceBreakdown = true
                }
            } label: {
                // "left" names the number now that there is no screen title;
                // the hero steps down a size before it would wrap.
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xxs) {
                    // Only the state word takes the negative color.
                    HeroMoneyText(amount: snapshot.headlineAmount, size: heroSize, weight: .medium,
                                  suffix: snapshot.isOver ? "over" : "left",
                                  suffixColor: snapshot.isOver ? .leftFeedbackNegative : .leftTextTertiary,
                                  suffixSizeRatio: 2.0 / 3.0)
                        .foregroundStyle(Color.leftTextPrimary)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(duration: 0.4), value: snapshot.remaining)

                    // The day arrows' chevron turned down, lighter than
                    // "left", with a clear gap: says the number opens.
                    AppIcon(asset: "IconChevronDown", size: heroChevronSize)
                        .foregroundStyle(Color.leftIconMuted)
                        .rotationEffect(.degrees(isShowingBalance ? 180 : 0))
                        .padding(.leading, heroChevronGap - AppSpacing.xxs)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + heroChevronLift }
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(snapshot.headlineAmount.formatted(.currency(code: "USD"))) \(snapshot.isOver ? "over" : "left")\(isToday ? (snapshot.isOver ? " today" : " to spend today") : " on " + snapshot.date.formatted(.dateTime.month(.wide).day()))")
            .accessibilityValue(isShowingBalance ? "Expanded" : "Collapsed")
            .accessibilityHint(isShowingBalance
                               ? "Hides the balance breakdown"
                               : "Shows how your balance adds up: the allowance, carried-forward balance, and logged spending based on your plan, and lets you set money aside")
        } else {
            Text("$–")
                .font(.dmSans(size: heroSize, weight: .medium, relativeTo: .largeTitle))
                .foregroundStyle(.secondary)
        }
    }

    private func incomeSetup(_ plan: MonthPlan) -> some View {
        let month = plan.calendarMonth.formatted(.dateTime.month(.wide))
        // Match the spacing used by other headline supporting lines.
        return VStack(spacing: AppSpacing.sm) {
            (Text("$–") + Text(" left").font(.dmSans(size: heroSize * 2 / 3, relativeTo: .largeTitle)))
                .font(.dmSans(size: heroSize, weight: .medium, relativeTo: .largeTitle))
                .foregroundStyle(Color.leftTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Daily balance unavailable, income incomplete")
            if Calendar.current.isDate(plan.calendarMonth, equalTo: .now, toGranularity: .month) {
                Button(action: onSetUpIncome) {
                    HStack(spacing: AppSpacing.xs) {
                        Text("Add \(month) income")
                        AppIcon(asset: "IconChevronRight", size: 12)
                    }
                    .font(.dmSans(.subheadline, weight: .medium))
                    .padding(.horizontal, AppSpacing.md)
                    .frame(minHeight: 44)
                    .background(Color.leftNeutralFill, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text("Income wasn’t set for \(month).")
                    .font(.dmSansSupporting())
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Transactions

    // Today's one add action; it always means logging spending.
    private var addSpendingButton: some View {
        Button {
            activeSpendingSheet = ActiveSpendingSheet()
            blendZoomCorners()
        } label: {
            AppIcon(asset: "IconPlus", size: 20)
                .foregroundStyle(Color.leftTextOnAccent)
                .frame(width: Self.addButtonSize, height: Self.addButtonSize)
                .background(Circle().fill(Color.leftAccent))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .morphSource(id: Self.addSpendingMorphID,
                     in: addSpendingMorph,
                     cornerRadius: Self.addButtonSize / 2,
                     active: !reduceMotion)
        .scaleEffect(addButtonVisibleImmediately || isAddButtonExpanded ? 1 : 0, anchor: .center)
        .opacity(addButtonVisibleImmediately || isAddButtonOpaque ? 1 : 0)
        .padding(AppSpacing.xl)
        .accessibilityLabel("Add spending")
        .onAppear {
            guard animateAddButtonEntrance, !reduceMotion,
                  !hasStartedAddButtonEntrance else { return }
            hasStartedAddButtonEntrance = true
            withAnimation(.smooth(duration: 0.14).delay(0.02)) {
                isAddButtonOpaque = true
            }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82).delay(0.04)) {
                isAddButtonExpanded = true
            }
        }
    }

    // The system zoom keeps the cover clipped to the display's corner radius
    // until it settles, so light Today would show in the corners. Darken
    // behind it once the cover nearly fills the screen, then let go.
    private func blendZoomCorners() {
        guard !reduceMotion else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            guard activeSpendingSheet != nil else { return }
            withAnimation(.easeIn(duration: 0.12)) {
                coversZoomCorners.wrappedValue = true
            }
            try? await Task.sleep(for: .seconds(1))
            coversZoomCorners.wrappedValue = false
        }
    }

    private var addButtonVisibleImmediately: Bool {
        !animateAddButtonEntrance || reduceMotion
    }

    private func transactionsSection(_ transactions: [Transaction], crossingEntry: Transaction?,
                                     onSurface: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            transactionList(transactions, crossingEntry: crossingEntry,
                            ground: onSurface ? Color.leftSurface : Color.leftBackground,
                            bottomMargin: onSurface ? Self.listFadeHeight : Self.addButtonSize + AppSpacing.xl * 2)
        }
        .padding(.top, AppSpacing.xs)
        // On the dial's surface, rows fade out as they scroll toward the add button.
        .overlay(alignment: .bottom) {
            if onSurface {
                LinearGradient(colors: [Color.leftSurface.opacity(0), Color.leftSurface],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.85))
                    .frame(height: Self.listFadeHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func transactionList(_ transactions: [Transaction], crossingEntry: Transaction?,
                                 ground: Color, bottomMargin: CGFloat) -> some View {
        List {
            ForEach(transactions) { tx in
                Button {
                    activeSpendingSheet = ActiveSpendingSheet(transaction: tx)
                } label: {
                    TransactionRow(transaction: tx, marksZeroCrossing: isShowingBalance && plan?.needsIncomeSetup == false && crossingEntry?.id == tx.id)
                        .padding(.horizontal, AppSpacing.xl)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(ground)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        deleteSpending(tx)
                    } label: {
                        Label("Delete", image: "IconTrash")
                    }
                    .tint(Color.leftDestructiveFill)
                }
            }
        }
        .listStyle(.plain)
        // The last row scrolls clear of the add button and, on the dial's
        // surface, out of the fade.
        .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ground)
    }

    // Use the same model snapshot for the headline, explanation, and list.
    private func makeSnapshot(for plan: MonthPlan) -> DaySnapshot {
        plan.balanceDay(on: balanceDate)
    }
}

private struct BalanceBreakdownHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(
        for: MonthPlan.self, IncomeSource.self, SavingsGoal.self, FixedExpense.self, Transaction.self,
        configurations: config
    )
    let cal = Calendar.current
    let start = cal.startOfDay(for: cal.date(from: cal.dateComponents([.year, .month], from: .now))!)
    let plan = MonthPlan(monthStart: start, monthlyIncome: 0, savingsGoal: 1000)
    container.mainContext.insert(plan)
    plan.incomeSources.append(IncomeSource(name: "Salary", amount: 4700, cadence: .fixed, affirmedAt: .now))
    plan.incomeSources.append(IncomeSource(name: "Client X", amount: 1500, cadence: .variable))
    plan.fixedExpenses.append(FixedExpense(name: "Rent", amount: 1800))
    plan.transactions.append(Transaction(amount: 14.50, category: .food, note: "Lunch"))
    plan.transactions.append(Transaction(amount: 4.75, category: .coffee))
    return TodayView()
        .modelContainer(container)
}
