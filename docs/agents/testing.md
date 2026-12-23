# Testing BabyLog

Name the user-visible failure before adding a test. Keep it at the lowest layer that reproduces the failure. If an existing test catches it, extend that test only when it misses a real case.

## Pick a layer

1. Use SwiftPM in `Tests/` for calculations, calendars, import and export, store migrations, permissions, sync conflicts and timer transitions. Exercise two stores for offline changes. Run `scripts/test.sh --swift-only`.
2. Use `App/AppTests/` for app wiring, SwiftData and state that needs the host app. Exercise the real model through its public interface. Run `scripts/test.sh --xcode-only --dev`.
3. Use advisory screen snapshots for layout, typography and Dynamic Type. Keep `light-default` and `dark-xxxl`. Preload asynchronous data before rendering. Run `scripts/snapshot-test.sh`.
4. Reserve `App/UITests/` for risks that need the device, such as a keyboard, sheet, gesture, rotation, link or relaunch. Keep arithmetic and input permutations below the UI. CloudSync is disabled in UI tests.

## Choose the journeys

Run `scripts/e2e-test.sh --dry-run --affected-since origin/main` before opening a PR. It shows the same classification, blocking tests and deferred tests that CI prints before building. Use `--dry-run --deferred-since origin/main` to see just the deferred set. See [local checks](pull-requests.md).

Maintain `affected_table` in `scripts/e2e-test.sh`. Each row gives the tier, path prefix and smallest set of `Class/testMethod` targets that exercise the change. Name a class only when the whole class matters. Run `scripts/e2e-test.sh --check-table`.

- Use `pr` for interactions a lower layer cannot prove, including swipes, keyboard input, navigation, rotation, relaunch and edited UI tests. These make the PR **ui-risk**. For example, changes to Goals navigation must keep the iPad sheet and detail checks.
- Use `defer` for lower-risk changes such as Bottle store calculations or the emoji data file. **Post-merge UI checks** runs those journeys on `main`. Use `skip` without targets for paths the UI suite cannot reach. A PR with no blocking UI checks is **regular**. When [CI selects the Mac jobs](../ci-cd.md), lint, SwiftPM, schema, Dev and Watch builds and app-hosted tests still block it.
- Use `SMOKE` for shared paths. A shared app or unknown change runs the critical set on the PR, plus explicitly named interaction methods, edited test classes and affected iPad tests. This replaces broad class selections. Shared lower-layer changes use smoke for the deferred set. See [combined changes and failures](../ci-cd.md).

- Nightly uses `--smoke` for critical journeys such as logging for the right Baby and recovering an edited Entry after relaunch. Keep the release gate small. Add a journey only if the failure should block TestFlight and a cheaper check would miss it.
- **Extended UI checks** runs on request or daily. It includes smoke, iPad rotation, chart gestures, Growth percentiles and keyboard input. Keep screen-specific checks in the affected selection and local full runs when they do not need daily coverage.
- Preview either set with `--dry-run`. See [Nightly and daily checks](../ci-cd.md#nightly-and-daily-checks).

## Keep failures useful

- Seed the state immediately before the action under test. For example, open a saved Goal to check rotation. Test Save separately. Use the default in-memory store unless the test calls `relaunch()`, which requires `persist: true`.
- Wait for observable state with `appears(within:)`, `disappears(within:)`, `becomesHittable(within:)`, `firstToAppear` or `eventually`. Avoid fixed delays.
- Treat a pass on retry as a failure to investigate. Inspect the first failed action in the result bundle. Distinguish a product bug, a setup failure and a runner failure before changing the test. Reproduce the affected method with `BABYLOG_E2E_ITERATIONS=1`. Keep the regression check if the app failed. An XCTest expected failure stays visible without blocking. A skipped or missing selected test fails the run.
