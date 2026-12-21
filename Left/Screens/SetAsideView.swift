import SwiftUI
import SwiftData

/// Takes part or all of what's left out of the balance, for savings or a
/// larger purchase, without logging it as spending. Shares spending entry's
/// dark, cents-first canvas so amounts are typed the same way everywhere.
struct SetAsideView: View {
    let plan: MonthPlan
    private let setAside: SavingsAllocation?
    private let date: Date

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.deleteSpending) private var deleteSpending
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Cents-first entry: raw digit string, so typing 6 5 0 → $6.50.
    @State private var digits = ""
    @State private var name = ""
    @FocusState private var isNameFocused: Bool
    private static let amountSize: CGFloat = 64
    private static let topBarHeight: CGFloat = 52

    init(plan: MonthPlan, setAside: SavingsAllocation? = nil, date: Date = .now) {
        self.plan = plan
        self.setAside = setAside
        self.date = setAside?.date ?? date
        if let setAside {
            _digits = State(initialValue: Self.digits(for: setAside.amount))
            _name = State(initialValue: setAside.name)
        }
    }

    private var amount: Decimal {
        Decimal(UInt64(digits) ?? 0) / 100
    }

    private var isEditing: Bool { setAside != nil }

    // Measured against the balance now, or at the end of a past month, so an
    // edit can never take a later day below zero.
    private var limit: Decimal {
        let nextMonth = Calendar.current.date(byAdding: .month, value: 1, to: plan.calendarMonth)!
        let checkpoint = min(Date.now, nextMonth.addingTimeInterval(-1))
        return plan.setAsideLimit(on: max(checkpoint, date), editing: setAside)
    }

    private var isOverLimit: Bool { amount > limit }
    private var canSave: Bool { amount > 0 && !isOverLimit }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            // At large text sizes the content scrolls instead of running
            // past the bottom edge; when it fits it sits at the bottom.
            GeometryReader { geometry in
                ScrollView {
                    entryContent
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: geometry.size.height, alignment: .bottom)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Color.leftEntryBackground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .onAppear { HapticFeedback.prepareLight() }
    }

    private var topBar: some View {
        HStack {
            FlatBackButton(accessibilityLabel: "Cancel")
            Spacer()
            Text(isEditing ? "Edit set-aside" : "Set aside")
                .font(.dmSansSupporting(weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, AppSpacing.xl)
        .frame(height: Self.topBarHeight)
    }

    private var entryContent: some View {
        VStack(spacing: 0) {
            Spacer(minLength: AppSpacing.lg)

            VStack(spacing: AppSpacing.md) {
                HeroMoneyText(amount: amount, size: Self.amountSize)
                    .foregroundStyle(digits.isEmpty ? Color.secondary : Color.primary)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .spring(duration: 0.2), value: amount)
                    .padding(.horizontal, AppSpacing.xl)

                limitCaption
                    .padding(.horizontal, AppSpacing.xl)

                nameRow
                    .padding(.horizontal, AppSpacing.xl)

                setAsideAllButton
            }
            .padding(.bottom, AppSpacing.lg)

            VStack(spacing: AppSpacing.md) {
                NumpadView(onDigit: appendDigit, onBackspace: backspace)
                primaryButton
                if isEditing {
                    deleteButton
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.bottom, AppSpacing.sm)
            .allowsHitTesting(!isNameFocused)
            .accessibilityHidden(isNameFocused)
        }
    }

    // Says what can move and that it is not spending; turns to the negative
    // color only when the typed amount is more than is left.
    private var limitCaption: some View {
        let limitText = limit.formatted(.currency(code: "USD"))
        return Text(isOverLimit ? "Only \(limitText) is left to set aside" : "Up to \(limitText). Not counted as spending.")
            .font(.dmSansSupporting())
            .foregroundStyle(isOverLimit ? Color.leftFeedbackNegative : Color.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .monospacedDigit()
    }

    private var nameRow: some View {
        TextField("Add name, like Savings or New desk", text: $name)
            .font(.dmSans(.body))
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.sentences)
            .submitLabel(.done)
            .focused($isNameFocused)
            .onSubmit { isNameFocused = false }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
    }

    private var setAsideAllButton: some View {
        Button {
            digits = Self.digits(for: limit)
            HapticFeedback.lightImpact()
        } label: {
            Text("Set aside all")
                .font(.dmSans(.subheadline, weight: .medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .frame(minHeight: 44)
                .background(Color(uiColor: .secondarySystemFill), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(limit <= 0)
        .opacity(limit <= 0 ? 0.5 : 1)
        .accessibilityHint("Fills in \(limit.formatted(.currency(code: "USD"))), everything left")
    }

    private var primaryButton: some View {
        Button(action: save) {
            Text(isEditing ? "Save" : "Set aside")
                .font(.dmSans(.headline, weight: .medium))
                .foregroundStyle(canSave ? Color.leftBackground : Color.leftDisabledForeground)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(canSave ? Color.primary : Color.leftDisabledFill)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(OpaqueButtonStyle())
        .disabled(!canSave)
        .animation(.easeInOut(duration: 0.15), value: canSave)
        .accessibilityHint(canSave ? "" : (isOverLimit ? "Amount is more than is left" : "Enter an amount first"))
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            guard let setAside else { return }
            deleteSpending(setAside)
            dismiss()
        } label: {
            Text("Delete")
                .font(.dmSans(.subheadline, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                // A plain button only hit-tests its drawn glyphs; the whole
                // row must respond, or taps beside the word do nothing.
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.leftFeedbackNegative)
    }

    // MARK: - Entry

    private func appendDigit(_ n: Int) {
        guard !(digits.isEmpty && n == 0) else { return } // no leading zeros
        guard digits.count < 7 else { return }            // cap at $99,999.99
        digits.append(String(n))
    }

    private func backspace() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
    }

    private func save() {
        guard canSave else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let setAside {
            setAside.amount = amount
            setAside.name = trimmed
        } else {
            let entry = SavingsAllocation(name: trimmed, amount: amount, date: date)
            modelContext.insert(entry)
            entry.plan = plan
        }
        HapticFeedback.lightImpact()
        dismiss()
    }

    private static func digits(for amount: Decimal) -> String {
        let cents = NSDecimalNumber(decimal: (amount * 100).rounded(scale: 0, mode: .down)).uint64Value
        return cents == 0 ? "" : String(min(cents, 9_999_999))
    }
}

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(
        for: MonthPlan.self, IncomeSource.self, SavingsGoal.self, SavingsAllocation.self,
        FixedExpense.self, Transaction.self,
        configurations: config
    )
    let plan = MonthPlan(monthStart: .now, monthlyIncome: 6200, savingsGoal: 1000)
    container.mainContext.insert(plan)
    plan.incomeSources.append(IncomeSource(name: "Salary", amount: 6200, cadence: .fixed, affirmedAt: .now))
    return Color.clear
        .fullScreenCover(isPresented: .constant(true)) {
            SetAsideView(plan: plan)
        }
        .modelContainer(container)
}
