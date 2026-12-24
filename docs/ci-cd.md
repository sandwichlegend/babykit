# BabyKit checks

GitHub runs [CI](../.github/workflows/ci.yml) on pull requests and pushes to main. On pull requests, a Linux job checks which files changed. GitHub skips both Mac jobs for changes confined to the website, project documentation, design references, agent settings or workflow files. The Mac jobs still run for bundled legal files, scripts, unknown paths and manual runs. Both jobs run if Git cannot compare revisions. They also run on every push to main because Nightly requires successful checks on the exact release commit.

- **Fast checks** runs lint, package tests, CloudKit compatibility and release script tests with simulated uploads.
- **App tests** builds the Dev and Watch apps and runs app tests. On a pull request it runs the affected UI tests. On main it runs deferred tests. A manual run adds the smoke tests.
- **Website** publishes [babykit.app](https://babykit.app) to Cloudflare Pages when changes to the site, legal documents, or workflow reach `main`. Pull requests and manual runs only build the site.

## Local checks for the owner

Keep the public repository’s self-hosted runner list empty. A private LaunchAgent polls GitHub every 20 seconds. It accepts no incoming connections or commands from workflow files. It runs a fixed list of checks in a dedicated clone and reports one combined status per workflow run. Both required GitHub jobs wait for that result. If the Mac does not claim the run within 90 seconds, GitHub runs the Mac jobs.

**Re-run failed jobs** lets the Mac claim the new attempt. A new local attempt replaces the previous result. GitHub checks the attempt number before accepting it. If the Mac is unavailable, choose **Re-run all jobs** to let GitHub select hosted runners again.

A pre-push hook records commits and file trees you push to BabyKit from this clone and its worktrees. **Review code before pushing it.** Pushing a contributor’s branch yourself can authorize their code. The hook runs before Git confirms the push. Local tests run with your Mac account’s permissions.

- PRs require the owner as author, actor and rerun initiator, a branch in BabyKit, the exact recorded commit and an up-to-date base. Forks and other contributors use GitHub.
- Main requires an owner push and a file tree identical to a recorded push. The Mac compares the entire push against the previous main tip from GitHub’s activity log. If the recorded push does not match or its base cannot be verified, GitHub runs the checks. Nightly has its own trust policy for merged code.

Run `scripts/local-ci.py install` from a reviewed checkout with GitHub CLI authenticated as the owner. The installer copies both scripts outside the working tree. Inspect `~/.babykit/ci/ci.log` for results. To stop polling, run `launchctl bootout gui/$(id -u)/local.babykit.ci` and remove `~/Library/LaunchAgents/local.babykit.ci.plist`. Remove the installed `pre-push` hook from `git rev-parse --git-path hooks` to stop recording pushes. Stop polling before reinstalling.

## Lock Screen widget checks

For changes to **At a glance**, use a synthetic log. Save a screenshot cropped to just the widget in `Tests/BabylogCoreTests/Fixtures/lock-screen-glance.png`. Run `scripts/check-lock-screen-glance.sh origin/main`. The check reads the visible Feed, Diaper and Sleep rows.

## Nightly and daily checks

Run **Extended UI checks** manually for the production simulator build, extended journeys and snapshot comparisons. Set the repository variable `DAILY_UI` to `true` for daily checks. Review baseline changes locally and submit them through a pull request.

[Nightly TestFlight](local-nightly.md) and [Dev TestFlight](testflight.md) show release progress in Actions. The trusted Mac signs and uploads both channels.
