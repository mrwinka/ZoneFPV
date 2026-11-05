"""Current fixed-plan admission checks only; never invokes run/SDK."""
import copy
import unittest

import run_visible_hair_author as author

class FixedPlanTests(unittest.TestCase):
    def setUp(self):
        self.plan = author.read(author.PLAN)

    def test_current_prepared_plan_is_fully_closed(self):
        author.verify(self.plan)
        self.assertFalse(author.ATTEMPT.exists())

    def test_different_command_or_deadline_cannot_dispatch(self):
        for key, value in [('command', [self.plan['command'][0], '-Command', 'exit 0']), ('deadline_seconds', 901)]:
            with self.subTest(key=key):
                changed = copy.deepcopy(self.plan); changed[key] = value
                with self.assertRaisesRegex(RuntimeError, 'command/deadline'):
                    author.verify(changed)
        self.assertFalse(author.ATTEMPT.exists())

    def test_source_pin_and_driver_drift_cannot_dispatch(self):
        changed = copy.deepcopy(self.plan); changed['pins'][0]['sha256'] = '0' * 64
        with self.assertRaisesRegex(RuntimeError, 'Frozen author input changed'):
            author.verify(changed)
        changed = copy.deepcopy(self.plan); changed['driver_sha256'] = '0' * 64
        with self.assertRaisesRegex(RuntimeError, 'lineage changed'):
            author.verify(changed)
        self.assertFalse(author.ATTEMPT.exists())

if __name__ == '__main__':
    unittest.main(verbosity=2)
