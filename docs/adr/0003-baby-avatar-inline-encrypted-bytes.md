# Store a Baby's photo or emoji inline in one encrypted field

A Baby's avatar (either a downscaled 512x512 JPEG photo or an emoji) is stored inline on the `Baby` CloudKit record in a single `ENCRYPTED BYTES` field (`encryptedAvatar`), rather than as a `CKAsset` or two separate fields. Keeping it inline puts the photo in iCloud's `encryptedValues` alongside `name` and `birthDate`, loads with the record in one round-trip, and uses the existing `FieldRecord` sync pipeline unchanged. Prefixing the key with `encrypted` also lets older app versions preserve the field as encrypted.

## Considered options

- **Separate `CKAsset` file.** Supports full-resolution images, but adds temp-file and asset-download plumbing and does not use inline `encryptedValues` the same way. Avatars only render as small circles, so full resolution is unnecessary.
- **Two separate fields (`encryptedPhoto` and `encryptedEmoji`).** Because `FieldRecord` merges field by field and only stamps changed keys, one Member setting a photo offline while another sets an emoji could leave both populated. A single tagged field makes switching between photo, emoji, and initials atomic under last-write-wins merge.

## Consequences

- **Avatar size stays small.** Photos are cropped square and compressed to roughly 512x512 JPEG (~50 KB) before saving, keeping the `Baby` record well under CloudKit's 1 MB record limit.
- **Schema is append-only.** Adding `encryptedAvatar` to `App/CloudKit/schema.ckdb` is backward-compatible; moving to `CKAsset` later would require adding a new field and migrating clients.
