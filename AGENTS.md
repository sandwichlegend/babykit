# BabyKit

## Reporting back

Describe each change using the labels people see in the app. Say where to find it and what it does.

When sharing a recording in T3 Code, embed the local copy as `![What the video shows](/absolute/path/to/recording.mp4)`. Private GitHub links can require a separate sign-in.

## Working in this repo

- Before filing or shaping GitHub issues, read `docs/agents/issue-tracker.md`. For triage label names, read `docs/agents/triage-labels.md`.
- Before exploring domain behavior, read `docs/agents/domain.md`.
- Before adding or changing tests, adjusting CI selection or investigating retries, read `docs/agents/testing.md`.
- For in-app icons, use `babylog-icons`. For Home Screen app icons, use `app-icon`.
- For UI or UX changes, including widgets and Live Activities, use `verify-babylog`. Include screenshots and a short video on the PR.
- Before opening, updating, or marking a PR ready, read `docs/agents/pull-requests.md`. Also consult it for local E2E runs or simulator slot delays.
- When reviewing code, read `CODING_STANDARDS.md`.
- For CI or releases, read `docs/ci-cd.md`. For signing, install links, or schema deployment, read `docs/testflight.md`.

## Safeguards

- Keep the CloudKit schema append-only and SwiftData compatible with `v1-store.store`.
- Before merging schema changes, tell the user both containers need deployment to CloudKit Production first.
- Get explicit approval for production uploads and changes to Apple Developer or CloudKit Production. A requested install link authorizes creating or refreshing R2 Ad Hoc profiles.
