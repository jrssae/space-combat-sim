"""scripts/task_ids.py: decimal milestone ids and the comment check, on a temp tree."""
import importlib.util
import os
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
_spec = importlib.util.spec_from_file_location("task_ids", os.path.join(ROOT, "scripts", "task_ids.py"))
task_ids = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(task_ids)

TABLE = "| Task | Title | Status |\n|---|---|---|\n| T01 | First | done |\n| T02 | Second | not started |\n"


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


class TaskIdsTest(unittest.TestCase):
    def test_decimal_milestones_sort_between_their_neighbours(self):
        order = sorted(["10", "9.5", "9", "13.5", "13"], key=task_ids.milestone_key)
        self.assertEqual(order, ["9", "9.5", "10", "13", "13.5"])

    def test_milestone_files_keep_decimal_numbers(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m9-a.md", "m9.5-b.md", "m13.5-c.md", "m10-d.md"):
                write(root, f"docs/milestones/{name}", TABLE)
            self.assertEqual(sorted(task_ids.milestone_files(root), key=task_ids.milestone_key),
                             ["9", "9.5", "10", "13.5"])

    def test_the_live_latest_milestone_is_not_cut_to_an_integer(self):
        files = task_ids.milestone_files()
        self.assertIn("9.5", files)
        self.assertIn("13.5", files)

    def test_tasks_read_bare_and_prefixed_rows(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "m.md", TABLE + "| M3-T07 | Wings | done |\n")
            self.assertEqual(set(task_ids.tasks(os.path.join(root, "m.md"))), {"T01", "T02", "T07"})

    def test_check_flags_unknown_ids_in_comments_only(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "docs/milestones/m10-y.md", TABLE)
            write(root, "src/a.gd", "var x = 1  # fine (M9.5-T01)\n## bad M9.5-T09 here\nvar s = \"M9.5-T77\"\n")
            write(root, "native/src/b.rs", "// M10-T02 ok, M10-T05 not\nlet s = \"M10-T06\";\n")
            write(root, "tools/c.py", '"""Doc M9.5-T03\nmore M10-T01\n"""\nx = 1  # M12-T19\n')
            bad = task_ids.check(root)
            self.assertEqual(sorted(bad), sorted([
                "src/a.gd:2 M9.5-T09", "native/src/b.rs:1 M10-T05", "tools/c.py:1 M9.5-T03", "tools/c.py:4 M12-T19"]))

    def test_the_repository_comments_pass(self):
        self.assertEqual(task_ids.check(), [])


if __name__ == "__main__":
    unittest.main()
