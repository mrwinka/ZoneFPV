"""Inject Slate/quit boundaries into unchanged host definitions; never run SDK."""
import ast
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import time
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "full_editor_gc_tick_host.py"


class Generator:
    def __init__(self, actions=(), close_error=False):
        self.actions = iter(actions)
        self.close_error = close_error
        self.closes = self.nexts = 0
    def __next__(self):
        self.nexts += 1
        action = next(self.actions)
        return action()
    def close(self):
        self.closes += 1
        if self.close_error:
            raise RuntimeError("injected generator close failure")


class HostTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name).resolve()
        self.calls = []
        self.unregister_error = False
        def register(callback):
            self.calls.append("register"); return "mock-handle"
        def unregister(handle):
            self.assertEqual(handle, "mock-handle")
            self.calls.append("unregister")
            if self.unregister_error: raise RuntimeError("injected unregister failure")
        self.api = SimpleNamespace(register_slate_post_tick_callback=register,
            unregister_slate_post_tick_callback=unregister,
            SystemLibrary=SimpleNamespace(quit_editor=lambda:self.calls.append("quit")))
        self.modules = patch.dict(sys.modules, {"unreal":self.api}); self.modules.start()
        tree = ast.parse(SOURCE.read_text(encoding="utf-8"), filename=str(SOURCE))
        # Run exact imports/definitions/constants, but omit standalone start().
        self.assertIsInstance(tree.body[-1], ast.Try)
        self.entry = tree.body[-1]
        tree.body = tree.body[:-1]
        self.module = ModuleType("sdk_tick_host_fixture")
        self.module.__file__ = str(SOURCE)
        exec(compile(tree,str(SOURCE),"exec"),self.module.__dict__)
        self.module.ROOT = self.root
        self.module.HOST_STATUS = self.root / "Saved/thermal-holder-gc-host.json"
        self.module._started = time.monotonic()
        self.module._handle = "mock-handle"
        self.generator = Generator(); self.module._generator = self.generator
        self.receipt = self.root / "Saved/thermal-holder-gc-probe.json"

    def tearDown(self):
        if self.module._generator is not None:self.module._generator.close_error=False;self.module._generator.close()
        self.modules.stop();self.temp.cleanup()

    def write_probe(self, state="sdk_gc_probe_pending_editor_ticks", token="new-token", source_hash=None):
        value={"schema":1,"state":state,"token":token,
               "probe_script_sha256":source_hash or self.module.PROBE_HASH}
        self.receipt.parent.mkdir(parents=True,exist_ok=True)
        self.receipt.write_text(json.dumps(value),encoding="utf-8")

    def status(self):
        return json.loads(self.module.HOST_STATUS.read_text())

    def assert_cleanup_finished(self, state):
        self.assertTrue(self.module._finished)
        self.assertIsNone(self.module._handle);self.assertIsNone(self.module._generator)
        self.assertEqual(self.calls.count("unregister"),1)
        self.assertEqual(self.generator.closes,1)
        self.assertEqual(self.calls.count("quit"),1)
        self.assertEqual(self.status()["state"],state)

    def test_unregister_failure_still_closes_generator_saves_and_quits(self):
        self.unregister_error=True
        self.module.finish("fixture_completed")
        self.assert_cleanup_finished("host_cleanup_failed")
        self.assertIn("unregister:",self.status()["cleanup_errors"][0])

    def test_close_failure_still_unregisters_saves_and_quits(self):
        self.generator.close_error=True
        self.module.finish("fixture_completed")
        self.assert_cleanup_finished("host_cleanup_failed")
        self.assertIn("close:",self.status()["cleanup_errors"][0])

    def test_save_failure_still_quits_and_finish_is_idempotent(self):
        with patch.object(self.module,"save",side_effect=OSError("injected disk failure")):
            with self.assertRaises(OSError):self.module.finish("fixture_completed")
        self.module.finish("must_not_retry_cleanup")
        self.module.tick(.016)
        self.assertEqual(self.calls,["unregister","quit"])
        self.assertEqual(self.generator.closes,1)
        self.assertEqual(self.module._state["ticks"],0)

    def test_repeated_finish_and_late_tick_cannot_run_or_quit_twice(self):
        self.module.finish("fixture_completed")
        self.module.finish("second_finish")
        self.module.tick(.016)
        self.assert_cleanup_finished("fixture_completed")
        self.assertEqual(self.generator.nexts,0)

    def test_deadline_before_first_next_does_not_attach_old_success_receipt(self):
        self.write_probe("sdk_gc_probe_passed_editor_reference_controls","old-token")
        before=self.receipt.read_bytes()
        self.module._initial_probe_hash=hashlib.sha256(before).hexdigest()
        self.module._started=time.monotonic()-31
        self.module.tick(.016)
        self.assert_cleanup_finished("inconclusive_host_tick_deadline")
        result=self.status()
        self.assertEqual(result["ticks"],1);self.assertEqual(result["next_calls"],0)
        self.assertFalse(result["probe_receipt_fresh"])
        self.assertNotIn("probe_state",result);self.assertNotIn("probe_token",result)
        self.assertEqual(self.receipt.read_bytes(),before)

    def test_unchanged_old_receipt_is_not_fresh_even_after_next_call(self):
        self.write_probe("sdk_gc_probe_passed_editor_reference_controls","old-token")
        self.module._initial_probe_hash=hashlib.sha256(self.receipt.read_bytes()).hexdigest()
        self.module._state["next_calls"]=1
        self.module.finish("fixture_completed")
        self.assertFalse(self.status()["probe_receipt_fresh"])
        self.assertNotIn("probe_state",self.status())

    def test_callback_progress_binds_new_token_and_requires_control_receipt(self):
        def pending():self.write_probe();return None
        def completed():
            self.write_probe("sdk_gc_probe_passed_editor_reference_controls")
            raise StopIteration
        self.generator=Generator([pending,completed]);self.module._generator=self.generator
        self.module.tick(.016);self.module.tick(.016)
        self.assert_cleanup_finished("probe_generator_completed_requires_control_receipt")
        result=self.status()
        self.assertEqual((result["ticks"],result["next_calls"]),(2,2))
        self.assertTrue(result["probe_receipt_fresh"])
        self.assertEqual(result["probe_token"],"new-token")
        self.assertEqual(result["probe_state"],"sdk_gc_probe_passed_editor_reference_controls")
        self.assertFalse(result["runtime_gc_retention_verified"])

    def test_token_change_between_ticks_is_host_failure_not_current_receipt(self):
        def first():self.write_probe();return None
        def second():self.write_probe(token="changed-token");return None
        self.generator=Generator([first,second]);self.module._generator=self.generator
        self.module.tick(.016);self.module.tick(.016)
        self.assert_cleanup_finished("host_failed")
        self.assertFalse(self.status()["probe_receipt_fresh"])
        self.assertIn("token changed",self.status()["error"])

    def test_source_hash_change_between_ticks_is_host_failure(self):
        def action():self.write_probe(source_hash="0"*64);return None
        self.generator=Generator([action]);self.module._generator=self.generator
        self.module.tick(.016)
        self.assert_cleanup_finished("host_failed")
        self.assertFalse(self.status()["probe_receipt_fresh"])

    def test_malformed_receipt_cannot_prevent_cleanup_and_quit(self):
        self.receipt.parent.mkdir(parents=True);self.receipt.write_text("broken json")
        self.module.finish("fixture_completed")
        self.assert_cleanup_finished("host_cleanup_failed")
        self.assertIn("receipt:",self.status()["cleanup_errors"][0])

    def test_reentrant_tick_does_not_advance_generator_twice(self):
        def action():
            self.module.tick(.016)
            self.write_probe()
            return None
        self.generator=Generator([action]);self.module._generator=self.generator
        self.module.tick(.016)
        self.assertEqual((self.generator.nexts,self.module._state["ticks"]),(1,1))
        self.module.finish("fixture_completed")
        self.assert_cleanup_finished("fixture_completed")

    def test_unexpected_yield_fails_without_reinterpreting_as_task(self):
        self.generator=Generator([lambda:"unexpected"]);self.module._generator=self.generator
        self.module.tick(.016)
        self.assert_cleanup_finished("host_failed")
        self.assertIn("Unexpected probe yield",self.status()["error"])

    def test_tick_limit_prevents_extra_next_call(self):
        self.module._state["ticks"]=40
        self.module.tick(.016)
        self.assert_cleanup_finished("inconclusive_host_tick_deadline")
        self.assertEqual(self.generator.nexts,0)

    def test_setup_save_failure_after_registration_uses_actual_entry_cleanup(self):
        self.module._handle=None;self.module._generator=None
        original_save=self.module.save
        saves=[]
        def save():
            saves.append(True)
            if len(saves)==1:raise OSError("injected first setup save failure")
            original_save()
        entry=ast.Module(body=[self.entry],type_ignores=[])
        with patch.object(self.module,"save",side_effect=save):
            with self.assertRaises(OSError):
                exec(compile(entry,str(SOURCE),"exec"),self.module.__dict__)
        self.assertEqual(self.calls,["register","unregister","quit"])
        self.assertEqual(self.status()["state"],"host_setup_failed")
        self.assertTrue(self.module._finished)
        self.assertIsNone(self.module._handle);self.assertIsNone(self.module._generator)


if __name__=="__main__":unittest.main()
