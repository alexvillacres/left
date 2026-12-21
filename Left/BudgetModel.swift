import Foundation
import SwiftData

// MARK: - MonthPlan
// One record per calendar month. Snapshots income / expenses / savings
// so past months stay historically accurate when your income changes.
// Rollover remains derived: carriedGross caches the prior plan's final position,
// carriedAllocated is the only stored money decision, and carryAnnouncedAt is
// bookkeeping so that decision is offered once.

@Model
final class MonthPlan {
    // Optional at the storage layer so stores created before stable identities
    // can lightweight-migrate. PersistentStore backfills it before use.
    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }

    // First day of the month, normalized to startOfDay. Unique per month.
    @Attribute(.unique) var monthStart: Date

    // Legacy scalar income. New plans read sources; old plans use this only
    // through incomeTotal's fallback.
    var monthlyIncome: Decimal

    // The flat dollar goal. Still holds the last flat value while the plan is
    // on a percentage target, so switching back restores what you had.
    var savingsGoal: Decimal

    // Non-nil means savings scale with income at this percent (0...100).
    // Optional so existing plans migrate straight to the flat-amount target.
    var savingsPercent: Decimal?

    // Legacy plan-level cadence. New code reads cadence from IncomeSource.
    var incomeCadence: IncomeCadence?

    // Legacy plan-level affirmation timestamp. New code writes IncomeSource.
    var incomeConfirmedAt: Date?

    // When this record was made, which is not the same as when its month
    // started — install on the 14th and the plan is a day old in a half-spent
    // month. Windows count from here. Optional for migration.
    var createdAt: Date?

    // Recomputed on launch so later edits to history still flow forward.
    // Optional keeps stores from before cross-month carry readable as zero.
    var carriedGross: Decimal?

    // This survives reconciliation because only the user can decide that part
    // of an inherited surplus belongs in savings.
    var carriedAllocated: Decimal = 0

    // Delivery state belongs to this boundary, not to the plan template.
    // Optional keeps stores from before the month-open summary migratable.
    var carryAnnouncedAt: Date?

    // Prevents a dismissed "nothing spent" catch-up prompt from returning
    // for the same quiet period. It is only an acknowledgement; spending
    // remains represented by transactions.
    var catchUpAcknowledgedThrough: Date?

    // The last day the inline catch-up reminder was shown. Showing it is not
    // an acknowledgement of the uncovered spending period.
    var catchUpPromptShownAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \IncomeSource.plan)
    var incomeSources: [IncomeSource] = []

    @Relationship(deleteRule: .cascade, inverse: \SavingsGoal.plan)
    var savingsGoals: [SavingsGoal] = []

    @Relationship(deleteRule: .cascade, inverse: \SavingsAllocation.plan)
    var savingsAllocations: [SavingsAllocation] = []

    @Relationship(deleteRule: .cascade, inverse: \FixedExpense.plan)
    var fixedExpenses: [FixedExpense] = []

    @Relationship(deleteRule: .cascade, inverse: \Transaction.plan)
    var transactions: [Transaction] = []

    init(monthStart: Date,
         monthlyIncome: Decimal,
         savingsGoal: Decimal,
         savingsPercent: Decimal? = nil,
         incomeCadence: IncomeCadence? = nil,
         createdAt: Date? = .now,
         id: UUID = UUID()) {
        self.stableID = id
        self.monthStart = Calendar.current.leftMonthStart(for: monthStart)
        self.monthlyIncome = monthlyIncome
        self.savingsGoal = savingsGoal
        self.savingsPercent = savingsPercent
        self.incomeCadence = incomeCadence
        self.createdAt = createdAt
    }

    // Each month owns its amounts. Sources that do not repeat keep their name
    // and duration, but need a new amount before the next allowance is shown.
    // The stored cadence values remain unchanged for existing stores/backups.
    // A continuing plan is active from the 1st, however late in the month the
    // app first opens. Only a person's very first plan starts mid-month (025).
    func clone(for monthStart: Date) -> MonthPlan {
        let hasLegacyIncomeOnly = incomeSources.isEmpty
        let targetMonth = Calendar.current.leftMonthStart(for: monthStart)
        let plan = MonthPlan(monthStart: monthStart,
                             monthlyIncome: hasLegacyIncomeOnly ? monthlyIncome : 0,
                             savingsGoal: savingsGoal,
                             savingsPercent: savingsPercent,
                             incomeCadence: hasLegacyIncomeOnly ? incomeCadence : nil,
                             createdAt: targetMonth)
        let sources = hasLegacyIncomeOnly && monthlyIncome > 0
            ? [IncomeSource(name: "Income", amount: monthlyIncome,
                            cadence: incomeCadence ?? .fixed)]
            : incomeSources
        plan.monthlyIncome = 0
        plan.incomeSources = sources.compactMap {
            guard $0.covers(month: targetMonth) else { return nil }
            return IncomeSource(name: $0.name,
                                amount: $0.carriesAmountForward ? $0.amount : 0,
                                cadence: $0.effectiveCadence,
                                inherited: true,
                                startsOn: $0.startsOn,
                                endsAfter: $0.endsAfter)
        }
        plan.savingsGoals = savingsGoals.map {
            SavingsGoal(name: $0.name, amount: $0.amount, percent: $0.percent)
        }
        plan.fixedExpenses = fixedExpenses.compactMap {
            guard $0.covers(month: targetMonth) else { return nil }
            return FixedExpense(name: $0.name,
                                amount: $0.amount,
                                cadence: $0.effectiveCadence,
                                startsOn: $0.startsOn,
                                endsAfter: $0.endsAfter)
        }
        return plan
    }

    func nextMonth(calendar: Calendar = .current) -> MonthPlan {
        let start = calendar.date(byAdding: .month, value: 1, to: calendarMonth)!
        return clone(for: start)
    }
}

