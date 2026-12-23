# Family data lives only in Members' iCloud; babylog runs no server

A Family's data is stored on Members' devices and in their own iCloud: the Family owner's private database, shared with the other Members through iCloud sharing. babylog runs no backend. That makes "private by default" something the architecture guarantees, not just a policy. It also keeps the app free to run, because there is no server to pay for.

## Consequences

- **Apple only.** Every Member needs an Apple device and an iCloud account.
- **No Live Activities across phones.** A Live Activity can't appear on another Member's phone, because that needs a server to send a push notification. Other Members see a running timer once their app syncs.
- **The Family owner holds the data.** If they delete or leave the Family, it is gone for everyone. The app warns them first and prompts an export. A later version will let them hand ownership to another Member first.
- **Export is how parents leave.** Parents leave with their data through export, so export is a first-class feature and not an afterthought.
- **Adding a server needs a new ADR.** Proposing a server for any feature that holds Family data, such as cross-device Live Activities, means superseding this ADR.
- **Crash reports come only from Apple.** We use Apple's built-in crash reports and App Store analytics. Opt-in product analytics (for example PostHog), with informed consent and no Family data, may come later. That gets its own ADR.
