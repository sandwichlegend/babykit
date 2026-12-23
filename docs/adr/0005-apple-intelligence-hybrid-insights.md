# Compute Insights deterministically in BabylogCore; layer Apple Intelligence (PCC + on-device) on top

> [ADR-0007](0007-base-insights-on-recurring-changes.md) supersedes the automatic Insights design below. Apple Intelligence now applies only to Ask. The privacy and read-only Ask decisions still stand.

Insights and Ask run with no babylog server (preserving ADR-0001) and no CloudKit sync. `BabylogCore` computes statistical trends, per-kind baseline anomalies, neutral milestones, and cross-dataset correlations in pure Swift so every Member gets exact, testable Insights regardless of phone model. On eligible devices, an Apple Intelligence layer adds Note-to-data checking (extracting dated targets and events from `Note` Entries and `Entry.notes` for `BabylogCore` to compare against actuals), plain-language Insight synthesis, and read-only Ask sessions backed by compact `BabyLog` tools.

On iOS 27+ (when Apple's `com.apple.developer.private-cloud-compute` entitlement is active and the Member has not enabled **On-Device Only** in Settings), the app prefers `PrivateCloudComputeLanguageModel` when online and under quota, falling back seamlessly to on-device `SystemLanguageModel` on iOS 26, offline, or when a Member's daily iCloud PCC quota is reached.

## Considered options

- **Feed raw Entries directly into the language model.** Rejected because iOS 26's on-device `SystemLanguageModel` has a fixed 4,096-token context window and weak raw arithmetic; even with PCC's larger window, deterministic `BabylogCore` math prevents hallucinated counts and keeps the app reliable offline and on iOS 26.
- **Use a third-party cloud LLM.** Rejected because sending Family data through our own or a third-party server contradicts ADR-0001 (no babylog server, private by default) and introduces ongoing per-token costs.
- **Gate all Insights behind Apple Intelligence availability.** Rejected because the statistical analyzer already lives in `BabylogCore`; hiding verified trends and correlations from Members on older iPhones hurts shared Families unnecessarily.
- **Sync Insights or Ask transcripts through CloudKit.** Rejected because probabilistic generated text is not canonical Family data and syncing it would add append-only records to `App/CloudKit/schema.ckdb` for ephemeral output.

## Consequences

- **Pure-Swift analytics live in `BabylogCore`.** Trends, per-kind anomalies, milestones, and cross-dataset correlations are deterministic, offline, instant, and unit-testable without a live language model.
- **Transparent PCC privacy boundary.** Prompts sent to Apple's stateless Private Cloud Compute are disclosed plainly in the shared one-time Apple Intelligence acknowledgment and Ask's privacy notice, with an **On-Device Only** toggle in Settings for Members who want zero off-device inference.
- **Entitlement-gated rollout.** The iOS 27 PCC router ships wired behind a build/entitlement flag so CI and Dev TestFlight builds run cleanly on-device today and enable PCC as soon as Apple approves `com.apple.developer.private-cloud-compute`.
- **Every Insight and Ask answer is evidence-backed and non-medical.** Numbers come from `BabylogCore`, not model arithmetic, and first use of Apple Intelligence features requires acknowledging that output is not medical advice and AI can make mistakes.
- **Schema stays untouched.** Local Insight caches, Dismiss state, **On-Device Only** preference, and the one-time Apple Intelligence acknowledgment stay on-device; `App/CloudKit/schema.ckdb` does not change.
