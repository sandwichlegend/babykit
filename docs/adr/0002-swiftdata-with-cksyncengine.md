# SwiftData for local storage, CKSyncEngine for sync

SwiftData's built-in iCloud sync can sync only the private database, not a shared one, so it can't sync a Family between Members. We store data locally in SwiftData and sync it ourselves with CKSyncEngine. That covers both the private and shared databases. iOS 26 is the minimum version.

## Considered options

- **Core Data with its built-in iCloud sync (NSPersistentCloudKitContainer).** It supports shared databases and needs less code. We rejected it because Apple controls how conflicts are resolved and we lose control over which fields are encrypted.

## Consequences

- **We own the sync code.** That means mapping records to and from iCloud, creating and accepting share links, and resolving conflicts. When two Members edit the same field, the later edit wins. When they stop the same running timer before syncing, the first stop wins. A Member can still correct the end time or Continue the timer.
- **We choose what is encrypted.** We decide field by field what is end-to-end encrypted with iCloud's `encryptedValues`.
- **Revisit later.** If SwiftData adds shared-database sync, compare it against this code before switching.
