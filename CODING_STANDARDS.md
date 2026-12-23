# Coding standards

The judgment calls a reviewer checks. `scripts/lint.sh` enforces the mechanical rules, so a rule a script can check belongs there, not here.

- **Comments state a reason.** A comment earns its line only when it says why: a constraint, a workaround, an invariant the code cannot show. Code that needs a comment to say what it does gets clearer names instead.
- **Tests belong at the lowest layer that catches the bug.** Don't add an XCUITest for logic, formatting, validation, or state transitions that can be tested in SwiftPM or `BabylogAppTests`, and don't duplicate coverage across layers. See `docs/agents/testing.md`.
- **UI and UX changes.** Check the PR's screenshots and play the video. They should show the changed screens, widgets, or Live Activities and the result of the interaction. Use the evidence checklist in `.agents/skills/verify-babylog/SKILL.md`.