// MARK: - Income cadence
// Legacy raw values now express whether the amount repeats in the next plan.
// Keep the stored cases so existing SwiftData stores and backups stay readable.

enum IncomeCadence: String, Codable, CaseIterable, Identifiable {
    case fixed, variable

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fixed: "Amount repeats"
        case .variable: "New amount each month"
        }
    }

}

extension MonthPlan {
    // The plan's month at midnight on the 1st in the current time zone. Read
    // this, not the stored monthStart, wherever a plan meets a date, so a
    // change of time zone never makes December look like November.
    var calendarMonth: Date {
        Calendar.current.leftMonth(ofStored: monthStart)
    }

    var effectiveCreatedAt: Date {
        createdAt ?? calendarMonth
    }

    var needsIncomeSetup: Bool {
        activeIncomeSources.contains(where: \.needsMonthlyAmount)
            || (activeIncomeSources.isEmpty && incomeTotal <= 0)
    }
}

// MARK: - Income source

@Model
final class IncomeSource {
    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }
    var name: String
    var amount: Decimal
    var cadence: IncomeCadence?
    var affirmedAt: Date?
    var inherited: Bool = false
    var startsOn: Date? {
        didSet {
            let normalized = startsOn.map { Calendar.current.leftMonth(ofStored: $0) }
            if startsOn != normalized { startsOn = normalized }
        }
    }
    var endsAfter: Date? {
        didSet {
            let normalized = endsAfter.map { Calendar.current.leftMonth(ofStored: $0) }
            if endsAfter != normalized { endsAfter = normalized }
        }
    }
    var plan: MonthPlan?

    init(name: String,
         amount: Decimal,
         cadence: IncomeCadence = .fixed,
         affirmedAt: Date? = nil,
         inherited: Bool = false,
         startsOn: Date? = nil,
         endsAfter: Date? = nil,
         id: UUID = UUID()) {
        self.stableID = id
        self.name = name
        self.amount = amount
        self.cadence = cadence
        self.affirmedAt = affirmedAt
        self.inherited = inherited
        self.startsOn = startsOn.map { Calendar.current.leftMonth(ofStored: $0) }
        self.endsAfter = endsAfter.map { Calendar.current.leftMonth(ofStored: $0) }
    }

    var effectiveCadence: IncomeCadence {
        cadence ?? .fixed
    }

    var carriesAmountForward: Bool {
        effectiveCadence == .fixed
    }

    var needsMonthlyAmount: Bool {
        // Previously entered amounts remain valid when upgrading. Only the
        // empty placeholders created at a new boundary need an amount.
        inherited && !carriesAmountForward && amount == 0 && affirmedAt == nil
    }
}

// MARK: - Savings
// A flat amount is right for "I owe my Roth $583 a month". A percentage is
// right for variable income — it scales with the month instead of eating the
// whole daily budget in a lean one.

