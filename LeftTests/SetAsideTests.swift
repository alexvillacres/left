import XCTest
import SwiftData
@testable import Left

/// Set-asides lower what's left without counting as spending.
@MainActor
final class SetAsideTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        let configuration = ModelConfiguration(schema: PersistentStore.schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: PersistentStore.schema, configurations: [configuration])
    }

    override func tearDown() {
        container = nil
    }

    // January has 31 days, so $3,100 of spendable income is $100 a day.
    private func day(_ day: Int, hour: Int = 12, month: Int = 1) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }

    private func makePlan(income: Decimal = 3100) -> MonthPlan {
        let monthStart = day(1, hour: 0)
        let plan = MonthPlan(monthStart: monthStart, monthlyIncome: 0, savingsGoal: 0,
                             createdAt: monthStart.addingTimeInterval(-86_400))
        context.insert(plan)
        plan.incomeSources.append(IncomeSource(name: "Salary", amount: income))
        return plan
    }

    @discardableResult
    private func addSetAside(_ amount: Decimal, on date: Date, to plan: MonthPlan) -> SavingsAllocation {
        let entry = SavingsAllocation(name: "Savings", amount: amount, date: date)
        context.insert(entry)
        entry.plan = plan
        return entry
    }

    private func addSpending(_ amount: Decimal, on date: Date, to plan: MonthPlan) {
        let entry = Transaction(amount: amount, date: date)
        context.insert(entry)
        entry.plan = plan
    }

    func testBalanceDropsBySetAsideAmount() {
        let plan = makePlan()
        addSpending(50, on: day(3), to: plan)
        XCTAssertEqual(plan.remainingToday(on: day(10)), 950)

        addSetAside(200, on: day(5), to: plan)

        XCTAssertEqual(plan.remainingToday(on: day(10)), 750)
        // Days before the set-aside keep their balance.
        XCTAssertEqual(plan.remainingToday(on: day(4)), 350)
        XCTAssertEqual(plan.remainingToday(on: day(5)), 250)
    }

    func testSpendingTotalsIgnoreSetAsides() {
        let plan = makePlan()
        addSpending(50, on: day(5, hour: 9), to: plan)
        addSetAside(200, on: day(5, hour: 10), to: plan)

        XCTAssertEqual(plan.spent(asOf: day(10)), 50)
        XCTAssertEqual(plan.spent(on: day(5)), 50)
        XCTAssertEqual(plan.setAside(asOf: day(10)), 200)

        let balanceDay = plan.balanceDay(on: day(5, hour: 23))
        XCTAssertEqual(balanceDay.spent, 50)
        XCTAssertEqual(balanceDay.setAside, 200)
        XCTAssertEqual(balanceDay.transactions.count, 1)
        XCTAssertEqual(balanceDay.displayedRemaining, 250)
        // The explanation still adds up: carried + allowance − spent − set aside.
        XCTAssertEqual(balanceDay.carriedForward, 400)
    }

    func testLimitIsCappedAtRemaining() {
        let plan = makePlan()
        addSpending(50, on: day(3), to: plan)
        XCTAssertEqual(plan.setAsideLimit(on: day(10)), 950)

        let entry = addSetAside(950, on: day(10), to: plan)
        XCTAssertEqual(plan.setAsideLimit(on: day(10)), 0)
        XCTAssertEqual(plan.remainingToday(on: day(10)), 0)
        // Editing the existing set-aside can use its own amount again.
        XCTAssertEqual(plan.setAsideLimit(on: day(10), editing: entry), 950)

        // Overspending leaves nothing to set aside, never a negative cap.
        addSpending(500, on: day(10), to: plan)
        XCTAssertEqual(plan.setAsideLimit(on: day(10)), 0)
    }

    func testSetAsideAllLeavesExactlyZeroForFractionalRates() {
        // $1,000 over 31 days is $32.258… a day.
        let plan = makePlan(income: 1000)
        let limit = plan.setAsideLimit(on: day(1))
        XCTAssertEqual(limit, Decimal(string: "32.26")!)

        addSetAside(limit, on: day(1), to: plan)
        let balanceDay = plan.balanceDay(on: day(1))
        XCTAssertEqual(balanceDay.displayedRemaining, 0)
        XCTAssertFalse(balanceDay.isOver)
        XCTAssertEqual(plan.setAsideLimit(on: day(1)), 0)
    }

    func testMonthBoundaryCarryAccountsForSetAsides() {
        let plan = makePlan()
        addSpending(100, on: day(15), to: plan)
        XCTAssertEqual(plan.endingSurplus(), 3000)

        addSetAside(400, on: day(20), to: plan)
        // Set aside in the final second of the month still leaves with it.
        let lastSecond = day(1, hour: 0, month: 2).addingTimeInterval(-1)
        addSetAside(100, on: lastSecond, to: plan)

        XCTAssertEqual(plan.endingSurplus(), 2500)
        XCTAssertEqual(plan.spent(asOf: lastSecond), 100)

        // The next month starts from what was actually left.
        let next = plan.nextMonth()
        context.insert(next)
        next.carriedGross = plan.endingSurplus()
        XCTAssertEqual(next.carriedIn, 2500)
        XCTAssertTrue(next.savingsAllocations.isEmpty)
    }

    func testDeleteRestoresBalanceAndUndoReappliesIt() throws {
        let plan = makePlan()
        let entry = addSetAside(300, on: day(5), to: plan)
        try context.save()
        XCTAssertEqual(plan.remainingToday(on: day(10)), 700)

        let deleted = DeletedSpending(entry)
        context.delete(entry)
        try context.save()
        XCTAssertEqual(plan.remainingToday(on: day(10)), 1000)
        XCTAssertEqual(deleted.title, "Savings")
        XCTAssertEqual(deleted.amount, 300)

        deleted.restore()
        XCTAssertEqual(plan.remainingToday(on: day(10)), 700)
        XCTAssertEqual(plan.spent(asOf: day(10)), 0)
    }
}
