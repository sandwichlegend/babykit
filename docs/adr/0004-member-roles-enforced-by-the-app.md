# Member roles are enforced by the app, not by iCloud

A Family has two roles, Parent and Caregiver. Caregivers can't change the Family's Babies, settings, or Members, and can delete only the Entries they logged. iCloud can't enforce those limits. In a shared Family, every read-write participant can write every record in the zone. The only things iCloud enforces are read-only versus read-write, and who can manage the share. So babylog checks each Member's role before it lets them make a change, and leans on Edit history to recover from mistakes rather than on iCloud to block them. The real risk is a well-meaning grandparent tapping the wrong thing, not an attacker, and everyone runs our app.

## Considered options

- **A server that checks every write.** It would really enforce roles, but it breaks ADR 0001 (no server).
- **Read-only Caregivers.** iCloud would enforce it, but Caregivers couldn't log anything, which is the whole point of inviting them.
- **Separate shares for Parent-only data.** For example, the Family's settings and Babies in one zone shared read-only with Caregivers, and Entries in another zone shared read-write. iCloud would enforce some of the limits, but it splits one Family across zones and their sync, and it still can't stop a Caregiver from deleting someone else's Entry.

## Consequences

- **A modified client could ignore roles.** We accept this.
- **Changes from out-of-date phones are accepted.** If a Member who was just demoted changes something Parent-only before their phone hears about it, other phones keep the change. Rejecting it on arrival would leave phones disagreeing with iCloud, and without Edit history for Babies and settings there's no earlier value to put back. A Parent fixes it by hand.
- **Inviting is the one limit iCloud enforces.** Parents get iCloud's administrator role on the share so they can add and remove participants, and Caregivers don't. The Family owner can't be removed or demoted.
