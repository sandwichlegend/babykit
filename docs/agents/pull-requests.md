# Pull requests

CI runs on each pull request. Mark it ready after these checks pass.

## Before marking ready

- Run `scripts/lint.sh`.
- If the diff touches `App/`, run `scripts/test.sh --dev`. It includes SwiftPM tests. Otherwise run `scripts/test.sh --swift-only`.
- If `App/CloudKit/schema.ckdb` changed, run `scripts/check-cloudkit-schema.sh` without a ref to compare against the merge base.
- For widget changes, [capture the Lock Screen widget](../ci-cd.md#lock-screen-widget-checks) after the last widget edit. Commit the validated crop with the change. Run `scripts/check-lock-screen-glance.sh origin/main` to check the PR locally.
- For UI or UX changes, check that the [screenshots and video](../../.agents/skills/verify-babylog/SKILL.md#evidence) appear and play inline on the PR.

## Local simulator runs

Leave smoke, post-merge, extended and full E2E runs to CI. Preview [blocking and deferred journeys](testing.md#choose-the-journeys) with `scripts/e2e-test.sh --dry-run --affected-since origin/main`. When changing a UI flow or test, build Dev and run one or two relevant targets with `scripts/e2e-test.sh --test-without-building Class/testMethod` or pass a class name.

If a simulator job waits for a slot, run `scripts/sim.sh slots` and tell the user which worktrees hold the slots.
