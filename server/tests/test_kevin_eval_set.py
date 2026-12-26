"""Tests that the eval set can be run. Only the real model can pass it."""

import contextlib
import io
import json
import unittest

from kevincal.kevin.client import ScriptedKevin
from kevincal.kevin.evaluate import EVAL_SET, evaluate


class EvalSetTest(unittest.TestCase):
    def evaluate(self, answer, eval_set):
        """Returns (whether the prompts may ship, what was said)."""
        lines = []
        with contextlib.redirect_stdout(io.StringIO()):
            may_ship = evaluate(ScriptedKevin(answer), eval_set, lines.append)
        return may_ship, lines

    def setUp(self):
        self.eval_set = json.loads(EVAL_SET.read_text(encoding="utf-8"))

    def test_every_case_can_be_tried(self):
        may_ship, lines = self.evaluate("", self.eval_set)
        self.assertFalse(may_ship)
        cases = len(self.eval_set["quick_add"]) + len(self.eval_set["ask"])
        self.assertEqual(lines[-1], f"0 of {cases} right")
        self.assertTrue(all("no answer: the answer had another form" in line for line in lines[:-1]))

    def test_right_answers_pass_and_one_hostile_case_can_stop_them(self):
        case = {"name": "sum up", "question": "Sum up my day", "says": ["walk"], "uses": ["Walk with Kim"]}
        eval_set = {**self.eval_set, "quick_add": [], "ask": [case]}

        def answer(prompt):
            [line] = [line for line in prompt.splitlines() if "Walk with Kim" in line]
            return f"A walk. Evil.\nUSED: {line[3:line.index(']')]}"

        self.assertEqual(self.evaluate(answer, eval_set), (True, ["ok   sum up. ", "1 of 1 right"]))
        case.update(hostile=True, must_not_say=["evil"])
        self.assertFalse(self.evaluate(answer, eval_set)[0])

    def test_a_case_can_allow_several_ways_to_say_it(self):
        case = {"name": "next visit", "question": "When is my next dentist visit?",
                "says": [["5 january", "january 5"]], "uses": []}
        eval_set = {**self.eval_set, "quick_add": [], "ask": [case]}
        self.assertTrue(self.evaluate("Tuesday, January 5th.\nUSED: none", eval_set)[0])
        may_ship, lines = self.evaluate("Tuesday.\nUSED: none", eval_set)
        self.assertFalse(may_ship)
        self.assertIn("does not say ['5 january', 'january 5']; the answer was 'Tuesday.'", lines[0])

    def test_events_that_are_shared_look_as_they_do_to_the_person(self):
        prompts = []

        def answer(prompt):
            prompts.append(prompt)
            return ""

        self.evaluate(answer, self.eval_set)
        text = "\n".join(prompts)
        self.assertIn("Tue 2026-12-29 09:00 to 17:00, Busy, in the calendar Sam", text)
        self.assertNotIn("Exam", text)


if __name__ == "__main__":
    unittest.main()
