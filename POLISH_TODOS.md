# Left — polish todos

Places that feel thin or unfinished, with the problem and a proposed solution
for each. These are proposals, not committed features. Record an agreed
direction in [DECISIONS.md](DECISIONS.md) before treating any of them as a
standing product rule. Related open questions live in
[PRODUCT.md](PRODUCT.md).

Ordered roughly by priority.

## 1. Activity empty and no-plan states

**Problem.** `ActivityView.swift` shows a single grey line, "No spending this
month", when there are no entries, and a bare "No plan yet" with no plan. Today
has an illustrated empty state, so the middle tab looks unfinished beside it.
New users land here right after onboarding.

**Solution.** Give Activity an empty state in the same voice and visual language
as Today's: a small illustration, one sentence on what will appear here, and a
pointer back to Today's + button. Treat "No plan yet" the same way, with a route
into setup.

## 2. Undo for deleted entries

**Problem.** Deleting a spending entry has no Undo or confirmation. An
accidental swipe silently changes the balance the app is built around.
PRODUCT.md lists correction safety as undecided.

**Solution.** Prefer a brief "Entry deleted · Undo" over a confirmation dialog,
which suits the app's forgiving tone and keeps deletion fast. Decide separately
whether closing a catch-up should differ from acknowledging no spending.

## 3. Moving surplus to savings

**Problem.** Carry and allocation fields exist in the model, but there is no
user-facing way to move accumulated spending money out of availability. Surplus
piles up in the balance with nowhere to go. This is the largest functional gap.

**Solution.** Decide the model first: allocate from carry into a savings goal,
a separate purchase fund, or something else. This overlaps with the "large
purchases" open question. Preserve existing `carriedGross` and allocation state,
and do not describe it as shipped until a flow exists.

## 4. Activity as feedback, not just a ledger

**Problem.** Activity is a month total plus a list. There is nothing that helps
someone notice a pattern, and no search or filter.

**Solution.** Keep it restrained: one or two derived lines such as busiest day or
average per day against the daily rate, computed from the model rather than a
parallel formula in the view. Search and filter can come later if the list grows
unwieldy.

## 5. First day after onboarding

**Problem.** Onboarding explains the promise, then setup, and the first Today
screen has to teach that the balance is based on the plan and logged spending,
not a bank balance. That relies on someone tapping the balance to find the
explanation. PRODUCT.md lists contextual explainers and exploring before setup
as opportunities.

**Solution.** Add a light, dismissible first-run hint on Today pointing at the
balance and the + button. Optionally let people look around before finishing
setup.

## 6. Settings

**Problem.** Settings is two links, a data note, and a version number. That is
intentional, but it feels sparse.

**Solution.** Keep it from becoming a preferences panel. If anything is added,
limit it to things that earn their place, such as a daily reminder time or a
short "how the daily number works" explainer.

## 7. Onboarding setup steps (after 1.0)

**Problem.** The introduction now matches the Paper design, but the three setup
steps that follow (income, recurring expenses, savings) still use the app's own
keypad, a large allocation bar, and a boxed amount field. The Paper frames under
"Onboarding setup · v1 system keyboard" rebuild them on the Plan sheet pattern.

**Solution.** Deferred to after 1.0 by choice, so the first release ships with
the current steps. Then rebuild them as designed: a big amount with a caret on
the system decimal pad through `MoneyField`, a three-part progress bar at the
top, a thin plan bar that fills in plan colors, and a live caption such as
"$1,840 of $4,500 is already spoken for". Keep onboarding's gating and saving
behavior unchanged.