enum SavingsTarget: Equatable {
    case amount(Decimal)
    case percentOfIncome(Decimal)
}

@Model
final class SavingsGoal {
    static let maxPercent: Decimal = 100

    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }
    var name: String

    // The flat dollar goal. Like MonthPlan's legacy pair, this preserves the
    // last flat value while percent is non-nil so mode switches are reversible.
    var amount: Decimal
    var percent: Decimal?
    var plan: MonthPlan?

    init(name: String, amount: Decimal, percent: Decimal? = nil, id: UUID = UUID()) {
        self.stableID = id
        self.name = name
        self.amount = max(0, amount)
        self.percent = percent.map { min(max(0, $0), Self.maxPercent) }
    }

    var target: SavingsTarget {
        get {
            if let percent {
                .percentOfIncome(percent)
            } else {
                .amount(amount)
            }
        }
        set {
            switch newValue {
            case .amount(let value):
                amount = max(0, value)
                percent = nil
            case .percentOfIncome(let value):
                percent = min(max(0, value), Self.maxPercent)
            }
        }
    }

    var usesPercent: Bool {
        percent != nil
    }

    func resolvedAmount(income: Decimal) -> Decimal {
        switch target {
        case .amount(let value):
            return max(0, value)
        case .percentOfIncome(let percent):
            let cappedPercent = min(max(0, percent), Self.maxPercent)
            return (max(0, income) * cappedPercent / 100).roundedToCents()
        }
    }
}

// A set-aside: money the user took out of what's left on `date`, for savings
// or a larger purchase. It lowers the balance from that moment on but is not
// spending, so it never enters `spent(...)` or spending totals. Confirmation
// stays separate because Left cannot make or verify a transfer.
@Model
final class SavingsAllocation {
    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }
    var name: String
    var amount: Decimal
    var date: Date
    var confirmedAt: Date?
    var plan: MonthPlan?

    init(name: String,
         amount: Decimal,
         date: Date = .now,
         confirmedAt: Date? = nil,
         id: UUID = UUID()) {
        self.stableID = id
        self.name = name
        self.amount = amount
        self.date = date
        self.confirmedAt = confirmedAt
    }
}

extension MonthPlan {
    static let maxSavingsPercent = SavingsGoal.maxPercent

    var savingsTarget: SavingsTarget {
        get {
            if let savingsPercent {
                .percentOfIncome(savingsPercent)
            } else {
                .amount(savingsGoal)
            }
        }
        set {
            switch newValue {
            case .amount(let value):
                savingsGoal = max(0, value)
                savingsPercent = nil
            case .percentOfIncome(let percent):
                savingsPercent = min(max(0, percent), Self.maxSavingsPercent)
            }
        }
    }

    var usesPercentSavings: Bool {
        savingsPercent != nil
    }

    // Dollars set aside this month, whichever shape the target takes.
    // This is what the budget math consumes — nothing else reads savingsGoal.
    var savingsAmount: Decimal {
        savingsAmount(for: incomeTotal)
    }

    // Used by DerivationBar while an income sheet is previewing a draft. All
    // percent goals resolve against that draft, not the persisted income.
    func savingsAmount(for income: Decimal) -> Decimal {
        if !savingsGoals.isEmpty {
            return savingsGoals.reduce(0) { partial, goal in
                partial + goal.resolvedAmount(income: income)
            }
        }

        return switch savingsTarget {
        case .amount(let value):
            max(0, value)
        case .percentOfIncome(let percent):
            (max(0, income) * percent / 100).roundedToCents()
        }
    }
}

extension Decimal {
    func rounded(scale: Int, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var result = Decimal()
        var value = self
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }

    func roundedToCents() -> Decimal {
        rounded(scale: 2)
    }
}

// MARK: - FixedExpense

@Model
final class FixedExpense {
    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }
    var name: String
    var amount: Decimal
    var cadence: ExpenseCadence?
    var startsOn: Date? {
        didSet {
            let normalized = startsOn.map { Calendar.current.leftMonth(ofStored: $0) }
            if startsOn != normalized { startsOn = normalized }
        }
    }
    var endsAfter: Date? {
        didSet {
            let normalized = endsAfter.map { Calendar.current.leftMonth(ofStored: $0) }
            if endsAfter != normalized { endsAfter = normalized }
        }
    }
    var plan: MonthPlan?

    init(name: String,
         amount: Decimal,
         cadence: ExpenseCadence = .monthly,
         startsOn: Date? = nil,
         endsAfter: Date? = nil,
         id: UUID = UUID()) {
        self.stableID = id
        self.name = name
        self.amount = amount
        self.cadence = cadence
        self.startsOn = startsOn.map { Calendar.current.leftMonth(ofStored: $0) }
        self.endsAfter = endsAfter.map { Calendar.current.leftMonth(ofStored: $0) }
    }
}

