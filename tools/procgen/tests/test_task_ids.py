"""scripts/task_ids.py: decimal milestone ids and the comment check, on a temp tree."""
import contextlib
import importlib.util
import io
import ntpath
import os
import tempfile
import unittest
from unittest import mock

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

    def test_the_live_milestone_numbers_are_not_cut_to_integers(self):
        files = task_ids.milestone_files()
        self.assertIn("9.5", files)
        self.assertIn("13.5", files)

    def test_tasks_read_bare_and_prefixed_rows(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "m.md", TABLE + "| M3-T07 | Wings | done |\n")
            self.assertEqual(set(task_ids.tasks(os.path.join(root, "m.md"))), {"T01", "T02", "T07"})

    def test_tasks_read_linked_id_cells(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "m.md", "| [T08](m/T08.md) | A | Linked: detail | in progress |\n| [M3-T09](m3/T09.md) | - | Prefixed | done |\n")
            rows = task_ids.tasks(os.path.join(root, "m.md"))
            self.assertEqual(rows["T08"], ("Linked", "in progress"))
            self.assertEqual(rows["T09"], ("Prefixed", "done"))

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

    def test_bare_ids_read_the_roadmaps_milestone_in_progress(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m9.5-x.md", "m10-y.md", "m13.5-z.md"):
                write(root, f"docs/milestones/{name}", TABLE)
            write(root, "docs/roadmap.md", "| Milestone | Status |\n|---|---|\n| M9.5 Upkeep | **in progress** |\n"
                                           "| M10 Capitals | **paused** |\n| M13.5 Fit | planned |\n")
            self.assertEqual(os.path.basename(task_ids.current_milestone(root)), "m9.5-x.md")

    def test_without_one_milestone_in_progress_bare_ids_stop_and_say_so(self):
        for rows, count in (("| M9.5 Upkeep | in progress |\n| M13.5 Fit | in progress |\n", 2),
                            ("| M9.5 Upkeep | accepted |\n| M13.5 Fit | planned |\n", 0)):
            with tempfile.TemporaryDirectory() as root:
                for name in ("m9.5-x.md", "m13.5-z.md"):
                    write(root, f"docs/milestones/{name}", TABLE)
                write(root, "docs/roadmap.md", rows)
                err = io.StringIO()
                with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                    self.assertIsNone(task_ids.current_milestone(root))
                    self.assertEqual(task_ids.main(["T01"], root), 2)
                    self.assertEqual(task_ids.main(["M9.5-T01"], root), 0)
                self.assertIn(f"{count} milestones in progress", err.getvalue())

    def test_a_qualified_id_without_a_milestone_file_never_reads_another_milestone(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.6-y.md", TABLE)
            write(root, "docs/roadmap.md", "| M9.6 Engine | in progress |\n")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(task_ids.main(["M99-T01", "M9.6-T02"], root), 1)
            self.assertEqual(out.getvalue().splitlines(), ["M99-T01 (no milestone file)", "T02 (not started)"])

    def test_a_task_missing_from_a_known_milestone_fails(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.6-y.md", TABLE)
            write(root, "docs/roadmap.md", "| M9.6 Engine | in progress |\n")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(task_ids.main(["M9.6-T99"], root), 1)
            self.assertEqual(out.getvalue().splitlines(), ["T99 (not in the table)"])

    def test_qualified_ids_alone_need_no_current_milestone(self):
        for rows in ("", "| M9.5 Upkeep | in progress |\n| M9.6 Engine | in progress |\n"):
            with tempfile.TemporaryDirectory() as root:
                for name in ("m9.5-x.md", "m9.6-y.md"):
                    write(root, f"docs/milestones/{name}", TABLE)
                write(root, "docs/roadmap.md", rows)
                out, err = io.StringIO(), io.StringIO()
                with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                    self.assertEqual(task_ids.main(["M9.6-T01", "M12-T19"], root), 1)
                self.assertEqual(out.getvalue().splitlines(), ["T01 (done)", "M12-T19 (no milestone file)"])
                self.assertEqual(err.getvalue(), "")

    def test_a_branch_named_m_n_picks_its_milestone_only_while_it_is_in_progress(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m9.5-x.md", "m9.6-y.md", "m10-z.md"):
                write(root, f"docs/milestones/{name}", TABLE)
            write(root, "docs/roadmap.md", "| M9.5 Upkeep | accepted |\n| M9.6 Engine | in progress |\n"
                                           "| M10 Capitals | paused |\n")
            self.assertEqual(os.path.basename(task_ids.current_milestone(root, "m9.6")), "m9.6-y.md")
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                self.assertIsNone(task_ids.current_milestone(root, "m10"))
            self.assertIn("branch m10 names M10", err.getvalue())
            for other in ("main", "m3-t09", "m1-first-flight", "t3/abc", "worktree-x"):
                self.assertEqual(os.path.basename(task_ids.current_milestone(root, other)), "m9.6-y.md", other)

    def test_a_marker_inside_a_string_is_not_a_comment(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "src/a.gd", 'print("# M9.5-T77")\nvar s = \'#\' + "x\\"#" # M9.5-T78\n')
            write(root, "native/src/b.rs", 'let s = "// M9.5-T77"; // M9.5-T79\n')
            write(root, "scripts/c.sh", 'echo "# M9.5-T77" ${#x} # M9.5-T80\n')
            self.assertEqual(sorted(task_ids.check(root)), [
                "native/src/b.rs:1 M9.5-T79", "scripts/c.sh:1 M9.5-T80", "src/a.gd:2 M9.5-T78"])

    def test_a_marker_inside_a_multiline_string_is_not_a_comment(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "src/a.gd", "var s = '''\n# M9.5-T77\n''' # M9.5-T81\nvar t = \"\"\"\n# M9.5-T77\n\"\"\"\n")
            write(root, "tools/b.py", "'''Doc M9.5-T82'''\nx = \"\"\"a\nb\"\"\"; y = \"# M9.5-T77\"\n")
            self.assertEqual(sorted(task_ids.check(root)), ["src/a.gd:3 M9.5-T81", "tools/b.py:1 M9.5-T82"])

    def test_rust_char_literals_raw_strings_and_block_comments(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "native/src/b.rs",
                  "if c == '\"' { } // M9.5-T83\n"
                  "let q = '\\''; let s = \"// M9.5-T77\"; // M9.5-T84\n"
                  "fn f<'a>(s: &'a str) {} // M9.5-T85\n"
                  "let r = r#\"// M9.5-T77 \"quoted\" \"#; // M9.5-T86\n"
                  "let m = \"one\n// M9.5-T77\n\"; /* M9.5-T87\n M9.5-T88 */\n")
            self.assertEqual(sorted(task_ids.check(root)), [
                "native/src/b.rs:1 M9.5-T83", "native/src/b.rs:2 M9.5-T84", "native/src/b.rs:3 M9.5-T85",
                "native/src/b.rs:4 M9.5-T86", "native/src/b.rs:7 M9.5-T87", "native/src/b.rs:8 M9.5-T88"])

    def test_check_does_not_need_one_milestone_in_progress(self):
        for rows in ("| M9.5 Upkeep | accepted |\n| M10 Capitals | **paused** |\n",
                     "| M9.5 Upkeep | in progress |\n| M13.5 Fit | in progress |\n"):
            with tempfile.TemporaryDirectory() as root:
                for name in ("m9.5-x.md", "m13.5-z.md"):
                    write(root, f"docs/milestones/{name}", TABLE)
                write(root, "docs/roadmap.md", rows)
                write(root, "src/a.gd", "# M9.5-T01\n")
                self.assertEqual(task_ids.main(["--check"], root), 0)

    def test_only_a_status_of_exactly_in_progress_counts(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m9.5-x.md", "m10-y.md", "m13.5-z.md"):
                write(root, f"docs/milestones/{name}", TABLE)
            write(root, "docs/roadmap.md", "| M9.5 Upkeep | ** In Progress ** |\n| M10 Capitals | planned (not in progress) |\n"
                                           "| M13.5 Fit | in progress since May |\n")
            self.assertEqual(task_ids.milestones_in_progress(root), ["9.5"])

    def test_in_progress_with_a_note_in_parentheses_counts(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("m9.5-x.md", "m10-y.md", "m13.5-z.md"):
                write(root, f"docs/milestones/{name}", TABLE)
            write(root, "docs/roadmap.md", "| M9.5 Upkeep | accepted |\n| M10 Capitals | in progress (resumed 2026-12-13) |\n"
                                           "| M13.5 Fit | in progress since May (paused) |\n")
            self.assertEqual(task_ids.milestones_in_progress(root), ["10"])
            self.assertEqual(os.path.basename(task_ids.current_milestone(root, "m10")), "m10-y.md")

    def test_shell_quotes_and_here_documents_across_lines_are_not_comments(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "scripts/c.sh",
                  'echo "one\n# M9.5-T77\n" # M9.5-T90\n'
                  "x='a\n# M9.5-T77'\n"
                  'y="$(cmd "${a}" \'{print}\' <<< "${b}")" # M9.5-T91\n'
                  "cat <<'EOF'\n# M9.5-T77\nEOF\n"
                  "cat <<-EOF # M9.5-T92\n\t# M9.5-T77\n\tEOF\n"
                  "cat << EOF\n# M9.5-T77\nEOF\n# M9.5-T93\n")
            self.assertEqual(sorted(task_ids.check(root)), [
                "scripts/c.sh:10 M9.5-T92", "scripts/c.sh:16 M9.5-T93", "scripts/c.sh:3 M9.5-T90",
                "scripts/c.sh:6 M9.5-T91"])

    def test_python_strings_that_are_not_docstrings_are_not_comments(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "tools/b.py", '"""Module M9.5-T94"""\nX = """\nM9.5-T77\n"""\n\n\nclass A:\n    """Class\n    M9.5-T95"""\n\n'
                                      '    def f(self):\n        \'\'\'Function M9.5-T96\'\'\'\n        return """M9.5-T77"""  # M9.5-T97\n')
            self.assertEqual(sorted(task_ids.check(root)), [
                "tools/b.py:1 M9.5-T94", "tools/b.py:12 M9.5-T96", "tools/b.py:13 M9.5-T97", "tools/b.py:9 M9.5-T95"])

    def test_check_passes_with_one_milestone_in_progress(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "docs/milestones/m9.5-x.md", TABLE)
            write(root, "docs/roadmap.md", "| M9.5 Upkeep | in progress |\n")
            write(root, "src/a.gd", "# M9.5-T01\n")
            self.assertEqual(task_ids.main(["--check"], root), 0)

    def test_relative_paths_use_slashes_on_windows(self):
        with mock.patch.object(task_ids.os, "path", ntpath), mock.patch.object(task_ids.os, "sep", "\\"):
            self.assertEqual(task_ids.rel_path("C:\\repo\\scripts\\task_ids.py", "C:\\repo"), "scripts/task_ids.py")

    def test_the_repository_comments_pass(self):
        self.assertEqual(task_ids.check(), [])


if __name__ == "__main__":
    unittest.main()
