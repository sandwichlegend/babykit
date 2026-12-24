# TestFlight and device builds

Only the release maintainer needs these settings. Run simulator tests with `scripts/test.sh` without them. Never build an unreviewed branch on a machine with signing access.

## Release Mac

Set `BABYKIT_TEAM_ID` to the signing team's identifier. Point `ASC_ENV` at the existing private App Store Connect environment file or use `~/.appstoreconnect/babykit.env`. The file defines `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_PATH`. Keep it and the private key outside the repository, readable only by the release account.

Use `CKTOOL_ENV` for the CloudKit management token file. The default is `~/.appstoreconnect/cloudkit.env`. Keep device installation credentials in `~/.babylog/r2.env`. Never pass credentials to pull request jobs.

## Dev TestFlight

Add `deploy-dev` to your open BabyKit PR or choose **Actions → Dev TestFlight → Run workflow** on your branch. The owner must push that exact commit from the configured Mac. Manual builds also accept protected `main`. Forks cannot request a build. The label is removed after the run.

The release agent checks the current revision, runs `scripts/test.sh --dev`, verifies Dev CloudKit Production coverage and uploads to Dev TestFlight. Removing the label or cancelling the job before the final check stops a pending upload. See the [release agent setup](local-nightly.md) for both channels.

## Check the target

Run these commands to inspect the app, extensions and signing profile names without signing or uploading.

```sh
scripts/testflight.sh --channel prod --dry-run
scripts/testflight.sh --channel dev --dry-run
scripts/testflight.sh --channel r2 --adhoc --dry-run
```

Prod and Dev keep their existing App Store Connect records and separate CloudKit containers. R2 uses the Dev container and a separate local store. Keep the bundle identifiers, App Groups and container identifiers stable.

## Release checks

1. Confirm the exact reviewed revision passed CI. Use a dedicated checkout and a higher build number than the last upload.
2. Run `scripts/cloudkit-schema.sh --channel prod --check-only --require-prod` for a read-only comparison. Replace `prod` with `dev` for Dev. Changes to the schema require separate approval and deployment to both Production containers.
3. See [Local Nightly](local-nightly.md) for scheduled releases. For an approved Dev upload run `scripts/test.sh --dev`, check the Dev schema and run `scripts/testflight.sh --channel dev`. To generate a requested device install link, use `scripts/install-link.sh` on a trusted checkout. The signing scripts can create or renew Apple resources.
4. Confirm TestFlight processing and distribution to the intended group. Verify an update over the previous build retains the existing log. Before App Store submission run the full suite and snapshot comparison on that same commit.

Obtain explicit approval before any production upload or change to Apple Developer or CloudKit Production.

## Install links

Use a private file at `~/.babylog/r2.env` or set `BABYLOG_R2_ENV` to its path. Set `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET` and `R2_PUBLIC_URL`. Restrict the key to the builds bucket. Keep installation URLs private.
