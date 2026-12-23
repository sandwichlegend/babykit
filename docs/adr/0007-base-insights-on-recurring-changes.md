---
status: accepted
---

# Base Insights on recurring changes in a Baby's routine

BabyLog uses fixed rules to find, combine, rank, and write Highlights. Apple Intelligence powers Ask only. This replaces the note analysis and summary generation in [ADR-0005](0005-apple-intelligence-hybrid-insights.md) and keeps its privacy boundaries and read-only Ask sessions.

## Why

A note on a Measurement can say where a weigh-in happened without saying anything about feeding. Looking for the largest change around that date gives a coincidence undue weight.

Letting a model propose comparisons could uncover patterns outside a fixed set of rules. We chose a smaller set so Members can trace each Highlight to its chart and get the same explanation with Apple Intelligence turned off.

## What qualifies

Insights compare structured details of Entries and exclude both standalone Notes and notes attached to Entries.

Before ranking changes, BabyLog checks each routine separately.

1. Check that both periods have enough logging for the measure. Regular feeding logs cannot fill gaps in diaper logging. Skip the affected comparison and keep evaluating other routines.
2. Compare the last four days or nights with the preceding week. A change must stand out from this Baby's usual range on at least three of the four. If six to eight wet diapers a day is typical, a drop from seven to six does not qualify.

The implementation will set the thresholds for sufficient logging and each measure's usual range.

A shift in timing can qualify even when the daily total stays the same. For example, Breastfeeds can shift from Overnight to Daytime without changing the number per day.

| Routine | Changes to look for |
| --- | --- |
| Diaper changes | Daily wet, dirty, and total counts. A mixed diaper counts toward both wet and dirty, and once toward the total. |
| Feeding | Daily counts and start-to-start intervals for Breastfeeds and Bottle feeds separately, bottle amounts, and how Feeds split between Daytime and the Family's Overnight |
| Pumping | Volume pumped per day |
| Sleep | Length of the first Sleep that starts Overnight and total sleep per day |

For a routine that happens once a day, compare frequency or time of day. A single bedtime bottle each day can reveal a shift in bedtime bottle timing without generating a 24-hour interval Highlight.

## Choosing the Highlight

Data shows at most one Highlight at the top. Among qualifying changes, Diaper changes come first, followed by feeding, pumping, then Sleep. Each chart shows the evidence for its change.

Combine related changes only when each qualifies on its own and they occur on the same days or nights. Describe what changed without suggesting that one change caused the other.

### When to mention feeding alongside diapers

Add feeding to a diaper Highlight only if the combined daily count of Breastfeeds and Bottle feeds also qualifies as a change. Describe the changes in Breastfeeds and Bottle feeds separately. Omit any kind that stayed steady.

- If wet diapers fall from seven to five, Breastfeeds fall from six to four, and Bottle feeds rise from two to four, show only the diaper change. The total stays at eight Feeds.
- If Breastfeeds fall from six to four and Bottle feeds stay at two, the total falls from eight to six. If that drop qualifies on the same days, mention fewer Breastfeeds alongside fewer wet diapers.

## Consequences

- The app stops extracting events and targets from written notes for Insights. This retires both **After a Note** and **Note check**.
- Insights measure Feed intervals separately for Breastfeeds and Bottle feeds. Members can still request a combined interval in Ask.
- Opening a Highlight leaves it visible. A stronger new change can replace it.
- Dismissing a Highlight hides that particular shift. A further substantial shift in either direction can qualify under the same three-of-four rule.