protocol MonthWindowCovering {
    var startsOn: Date? { get set }
    var endsAfter: Date? { get set }
}

extension MonthWindowCovering {
    func covers(month: Date) -> Bool {
        let calendar = Calendar.current
        let month = calendar.leftMonthStart(for: month)
        return startsOn.map { calendar.leftMonth(ofStored: $0) <= month } ?? true
            && endsAfter.map { month <= calendar.leftMonth(ofStored: $0) } ?? true
    }
}

extension FixedExpense: MonthWindowCovering {}
extension IncomeSource: MonthWindowCovering {}

enum ExpenseCadence: String, Codable, CaseIterable, Identifiable {
    case monthly, quarterly, annually

    var id: String { rawValue }

    var label: String {
        switch self {
        case .monthly: "Monthly"
        case .quarterly: "Quarterly"
        case .annually: "Yearly"
        }
    }

    var divisorToMonthly: Decimal {
        switch self {
        case .monthly: 1
        case .quarterly: 3
        case .annually: 12
        }
    }
}

extension FixedExpense {
    var effectiveCadence: ExpenseCadence {
        cadence ?? .monthly
    }

    var monthlyAmount: Decimal {
        amount / effectiveCadence.divisorToMonthly
    }
}

// MARK: - Transaction

@Model
final class Transaction {
    var stableID: UUID?
    var id: UUID {
        if let stableID { return stableID }
        let generated = UUID()
        stableID = generated
        return generated
    }
    var amount: Decimal
    var date: Date
    var category: Category
    var note: String?
    var isCatchUp: Bool = false
    var catchUpStartDate: Date?
    var catchUpEndDate: Date?
    var plan: MonthPlan?

    init(amount: Decimal,
         date: Date = .now,
         category: Category = .other,
         note: String? = nil,
         isCatchUp: Bool = false,
         catchUpStartDate: Date? = nil,
         catchUpEndDate: Date? = nil,
         id: UUID = UUID()) {
        self.stableID = id
        self.amount = amount
        self.date = date
        self.category = category
        self.note = note
        self.isCatchUp = isCatchUp
        self.catchUpStartDate = catchUpStartDate
        self.catchUpEndDate = catchUpEndDate
    }
}

// Fixed set keeps the add-sheet to one row of chips. Codable enums
// store cleanly in SwiftData. `.other` is the uncategorized default, not a
// choice: spending logged without a chip saves as `.other`, so it is left out
// of `allCases`. `.fun` is a legacy case shown the same way.
enum Category: String, Codable, CaseIterable, Identifiable {
    case coffee, food, grocery, bar, transit, shopping, household, fun, other
    var id: String { rawValue }

    static var allCases: [Category] {
        [.grocery, .bar, .food, .transit, .coffee, .household, .shopping]
    }

    var label: String {
        switch self {
        case .coffee: "Coffee"
        case .food: "Food"
        case .grocery: "Grocery"
        case .bar: "Bar"
        case .transit: "Transit"
        case .shopping: "Shopping"
        case .household: "Household"
        case .fun: "Uncategorized"
        case .other: "Uncategorized"
        }
    }

    var symbol: String {
        switch self {
        case .coffee:    "cup.and.saucer.fill"
        case .food:      "fork.knife"
        case .grocery:   "basket.fill"
        case .bar:       "wineglass.fill"
        case .transit:   "tram.fill"
        case .shopping:  "bag.fill"
        case .household: "house.fill"
        case .fun:       "circle.dashed"
        case .other:     "circle.dashed"
        }
    }
}

// MARK: - Derived math
// Everything on screen is computed from the plan + transactions.
// No stored daily balances; cross-month carry is cached only so reconciliation
// has a migration-safe place to persist the latest derived boundary value.

extension MonthPlan {
    var activeIncomeSources: [IncomeSource] {
        incomeSources.filter { $0.covers(month: calendarMonth) }
    }

