"""python3 tests/test_runners_watch.py"""
import sys, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "runners"))
import watch

NOW = watch.stamp("2026-12-26T12:00:00Z")


def view(status="running", total=3, at="2026-12-26T11:59:30Z"):
    return {"updated_at": at, "service": {"status": status}, "capacity": {"total": total}}


class Watch(unittest.TestCase):
    def test_ioniontv(self):
        ask = lambda v, on=True: watch.ioniontv_problem(NOW, v, on)
        self.assertIsNone(ask(view()))
        self.assertIn("aucune place", ask(view(total=0)))  # the outage of December 2026
        self.assertIn("arrêté", ask(view(), False))
        self.assertIn("ne répond plus", ask(view(at="2026-12-26T11:00:00Z")))
        self.assertIsNone(ask(view("paused", 0, "2026-12-26T09:00:00Z"), False))
        self.assertIn("pause", ask(view("paused", 0, "2026-12-24T09:00:00Z"), False))
        self.assertTrue(ask(None, False))

    def test_pool(self):
        self.assertIsNone(watch.pool_problem(NOW, []))
        self.assertIn("2 groupe", watch.pool_problem(NOW, ["secret-org stuck", "b unregistered"]))
        self.assertIsNone(watch.pool_problem(NOW, [f"service paused {NOW - 60}"]))
        self.assertIn("pause", watch.pool_problem(NOW, [f"service paused {NOW - 90000}"]))

    def test_minutes(self):
        job = {"runner_group_name": "GitHub Actions", "conclusion": "success", "labels": ["ubuntu-latest"],
               "started_at": "2026-12-26T10:00:00Z", "completed_at": "2026-12-26T10:01:05Z"}
        self.assertEqual(watch.job_minutes(job), 2)
        self.assertEqual(watch.job_minutes({**job, "labels": ["macos-15"]}), 20)
        self.assertEqual(watch.job_minutes({**job, "runner_group_name": "Default"}), 0)
        self.assertEqual(watch.job_minutes({**job, "conclusion": "skipped"}), 0)

    def test_credit(self):
        runs = {"1": {"repo": "me/known", "at": NOW - 60, "min": 80},
                "2": {"repo": "me/private-one", "name": "Browser trial", "at": NOW - 60, "min": 40},
                "3": {"repo": "me/known", "at": NOW - 10 * 86400, "min": 900}}
        found = watch.credit_problems(NOW, NOW - 20 * 86400, runs)
        self.assertEqual(set(found), {"credit-day", "credit-month"})
        for _, body, _ in found.values():
            self.assertIn("known", body)
            self.assertIn("- private-one, Browser trial : 40 min", body)

    def test_waiting(self):
        job = {"status": "queued", "labels": ["self-hosted", "x"], "created_at": "2026-12-26T09:00:00Z"}
        ask = lambda **change: len(watch.waiting_jobs(NOW, [{**job, **change}]))
        self.assertEqual(ask(), 1)
        self.assertEqual(ask(created_at="2026-12-26T11:00:00Z"), 0)
        self.assertEqual(ask(labels=["ubuntu-latest"]), 0)
        self.assertEqual(ask(status="in_progress"), 0)

    def test_one_alert_then_one_end(self):
        sent, problems, bad = [], {}, {"ioniontv": ("t", "b", "d")}
        look = lambda found: watch.settle(problems, found, "gloss", lambda *a: sent.append(a[:2]))
        look(bad); self.assertEqual(sent, [])
        look(bad); look(bad); self.assertEqual(sent, [("open", "ioniontv")])
        look({}); look({}); self.assertEqual(sent[1:], [("close", "ioniontv")])
        look(bad); look({}); self.assertEqual(len(sent), 2)  # a blip says nothing

    def test_a_failed_send_is_tried_again(self):
        problems, bad = {}, {"ioniontv": ("t", "b", "d")}
        def broken(*_): raise RuntimeError
        watch.settle(problems, bad, "gloss", broken)
        with self.assertRaises(RuntimeError): watch.settle(problems, bad, "gloss", broken)
        self.assertFalse(problems["ioniontv"]["sent"])

    def test_an_alert_that_never_arrived_goes_again(self):
        def ask(issues, sent_at=NOW - 600, **more):
            problems, shown = {"a": {"seen": 2, "sent": True, "sent_at": sent_at, "title": "t", **more}}, []
            watch.confirm(problems, NOW, "gloss", lambda: issues, shown.append)
            return problems["a"]["sent"], shown
        issue = {"body": "x <!-- runners-alert:a-gloss -->", "state": "open", "created_at": "2026-12-01T00:00:00Z"}
        self.assertEqual(ask([issue]), (True, []))
        self.assertEqual(ask([]), (False, ["t"]))
        self.assertEqual(ask([{**issue, "state": "closed"}]), (False, ["t"]))  # an older alert
        self.assertEqual(ask([{**issue, "state": "closed", "created_at": "2026-12-26T11:51:00Z"}]), (True, []))
        self.assertEqual(ask([], NOW - 60), (True, []))  # too early to tell
        self.assertEqual(ask([], lost=True), (True, []))  # already said, again in six hours
        self.assertEqual(ask([], NOW - 7 * 3600, lost=True), (False, ["t"]))


unittest.main()
