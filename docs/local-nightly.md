# Nightly on the release Mac

GitHub hosts CI. The release Mac checks the published BabyKit repository every six hours. It keeps a private copy of the scheduler outside your working tree. Your current branch has no effect on the scheduled build.

## Before activation

1. Protect main. Require a pull request and the GitHub Actions checks **Fast checks** and **App tests**. Review changes to workflows, build steps, scripts and dependencies before merging. Merged code runs on the signing Mac.
2. Configure the [release environment](testflight.md). Verify `gh` has read access, run `scripts/builds.sh --limit 1`, and compare the most recent build with the proposed number.
3. Run `scripts/nightly.py run --dry-run`. It reads GitHub and local history. Pending checks defer the release. A dry run does not sign, change CloudKit or upload anything.
4. After explicit approval for scheduled production uploads, stop the previous schedule. Install only from an audited main checkout with `scripts/nightly.py install`. Verify with `scripts/nightly.py status`. Run `scripts/nightly.py uninstall` before replacing the scheduler or restoring the previous schedule.

## What happens at release time

At 00:05, 06:05, 12:05 and 18:05 local time, the agent checks for a successful push run on the exact main commit. It skips already shipped builds and changes limited to ignored files. Only one job can run at a time.

A fresh temporary clone runs the critical journeys and creates the archive. The agent checks CloudKit Production coverage and rechecks main and CI before uploading that archive. The first run has no earlier commit to compare. Later runs check the schema against the last shipped commit and prepare **What to Test** from merged changes.

The private log is `~/.babykit/nightly/nightly.log`. Build numbers and commits are in `~/.babykit/nightly/history.jsonl`. If the final event is `uploading`, automatic retries stop. Check App Store Connect first. After confirming the outcome, append a copy of that event with its event field changed to `shipped` or `failed`. Preserve the original event and build number.
