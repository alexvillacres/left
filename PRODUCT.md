# Left — product

Reviewed against the repository on 2026-09-19. This describes the current app;
open questions below are not committed features or launch requirements.

## Purpose

Left answers how much you can spend today from a monthly plan and the spending
you log. It is a manual budgeting tool with no accounts, bank connection,
backend, or analytics. It does not know your bank balance or whether expected
income actually arrived.

The experience is organized around three questions:

| User question | Place | Current behavior |
|---|---|---|
| What can I spend today? | Today | A prominent available balance, day navigation, that day's spending, and a balance explanation on tap |
| What happened? | Activity | Spending grouped by day within a browsable month, monthly total, and editable/deletable entries |
| What is my allowance based on? | Plan | This month's income, recurring expenses, savings goals, and an interactive daily-allowance derivation |

Settings, reached from Plan, carries privacy/support links and export: a spending CSV and a full
JSON backup, shared through the system share sheet. JSON import is a development utility exposed
only in Debug builds.

## Current behavior

### Today and the balance

The daily allowance is monthly income minus recurring expenses and savings,
divided by the number of days in the month. Unspent allowance accumulates;
spending beyond the available balance uses future allowances. A first plan
created mid-month accrues only from its first active day. Existing cross-month
carry is included in the balance.

Tapping the amount explains the day's allowance, carried-forward money, logged
spending, anything set aside, and remaining balance. Plan bills and savings are already deducted:
logging them again as daily spending would count them twice. The calendar and
spending meter have been removed.

### Setting money aside

On today, the balance explanation offers Set aside. It takes part or all of
what's left out of the balance, for savings or a larger purchase, with the same
cents-first keypad as spending, an optional name, and a Set aside all shortcut.
The amount cannot exceed what's left. A set-aside lowers the balance from the
moment it is made and next month's carry, but it is not spending: it is left
out of logged and monthly spending totals. Activity lists set-asides as their
own rows, where they can be edited or deleted with Undo. Left records the
decision; it does not move or confirm money at a bank.

### Recording spending

Normal spending entry is full-screen and cents-first, with an optional note and
an optional category. No category chip starts selected; spending logged without
one is uncategorized and shows a dashed icon. Tapping a selected chip clears it.
The primary flow stays open → type amount → log.

Catch-up is suspended. Today has no catch-up prompt or entry flow. Existing
catch-up totals remain counted once on their recorded date, retain their range
labels, and can be edited through the normal spending editor. Persisted fields
and JSON backup support remain for compatibility.

### Monthly planning and income

Income sources ask whether the amount repeats next month or needs a new amount
each month. This is a planning preference per source, not a salaried/freelancer
account type or a confirmation that payment arrived. Both kinds can coexist.

Repeating amounts carry into the next monthly snapshot. A source needing a new
amount is carried as an unfilled placeholder, and the allowance waits for income
setup. Users update the current month's amounts and can review earlier monthly
plans read-only. This preserves month-to-month history; it is not a revision log
of every edit within one month.

Recurring expenses support cadences and month-based start/end dates. Savings
can have multiple named goals, each a flat amount or percentage of income.
These are amounts protected by the plan, not confirmed bank transfers.

Onboarding introduces the daily number, then guides income, recurring expenses,
and savings. It requires positive income and positive monthly spendable money;
savings may be zero. The recurring step lists common bills (Rent, Utilities,
WiFi); each one with an amount becomes a monthly recurring expense. A single
total can be entered instead, and other bills are added later in Plan. There is
currently no skip-setup or demo mode.

## Vocabulary

| Term | Meaning |
|---|---|
| Daily allowance | The amount made available per active day by the monthly plan |
| Spending balance / left today | Accrued allowance plus carry, minus logged spending |
| Spending / entry | A logged purchase; stored as `Transaction` |
| Catch-up total | One spending entry covering a period; included in ordinary spending totals |
| Recurring expense | A planned repeating cost; stored as `FixedExpense`. “Bills” is also used in explanatory copy |
| Income source | A named amount used to budget for this month, not a receipt ledger |
| Amount repeats / new amount each month | Whether a source's amount is copied into the next plan |
| Savings goal | A planned amount or share of income reserved from daily spending |
| Set-aside | Money taken out of what's left on a day, for savings or a purchase; stored as `SavingsAllocation`, not spending |
| Carried forward | Earlier available money or a deficit included in today's balance |

Use “entry” when a singular noun is needed for spending; never “a spending.”
Avoid calling daily entries “expenses” where it would confuse them with planned
recurring costs. Keep the existing SwiftData model names for compatibility.

## Scope and open questions

The core remains a trustworthy daily number, fast manual entry, understandable
monthly planning, and easy manual spending entry. No bank connection is planned.
A widget is intended after v1 and is not required for launch.

These questions still need product decisions:

- **Large purchases:** should a dresser use accumulated spending money, a
  separate purchase fund, or another treatment? There is no separate splurge
  transaction type today; a large purchase affects the normal balance. Set
  aside (below) can hold money for one ahead of time.
- **Moving money to savings:** answered by Set aside (DECISIONS 041): users
  take money out of what's left without logging it as spending. Still open:
  whether an "Aside" spending category should replace it, whether set-asides
  should name a savings goal, and whether to ask the user to confirm the bank
  transfer.
- **Deeper variable-income support:** monthly amounts are supported; payment
  timing, expected versus received money, and income receipt history are not.
- **Import:** natural-language entry, pasted LLM output, and bank CSV import are
  ideas. Debug JSON restore is not a transaction-import feature for users.
- **Custom dialogs:** revisit branded confirmation dialogs with DM Sans and
  shared spacing. For now, income removal uses a native centered alert with
  explicit Cancel and Remove actions. Any custom replacement needs accessible
  focus, Dynamic Type, dismissal, and Reduce Motion behavior.
- **Guidance and onboarding:** contextual explainers and exploring before setup
  remain opportunities, not approved launch blockers.

Record an agreed direction in DECISIONS.md before treating any of these as a
standing product rule. Release verification belongs in APP_STORE_CHECKLIST.md.