    var activeFixedExpenses: [FixedExpense] {
        fixedExpenses.filter { $0.covers(month: calendarMonth) }
    }

    // Existing stores remain readable before lazy migration materializes their
    // current month's legacy scalar as an IncomeSource.
    var incomeTotal: Decimal {
        guard !incomeSources.isEmpty else { return monthlyIncome }
        return activeIncomeSources.reduce(0) { $0 + $1.amount }
    }

    var fixedTotal: Decimal {
        activeFixedExpenses.reduce(0) { $0 + $1.monthlyAmount }
    }

    var carriedIn: Decimal {
        (carriedGross ?? 0) - carriedAllocated
    }

    // What's available for daily spending across the whole month.
    var monthlySpendable: Decimal {
        incomeTotal - fixedTotal - savingsAmount
    }

    // Spendable if an editor's draft replaced some of the plan's totals.
    // Savings follow the draft income, so percent goals scale with it.
    func projectedSpendable(income: Decimal? = nil, fixed: Decimal? = nil,
                            savings: Decimal? = nil) -> Decimal {
        let income = income ?? incomeTotal
        return income - (fixed ?? fixedTotal) - (savings ?? savingsAmount(for: income))
    }

    // Onboarding's rule, applied to every Plan editor: income is the point
    // of the plan, so no change may leave the month with nothing for daily
    // spending. A plan already at or below zero can still be edited upward.
    func leavesNoSpending(_ projected: Decimal) -> Bool {
        projected <= 0 && projected < monthlySpendable
    }

    var firstActiveDay: Int {
        let calendar = Calendar.current
        let days = daysInMonth(calendar: calendar)
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: calendarMonth)!

