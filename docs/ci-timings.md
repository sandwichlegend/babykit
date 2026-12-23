# CI timing reports

Run `scripts/ci-timings.py` from the repository with an authenticated GitHub CLI. It reads the latest 20 CI runs. It never starts a build.

```sh
scripts/ci-timings.py --workflow ci --limit 50
```

Use `--limit` for 1 to 100 recent runs per workflow. To repeat a comparison, pass each Actions run ID from the links with `--run`. Save the JSON to keep a record before GitHub expires logs.

## Read the report

- Regular PRs skip blocking UI tests. UI PRs run them. If a build fails before the selection is visible, the report leaves it unclassified. Manual CI and skipped runs are separate.
- Total time starts at the first trigger and ends when the last blocking job finishes. It includes reruns and time between attempts. Each attempt shows the queue for the job that finished last. A previous attempt’s successful job is not counted again. Advisory snapshots are excluded.
- The median and nearest-rank p90 use successful runs with complete evidence. Always check the failure and cancellation counts too. With fewer than ten observations p90 is the maximum.
- Slot waits are upper bounds from a wait message to the next visible acquisition or completion. They can overlap build time. Retry work sums logged test seconds, which can overlap across workers. A serial worker can report a recovered test without printing its duration.

Run `scripts/ci-timings-test.py` for offline fixtures. The same tests run in lint.
