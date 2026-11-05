"""Actual Windows jobs with newly created Python fixtures only; never SDK/game."""
import ctypes
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import owned_sdk_job as job

HERE = Path(__file__).resolve().parent
PYTHON = Path(sys.executable).resolve()
PYTHON_SHA = hashlib.sha256(PYTHON.read_bytes()).hexdigest()

class OwnedJobTests(unittest.TestCase):
    def setUp(self):
        # Preserve exact fixture output; no recursive deletion or target paths.
        self.folder = Path(tempfile.mkdtemp(prefix='owned-job-fixture-', dir=HERE))

    def run_job(self, code, deadline=2):
        script = self.folder / 'root.py'
        script.write_text(code, encoding='utf-8')
        return job.run_owned([str(PYTHON), '-I', str(script)], self.folder,
                             self.folder / 'stdout.log', self.folder / 'job.json', deadline, PYTHON_SHA)

    def test_exact_x64_ABI_and_successful_owned_tree(self):
        self.assertEqual(ctypes.sizeof(job.STARTUP), 104)
        self.assertEqual(ctypes.sizeof(job.STARTUPEX), 112)
        self.assertEqual(ctypes.sizeof(job.EXTENDEDLIMIT), 144)
        result = self.run_job("import pathlib,subprocess,sys\nsubprocess.run([sys.executable,'-I','-c',\"import pathlib; pathlib.Path('child.txt').write_text('ok')\"],check=True)\nprint('owned ok')\n")
        self.assertEqual(result['state'], 'owned_job_completed')
        self.assertEqual(result['exit_code'], 0)
        self.assertEqual(result['job_active_on_completion'], 0)
        self.assertTrue(result['assigned_before_resume'])
        self.assertEqual((self.folder / 'child.txt').read_text(), 'ok')
        self.assertIn('owned ok', (self.folder / 'stdout.log').read_text())

    def test_deadline_kills_only_our_root_and_descendant(self):
        outside = self.folder / 'outside.py'
        outside.write_text("import pathlib,time;time.sleep(.8);pathlib.Path('outside-alive.txt').write_text('ok')", encoding='utf-8')
        external_fixture = subprocess.Popen([str(PYTHON), '-I', str(outside)], cwd=self.folder,
                                            creationflags=subprocess.CREATE_NO_WINDOW)
        result = self.run_job("import subprocess,sys,time\nsubprocess.Popen([sys.executable,'-I','-c',\"import pathlib,time;time.sleep(.7);pathlib.Path('must-not-exist.txt').write_text('leak')\"])\ntime.sleep(10)\n", .3)
        self.assertEqual(result['state'], 'deadline_failed_owned_job_terminated')
        self.assertTrue(result['timed_out'])
        self.assertGreaterEqual(result['job_active_on_completion'], 1)
        self.assertEqual(result['external_processes_opened_or_terminated'], 0)
        self.assertEqual(external_fixture.wait(timeout=3), 0)
        self.assertTrue((self.folder / 'outside-alive.txt').exists())
        self.assertFalse((self.folder / 'must-not-exist.txt').exists())

    def test_root_exit_zero_is_not_success_with_living_descendant(self):
        result = self.run_job("import subprocess,sys\nsubprocess.Popen([sys.executable,'-I','-c',\"import time;time.sleep(10)\"])\n", .4)
        self.assertEqual(result['exit_code'], 0)
        self.assertTrue(result['timed_out'])
        self.assertEqual(result['state'], 'deadline_failed_owned_job_terminated')

    def test_hash_drift_rejects_before_process_creation(self):
        script = self.folder / 'root.py'
        script.write_text("from pathlib import Path;Path('must-not-exist.txt').touch()", encoding='utf-8')
        with self.assertRaisesRegex(RuntimeError, 'Executable hash drift'):
            job.run_owned([str(PYTHON), '-I', str(script)], self.folder,
                          self.folder / 'stdout.log', self.folder / 'job.json', 2, '0' * 64)
        result = json.loads((self.folder / 'job.json').read_text())
        self.assertFalse(result['root_created_suspended'])
        self.assertFalse((self.folder / 'must-not-exist.txt').exists())

    def test_unbounded_deadline_rejected_without_receipt(self):
        with self.assertRaises(ValueError):
            job.run_owned([str(PYTHON)], self.folder, self.folder / 'stdout.log',
                          self.folder / 'job.json', float('inf'), PYTHON_SHA)
        self.assertFalse((self.folder / 'job.json').exists())

    def test_assignment_failure_never_resumes_new_root(self):
        with patch.object(job, 'assign_job', return_value=False):
            with self.assertRaises(OSError):
                self.run_job("from pathlib import Path;Path('must-not-exist.txt').touch()")
        result = json.loads((self.folder / 'job.json').read_text())
        self.assertTrue(result['root_created_suspended'])
        self.assertFalse(result['assigned_before_resume'])
        time.sleep(.1)
        self.assertFalse((self.folder / 'must-not-exist.txt').exists())

if __name__ == '__main__':
    unittest.main(verbosity=2)
