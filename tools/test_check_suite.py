import sys
import tempfile
import unittest
from pathlib import Path

from check_suite import Check, run_check


class CheckSuiteTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.project = Path(tmp.name)
        (self.project / "artifacts").mkdir()

    def run_fixture(self, code, reports=("receipt",), marker=""):
        run_check(Check("fixture", (sys.executable, "-c", code), reports, marker), self.project)

    def test_success_requires_new_report(self):
        self.run_fixture("""open('artifacts/receipt.json', 'w').write('{"passed":true}')""")
        with self.assertRaisesRegex(ValueError, "missing or invalid report"):
            self.run_fixture("pass")  # Exit zero and stale passing result are insufficient.

    def test_nested_pass_is_not_the_verdict(self):
        with self.assertRaisesRegex(ValueError, "top-level passed: true"):
            self.run_fixture("""open('artifacts/receipt.json', 'w').write('{"sub":{"passed":true},"passed":false}')""")

    def test_marker_only_check_rejects_engine_error(self):
        self.run_fixture("print('OK')", reports=(), marker="OK")
        with self.assertRaisesRegex(ValueError, "missing 'OK'"):
            self.run_fixture("pass", reports=(), marker="OK")
        with self.assertRaisesRegex(ValueError, "engine reported"):
            self.run_fixture("print('OK\\nSCRIPT ERROR: failed')", reports=(), marker="OK")

    def test_all_declared_receipts_must_exist(self):
        with self.assertRaisesRegex(ValueError, "missing or invalid report"):
            self.run_fixture("""open('artifacts/receipt.json', 'w').write('{"passed":true}')""",
                             reports=("receipt", "missing"))

    def test_process_failure_keeps_the_output(self):
        with self.assertRaisesRegex(RuntimeError, "status 2"):
            self.run_fixture("print('details'); raise SystemExit(2)")
        self.assertEqual((self.project / "artifacts/fixture.log").read_text(), "details\n")


if __name__ == "__main__":
    unittest.main()
