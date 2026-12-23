#!/usr/bin/env python3
"""Offline checks for the Actions timings behind the CLI report."""
import runpy
import unittest
from pathlib import Path

report = runpy.run_path(str(Path(__file__).with_name("ci-timings.py")))


def at(seconds):
    minute, second = divmod(seconds, 60)
    return f"2026-12-20T00:{minute:02}:{second:02}Z"


def job(name, start, end, result="success"):
    return dict(name=name, created_at=at(start - 1), started_at=at(start),
                completed_at=at(end), conclusion=result, steps=[])


def attempt(number, start, jobs, log="", result="success"):
    meta = dict(run_attempt=number, conclusion=result)
    output = "\n".join(f"{at(t)} {text}" for t, text in log)
    return report["attempt"](meta, jobs, report["timestamp"](at(start)), lambda _: output)


def run(attempts, workflow="ci", result="success"):
    meta = dict(created_at=at(0), path=f".github/workflows/{workflow}.yml",
                event="pull_request", run_number=13, run_attempt=len(attempts),
                html_url="https://example.org/13", conclusion=result)
    return report["analyze"](meta, attempts)


class Timings(unittest.TestCase):
    def test_rerun_skips_carried_fast_job_and_advisory_snapshots(self):
        fast = job("Fast checks", 2, 31)
        first = attempt(1, 0, [fast, job("ci", 1, 75, "failure")], [(50, "E2E: running PR smoke suite")], "failure")
        second = attempt(2, 90, [fast, job("ci", 95, 150), job("Screen snapshots (advisory)", 160, 300)],
                         [(100, "E2E: slot 1 using 3 worker(s)")])
        data = run([first, second])
        self.assertEqual((second["dispatch_s"], second["runner_s"], second["seconds"]), (4, 1, 60))
        self.assertEqual((data["group"], data["seconds"], data["gaps_s"]), ("UI PR", 150, 15))
        self.assertEqual(list(report["summary"]([data]))[0]["first_pass"], 0)

    def test_parallel_stages_and_single_worker_recovery(self):
        log = [(4, "##[group]Run script"), (5, "Only docs or snapshot baselines changed. Skipping."),
               (6, "##[endgroup]"), (10, "E2E: slot 1 using 2 worker(s)"),
               (15, "Archiving com.example"), (45, "E2E: iPad output"),
               (46, "Flaky E2E tests (passed on retry):"), (46, "  iPadTests/testRotate()"),
               (60, "Archived app.xcarchive"), (80, "Uploaded com.example build 1"),
               (99, "App Store Connect build 1: version 1, VALID.")]
        a = attempt(1, 0, [job("nightly", 1, 102)], log)
        self.assertEqual((a["archive_s"], a["overlap_s"], a["ui_archive_s"]), (45, 30, 50))
        self.assertEqual(a["recovered"], ["iPadTests/testRotate"])
        self.assertEqual(run([a], "nightly")["available_s"], 99)
        pending = attempt(1, 0, [job("nightly", 1, 102)], log[:-1])
        self.assertIsNone(run([pending], "nightly")["available_s"])
        self.assertTrue(pending["notes"])

    def test_percentiles_keep_slow_passes_and_exclude_no_ops_and_failures(self):
        rows = [run([attempt(1, 0, [job("ci", 2, end)], [(9, "E2E tests skipped: no matches")])])
                for end in [10, 20, 30, 40, 50, 60, 70, 80, 125, 200]]
        rows.append(run([attempt(1, 0, [job("ci", 1, 4, "failure")],
                                 [(3, "E2E tests skipped: none")], "failure")], result="failure"))
        rows.append(run([attempt(1, 0, [job("nightly", 1, 2)],
                                 [(1, "Nightly already shipped HEAD. Skipping.")])], "nightly"))
        regular, skipped = report["summary"](rows)
        self.assertEqual((regular["n"], regular["median"], regular["p90"]), (10, 55, 125))
        self.assertEqual(regular["results"]["failure"], 1)
        self.assertEqual((skipped["group"], skipped["n"]), ("skipped", 0))

    def test_queued_simulator_is_not_a_finished_pr(self):
        queued = dict(name="ci", started_at=None, completed_at=None, conclusion=None, steps=[])
        a = attempt(1, 0, [job("Fast checks", 1, 30), queued], result="queued")
        self.assertIsNone(a["seconds"])

    def test_serial_devices_and_grants_before_ui(self):
        log = [(1, "E2E: waiting for CI to claim a slot"),
               (2, "E2E: slot 1 granted 1 worker(s) (pr-fast)"),
               (4, "elapsed -- Testing started completed."),
               (5, "E2E: slot 1 using 1 worker(s) (iPhone: 1, iPad: 1)"),
               (20, "elapsed -- Testing started completed."),
               (28, "elapsed -- Testing started completed.")]
        a = attempt(1, 0, [job("ci", 1, 30)], log)
        self.assertEqual(a["ui_s"], 23)
        self.assertEqual(a["slot_wait_upper_s"], 1)

    def test_uncertain_wait_and_missing_log(self):
        a = attempt(1, 0, [job("ci", 2, 110)],
                    [(3, "E2E: waiting for one of 2 slots"), (61, "E2E: waiting for the Mac to free up"),
                     (82, "E2E: slot 1 using 1 worker(s)")])
        self.assertEqual(a["slot_wait_upper_s"], 79)
        self.assertEqual(run([attempt(1, 0, [job("ci", 2, 110)])])["group"], "unclassified PR")


if __name__ == "__main__":
    unittest.main()