        if effectiveCreatedAt < calendarMonth { return 1 }
        if effectiveCreatedAt >= nextMonth { return days }
        return min(max(calendar.component(.day, from: effectiveCreatedAt), 1), days)
    }

    // The first day the plan earns an allowance. Days before it are not part
    // of the budget, so Today and Activity don't let anyone reach them.
    var firstActiveDate: Date {
        Calendar.current.date(byAdding: .day, value: firstActiveDay - 1, to: calendarMonth)!
    }

    func earnedDays(through date: Date, calendar: Calendar = .current) -> Int {
        let elapsed = calendar.component(.day, from: date) - firstActiveDay + 1
        return min(max(elapsed, 0), daysInMonth(calendar: calendar))
    }

    // A partial first month keeps the normal daily rate but grants it only for
    // days when the plan existed, instead of inflating it across fewer days.
    var plannedSpend: Decimal {
        guard !needsIncomeSetup else { return 0 }
        if firstActiveDay == 1 { return monthlySpendable }
        let calendar = Calendar.current
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: calendarMonth)!
        let monthEnd = nextMonth.addingTimeInterval(-1)
        return dailyRate * Decimal(earnedDays(through: monthEnd, calendar: calendar))
    }

    // An untouched cushion must survive another boundary, while every transaction
    // still gets the chance to contribute, including one late on the final day.
    func endingSurplus(calendar: Calendar = .current) -> Decimal {
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: calendarMonth)!
        let monthEnd = nextMonth.addingTimeInterval(-1)
        return plannedSpend
            - spent(asOf: monthEnd)
            - setAside(asOf: monthEnd)
            + carriedIn
    }

    // Spending draws the allowance and cushion down together; allowance earned
    // later in the month lets the cushion recover without any warning state.
    // A deficit stays in the hero, while this floor simply leaves nothing to move.
    func cushion(on date: Date = .now, calendar: Calendar = .current) -> Decimal {
        max(0, min(carriedIn, remainingToday(on: date, calendar: calendar)))
    }

    // The transfer sheet's safety cap intentionally has its own semantic entry
    // point so its contract cannot drift with how the cushion is presented.
    func allocatableSurplus(on date: Date = .now) -> Decimal {
        cushion(on: date)
    }

    func daysInMonth(calendar: Calendar = .current) -> Int {
        calendar.range(of: .day, in: .month, for: calendarMonth)?.count ?? 30
    }

    var dailyRate: Decimal {
        needsIncomeSetup ? 0 : monthlySpendable / Decimal(daysInMonth())
    }

    func spent(asOf date: Date = .now) -> Decimal {
        transactions
            .filter { $0.date <= date }
            .reduce(0) { $0 + $1.amount }
    }

    func spent(on date: Date, calendar: Calendar = .current) -> Decimal {
        transactions
            .filter { calendar.isDate($0.date, inSameDayAs: date) }
            .reduce(0) { $0 + $1.amount }
    }

    // Set-asides are kept apart from spending: they lower the balance but
    // never count toward what was spent.
    func setAside(asOf date: Date = .now) -> Decimal {
        savingsAllocations
            .filter { $0.date <= date }
            .reduce(0) { $0 + $1.amount }
    }

    // The most that can be set aside on `date`: what's left then, at the
    // same cent precision the balance is displayed with, so "Set aside all"
    // shows exactly $0.00 left and never an "over" state. Editing an existing
    // set-aside adds its own amount back first.
    func setAsideLimit(on date: Date = .now,
                       editing existing: SavingsAllocation? = nil,
                       calendar: Calendar = .current) -> Decimal {
        let remaining = remainingToday(on: date, calendar: calendar) + (existing?.amount ?? 0)
        return max(0, remaining.rounded(scale: 2, mode: .bankers))
    }

    // Carry raises the hero without changing the plan-supported rate. Allocating
    // a dollar therefore removes exactly a dollar here, with no retroactive rate
    // or calendar-tint changes.
    func remainingToday(on date: Date = .now, calendar: Calendar = .current) -> Decimal {
        remainingToday(on: date, spentAsOf: spent(asOf: date), calendar: calendar)
    }

    func remainingToday(on date: Date,
                        spentAsOf: Decimal,
                        calendar: Calendar = .current) -> Decimal {
        let earned = dailyRate * Decimal(earnedDays(through: date, calendar: calendar))
        return earned - spentAsOf - setAside(asOf: date) + carriedIn
    }

    /// Resolve the displayed day once, including its explanation and list order.
    func balanceDay(on date: Date, calendar: Calendar = .current) -> BalanceDay {
        let start = calendar.startOfDay(for: date)
        let entries = transactions.filter {
            $0.date >= start && $0.date <= date
        }.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
        let spent = entries.reduce(Decimal.zero) { $0 + $1.amount }
        let setAsideThatDay = savingsAllocations
            .filter { $0.date >= start && $0.date <= date }
            .reduce(Decimal.zero) { $0 + $1.amount }
        let remaining = remainingToday(on: date, calendar: calendar)
        let allowance = earnedDays(through: date, calendar: calendar) > 0 ? dailyRate : 0
        let opening = remaining + spent
        var crossing: Transaction?
        var beforeCrossing: Decimal = 0
        var running = opening
        if opening.rounded(scale: 2, mode: .bankers) >= 0 {
            for entry in entries {
                let before = running
                running -= entry.amount
                if running.rounded(scale: 2, mode: .bankers) < 0 {
                    crossing = entry
                    beforeCrossing = before.rounded(scale: 2, mode: .bankers)
                    break
                }
            }
        }
        return BalanceDay(date: date, allowance: allowance, spent: spent,
                          setAside: setAsideThatDay, remaining: remaining, transactions: entries,
                          crossingEntry: crossing, beforeCrossing: beforeCrossing)
    }

    // Only today, and only when tomorrow is in this month: the one calm fact
    // that going over is recoverable. A past day or a month's last day gets
    // no caption (DECISIONS 047).
    func deficitCaption(for day: BalanceDay, calendar: Calendar = .current,
                        today: Date = .now) -> String? {
        guard calendar.isDate(day.date, inSameDayAs: today),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: day.date),
              calendar.isDate(tomorrow, equalTo: calendarMonth, toGranularity: .month) else {
            return nil
        }
        let balance = (day.remaining + dailyRate).rounded(scale: 2, mode: .bankers)
        let amount = abs(balance).formatted(.currency(code: "USD"))
        return "Tomorrow starts at \(amount)\(balance < 0 ? " over" : "")."
    }

    // Shown as the "+$27 rolled over" chip: how far ahead (or behind)
    // you were entering today.
    func carryover(into date: Date = .now, calendar: Calendar = .current) -> Decimal {
        let earnedDays = earnedDays(through: date, calendar: calendar)
        guard earnedDays > 1 else { return 0 }
        let startOfToday = calendar.startOfDay(for: date)
        let earnedThroughYesterday = dailyRate * Decimal(earnedDays - 1)
        let spentThroughYesterday = transactions
            .filter { $0.date < startOfToday }
            .reduce(0) { $0 + $1.amount }
        return earnedThroughYesterday - spentThroughYesterday
    }

    // Shown as the "+$12 saved yesterday" chip: yesterday's daily budget
    // minus what yesterday actually cost. A new plan has no prior budgeting
    // day to report even when the calendar is already part-way through a month.
    func yesterdayDelta(for date: Date = .now, calendar: Calendar = .current) -> Decimal? {
        let startOfToday = calendar.startOfDay(for: date)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)!
        let spentYesterday = transactions
            .filter { $0.date >= startOfYesterday && $0.date < startOfToday }
            .reduce(0) { $0 + $1.amount }
        return yesterdayDelta(for: date, spentOnPreviousDay: spentYesterday, calendar: calendar)
    }

    func yesterdayDelta(for date: Date,
                        spentOnPreviousDay: Decimal,
                        calendar: Calendar = .current) -> Decimal? {
        let day = calendar.component(.day, from: date)
        guard day > firstActiveDay else { return nil }
        return dailyRate - spentOnPreviousDay
    }

    // Month screen: net position for the "you're $41 ahead" line.
    func netPosition(on date: Date = .now) -> Decimal {
        remainingToday(on: date) - dailyRate
    }

    // Projected savings if current pace holds: goal + whatever surplus
    // exists at month end. Powers the end-of-month summary.
    func projectedSavings(on date: Date = .now, calendar: Calendar = .current) -> Decimal {
        let elapsed = earnedDays(through: date, calendar: calendar)
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: calendarMonth)!
        let monthEnd = nextMonth.addingTimeInterval(-1)
        let totalEarned = earnedDays(through: monthEnd,
                                    calendar: calendar)
        let spentToDate = spent(asOf: date)
        let pace = elapsed > 0 ? spentToDate / Decimal(elapsed) : 0
        let projectedSpend = spentToDate + pace * Decimal(max(0, totalEarned - elapsed))
        return savingsAmount + (plannedSpend - projectedSpend)
    }
}

