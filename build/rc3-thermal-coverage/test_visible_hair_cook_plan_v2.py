"""Read-only official cook plan contracts; never invokes run or SDK."""
import ast
import copy
import json
from pathlib import Path
import unittest

import run_cook5_headless_once_v2 as cook

class CookPlanTests(unittest.TestCase):
    def setUp(self):
        self.driver, self.mod, self.old = cook.guards()
        self.plan = json.loads(cook.PLAN.read_text())

    def test_actual_current_fresh_author_runtime_and_plan_closure(self):
        cook.verify(self.driver, self.mod, self.plan)
        self.assertEqual(self.plan['deadline_seconds'], 1800)
        self.assertEqual(self.plan['expected_registry_records'], 6)
        self.assertEqual(len(self.plan['source_package_names']), 5)
        self.assertFalse(cook.ATTEMPT.exists())
        backup = json.loads((cook.HERE / 'SDK_SOURCE_BACKUP.json').read_text())
        self.assertEqual(backup['baseline_sha256'], '7b48a5e6222e0c2e51f6febeb334642f9c08afaa195fa430738af3a43111d884')
        runtime = json.loads((cook.HERE / 'LOCAL_INSTALL.json').read_text())
        self.assertEqual(runtime['state'], 'thermal_coverage_runtime_installed_unverified_in_game')

    def test_deadline_wrapper_and_command_host_drift_rejected(self):
        for key, value in [('deadline_seconds', 1801), ('job_wrapper_sha256', '0' * 64), ('cmd_sha256', '0' * 64)]:
            with self.subTest(key=key):
                changed = copy.deepcopy(self.plan); changed[key] = value
                with self.assertRaisesRegex(RuntimeError, 'owned-job/deadline/command host'):
                    cook.verify(self.driver, self.mod, changed)

    def test_command_cannot_broaden_flags_map_or_launcher(self):
        for old, new in [('-MapsToCook=/Engine/Maps/Entry', '-MapsToCook=/Game/WorldMap'),
                         ('-TargetPlatform=Win64', '-TargetPlatform=Linux')]:
            with self.subTest(old=old):
                changed = copy.deepcopy(self.plan)
                changed['command']['args'] = [new if value == old else value for value in changed['command']['args']]
                with self.assertRaisesRegex(RuntimeError, 'Official command changed|official-command host changed'):
                    cook.verify(self.driver, self.mod, changed)

    def test_unique_root_executable_drift_rejected(self):
        changed = copy.deepcopy(self.plan); changed['root_executable_sha256'] = '0' * 64
        with self.assertRaisesRegex(RuntimeError, 'PowerShell official-command host changed'):
            cook.verify(self.driver, self.mod, changed)

    def test_source_package_or_pinned_input_drift_rejected(self):
        changed = copy.deepcopy(self.plan); changed['source_package_names'].pop()
        with self.assertRaisesRegex(RuntimeError, 'source/driver contract'):
            cook.verify(self.driver, self.mod, changed)
        changed = copy.deepcopy(self.plan); changed['pins'][-1]['sha256'] = '0' * 64
        with self.assertRaisesRegex(RuntimeError, 'Frozen visible-hair input changed'):
            cook.verify(self.driver, self.mod, changed)

    def test_all_new_pipeline_sources_parse_without_execution(self):
        for name in ('run_cook5_headless_once_v2.py', 'inspect_cook5_headless_v2.py', 'verify_cook5_headless_registry_v2.py',
                     'derive_cook5_headless_package_v2.py', 'owned_sdk_job.py'):
            with self.subTest(name=name):
                ast.parse((cook.HERE / name).read_text())

if __name__ == '__main__':
    unittest.main(verbosity=2)
