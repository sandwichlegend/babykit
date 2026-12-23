# Store a Goal's schedule inline, and Birth time and Overnight as their own fields

A Goal's schedule, with every target revision or age step, is one JSON `BYTES` field (`schedule`) on the `Goal` CloudKit record, not a child record per revision. A Baby's Birth time is its own optional `encryptedBirthTime` field holding minutes from midnight, not the time part of `birthDate`. The Family's Overnight is two plain `INT64` fields on `Family`, `overnightStart` and `overnightEnd`, also in minutes from midnight. All three are additive, so they need no SwiftData migration: every record already lives in a `RecordRow` as a field map, and records written before them decode with the defaults.

## Considered options

- **A `GoalRevision` record per target change.** Revisions could merge one by one, but a schedule is only right as a whole. Two phones editing offline could leave two revisions for the same day, or an age-stepped Goal with half its steps from each phone. Merge is last-write-wins per field, so one field makes a schedule edit atomic, as `encryptedAvatar` does for avatars (ADR 0003). It also keeps a Goal to one record, so it syncs and deletes in one round-trip.
- **Birth time in `birthDate`'s time.** Every Baby already has a time in `birthDate`, usually midnight or whenever the Member saved. Nothing says whether a Member meant it, so reading it as a Birth time would invent one for every older Baby. A separate field leaves older Babies with none, so their days of life stay whole calendar days. It is encrypted, like `birthDate`, and its `encrypted` prefix keeps it encrypted on older builds.
- **Overnight as dates or one encoded field.** A date carries a day and a time zone that a clock window doesn't have. Two plain ints read clearly in CloudKit Console, and a Family missing either falls back to 7:00 PM to 7:00 AM.

## Consequences

- **A schedule edit replaces the whole schedule.** If two Members change one Goal's target at once, the later edit wins and the other is lost. This is rare and the loser can see it and redo it.
- **Keep old schedules readable.** Steady and Age-stepped keep their original Swift JSON encoding. Older apps decode the whole Goals list at once, so a new case on its own would hide every Goal. For Custom, the stored field holds the new schedule under `schedule` alongside an empty `ageStepped` schedule. Older apps ignore the extra key and skip Goals with no steps. Their exports contain only the empty placeholder, which newer apps skip during import. Export version 9 writes the Custom schedule directly.
- **Schema is append-only.** The `Goal` record type and the three fields are additive in `App/CloudKit/schema.ckdb`.
