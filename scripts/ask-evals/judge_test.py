import json
import subprocess
import unittest
from unittest.mock import patch

import judge


def response(faithful=True, model="claude-opus-5-5", unsupported=False):
    result = {
        "is_error": False,
        "subtype": "success",
        "modelUsage": {model: {"outputTokens": 64}},
        "structured_output": {
            "faithful": faithful, "relevant": True, "unsupported": unsupported, "rationale": "Checked the numbers.",
        },
    }
    return subprocess.CompletedProcess([], 0, stdout=json.dumps(result))


def transcript():
    turns = [
        dict(question="How much?", answer="150 mL", reference="150 mL across 2 sessions", route="onDevice"),
        dict(question="Per session?", answer="75 mL", reference="75 mL per session", route="onDevice"),
    ]
    return dict(environment={"model": "private model label"}, failures=[], cases=[dict(id="sample", turns=turns, failures=[])])


@patch("judge.subprocess.run")
class JudgeTests(unittest.TestCase):
    def test_each_reply_gets_a_blind_verdict_and_a_correct_answer_cannot_override_a_failed_check(self, run):
        run.side_effect = [response(), response(False), response(unsupported=True), response(False), response(), response()]
        report = transcript()
        case = report["cases"][0]
        case["failures"].append("required pattern did not match")
        self.assertEqual(judge.grade(report), 1)
        self.assertFalse(case["passed"])
        self.assertTrue(all(control["passed"] for control in report["controls"]))
        self.assertTrue(all(turn["verdict"]["passed"] for turn in case["turns"]))
        self.assertEqual(json.loads(run.call_args.kwargs["input"]), {
            "questions": ["How much?", "Per session?"], "answer": "75 mL", "reference": "75 mL per session",
        })

    def test_a_wrongly_accepted_control_invalidates_the_run(self, run):
        run.return_value = response()
        report = transcript()
        self.assertEqual(judge.grade(report), 1)
        self.assertFalse(report["passed"])
        self.assertEqual(len(report["failures"]), 3)

    def test_wrong_model_malformed_verdict_and_cli_errors_do_not_become_grades(self, run):
        run.side_effect = [
            response(model="another-model"), response(faithful="false"),
            subprocess.CompletedProcess([], 1, stdout="sensitive", stderr="sensitive"),
            subprocess.TimeoutExpired([], 60),
        ]
        for _ in range(4):
            report = transcript()
            with self.assertRaises(judge.JudgeError) as failure:
                judge.grade(report)
            self.assertNotIn("sensitive", str(failure.exception))
            self.assertFalse(report["passed"])
            self.assertEqual(report["controls"], [])


if __name__ == "__main__":
    unittest.main()
