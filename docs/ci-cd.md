# BabyKit checks

GitHub runs [CI](../.github/workflows/ci.yml) on pull requests and pushes to main. A Linux job checks which files changed. GitHub skips both Mac jobs for changes confined to the website, project documentation, design references, agent settings or GitHub configuration. The Mac jobs still run for bundled legal files, scripts, unknown paths and manual runs. If Git cannot compare the revisions, both jobs run.

- **Fast checks** runs lint, package tests, CloudKit compatibility and release script tests with simulated uploads.
- **App tests** builds the Dev and Watch apps and runs app tests. On a pull request it runs the affected UI tests. On main it runs deferred tests. A manual run adds the smoke tests.
- **Website** publishes [babykit.app](https://babykit.app) to Cloudflare Pages when changes to the site, legal documents, or workflow reach `main`. Pull requests and manual runs only build the site.

## Lock Screen widget checks

For changes to **At a glance**, use a synthetic log. Save a screenshot cropped to just the widget in `Tests/BabylogCoreTests/Fixtures/lock-screen-glance.png`. Run `scripts/check-lock-screen-glance.sh origin/main`. The check reads the visible Feed, Diaper and Sleep rows.

## Nightly and daily checks

Run **Extended UI checks** manually for the production simulator build, extended journeys and snapshot comparisons. Set the repository variable `DAILY_UI` to `true` for daily checks. Review baseline changes locally and submit them through a pull request.

The maintainer runs [Nightly](local-nightly.md) separately on a trusted Mac. See [release setup](testflight.md).