extension Calendar {
    func leftMonthStart(for date: Date) -> Date {
        let components = dateComponents([.year, .month], from: date)
        return startOfDay(for: self.date(from: components)!)
    }

    // A stored month boundary (a plan's monthStart, a window's startsOn or
    // endsAfter) is midnight on the 1st in whatever time zone it was saved in.
    // Read in a zone further west, that moment falls on the last day of the
    // previous month. Two weeks in is the same month in every time zone, so
    // this names the month that was meant, at midnight here.
    func leftMonth(ofStored boundary: Date) -> Date {
        leftMonthStart(for: boundary.addingTimeInterval(14 * 86_400))
    }
}

/// Currency-precision presentation values; no additional persisted balance.
struct BalanceDay {
    let date: Date
    let allowance: Decimal
    let spent: Decimal
    // Set aside on this day; shown in the explanation, never as spending.
    var setAside: Decimal = 0
    let remaining: Decimal
    let transactions: [Transaction]
    let crossingEntry: Transaction?
    let beforeCrossing: Decimal

    var displayedAllowance: Decimal { allowance.rounded(scale: 2, mode: .bankers) }
    var displayedSpent: Decimal { spent.rounded(scale: 2, mode: .bankers) }
    var displayedSetAside: Decimal { setAside.rounded(scale: 2, mode: .bankers) }
    var displayedRemaining: Decimal { remaining.rounded(scale: 2, mode: .bankers) }
    var isOver: Bool { displayedRemaining < 0 }
    var headlineAmount: Decimal { abs(displayedRemaining) }
    /// The day's allowance minus the day's spending: what this day adds to
    /// (or takes from) the balance that carries forward.
    var allowanceLeft: Decimal { displayedAllowance - displayedSpent }
    var carriedForward: Decimal {
        displayedRemaining - displayedAllowance + displayedSpent + displayedSetAside
    }
    var explanation: String {
        guard isOver else { return "From your plan and what you’ve logged." }
        guard let crossingEntry else { return "Earlier days carried this balance past zero." }
        return "\(crossingEntry.displayTitle) took you past zero. You had \(beforeCrossing.formatted(.currency(code: "USD"))) left before it."
    }
}
