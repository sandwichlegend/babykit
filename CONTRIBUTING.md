# Contributing to BabyKit

Start with the [development setup](README.md#development). Use fictional families for tests, screenshots and bug reports. Keep real exports, logs and iCloud invitations private.

1. Fork the repository and make a branch for one change.
2. Check your Git author name and email before committing. GitHub offers a private no-reply address under **Settings → Emails**.
3. Run `scripts/lint.sh` and `scripts/test.sh --dev`. See [testing](docs/agents/testing.md) for focused checks.
4. Explain what changed and how you tested it. For changes to a screen, include screenshots or a short recording with synthetic data.

Keep CloudKit schema changes additive. The migration tests must still open the original store. Before releasing schema changes, the maintainer must deploy both containers to CloudKit Production.

Contributions to the code use the [MIT license](LICENSE). Check [NOTICE](NOTICE) before reusing third-party assets or data.
