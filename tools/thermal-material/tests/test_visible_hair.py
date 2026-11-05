"""CPU/source regression for a source-only hair-shell candidate; not GPU QA."""
import importlib.util
import math
from pathlib import Path
import random
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = ROOT.parents[1]
BEFORE = WORKSPACE / 'build/rc3-thermal-coverage/hair-before'


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


ref = module('hair_candidate_numeric', ROOT / 'numeric_reference.py')
old = module('hair_before_numeric', BEFORE / 'numeric_reference.py')


class VisibleHair(unittest.TestCase):
    def test_positive_bounded_tagged_visible_hair_is_warm_without_changing_temperature(self):
        for mode in (3, 4, 5, 6, 7, 8, 9, 11, 13, 14):
            for gap in (1, 3, 10, 30):
                with self.subTest(mode=mode, gap=gap):
                    arguments = dict(scene_depth=1000, custom_depth=1000+gap, model=7, mode=mode)
                    self.assertEqual(old.composite(**arguments)[1], 'world')
                    self.assertEqual(ref.composite(**arguments)[1], 'target')
                    self.assertEqual(ref.composite(**arguments)[0],
                                     old.composite(**{**arguments, 'custom_depth': 1000})[0])

    def test_hair_shell_has_a_float32_thirty_centimeter_inclusive_boundary(self):
        self.assertEqual(ref.composite(scene_depth=1000, custom_depth=1030, model=7)[1], 'target')
        self.assertEqual(ref.composite(scene_depth=1000, custom_depth=ref.next_f32(1030), model=7)[1], 'world')
        for gap in (31, 100, 10000, -1, -30):
            self.assertEqual(ref.composite(scene_depth=1000, custom_depth=1000+gap, model=7)[1], 'world')

    def test_unrecognized_nonhair_wrong_tags_and_bad_inputs_keep_original_occlusion(self):
        for model in list(range(14))+[6.99, 7.01, float('nan'), float('inf'), -float('inf')]:
            for tag in (0, 240, 241, 242, 243, 244, 245, 241.25, float('nan')):
                if model == 7 and tag == 241:
                    continue
                arguments = dict(scene_depth=1000, custom_depth=1010, custom_stencil=tag, model=model)
                self.assertEqual(ref.composite(**arguments), old.composite(**arguments))
        for bad in (0, -1, float('nan'), float('inf'), -float('inf')):
            for name in ('scene_depth', 'custom_depth'):
                arguments = dict(model=7, **{name: bad})
                self.assertEqual(ref.composite(**arguments), old.composite(**arguments))
        self.assertEqual(ref.composite(model=7, custom_depth=1010, stencil_id=242)[1], 'world')

    def test_wall_foliage_cloth_eye_and_all_other_models_are_identical_to_before(self):
        random_values = random.Random(20261024)
        for model in (0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, -1, float('nan')):
            for _ in range(120):
                depth = random_values.uniform(1, 30000)
                arguments = dict(model=model, scene_depth=depth,
                    custom_depth=depth+random_values.uniform(-50, 50),
                    mode=random_values.choice((3, 4, 5, 6, 7, 8, 9, 11, 13, 14)),
                    custom_stencil=random_values.choice((0, 241, 242, 243, 244)),
                    scene=tuple(random_values.random() for _ in range(3)))
                self.assertEqual(ref.composite(**arguments), old.composite(**arguments))

    def test_diagnostic_and_existing_strict_depth_expression_remain_byte_identical(self):
        source = ref.SOURCE.read_text()
        before = old.SOURCE.read_text()
        strict = 'float toleranceCm = .25 + max(SceneDepth.r, CustomDepth.r) * .00001;\nbool visible = SceneDepth.r > 0 && CustomDepth.r > 0\n    && abs(CustomDepth.r - SceneDepth.r) <= toleranceCm;'
        self.assertIn(strict, source)
        self.assertIn(strict, before)
        start = '// Temporary mode15 measures'
        end = 'if (!stencil || !visible) return world;'
        diagnostic = before[before.index(start):before.index(end)]
        self.assertIn(diagnostic, source)
        for gap in (-100, -30, -1, 0, 1, 30, 100):
            for model in (1, 7, 8):
                args = dict(mode=15, model=model, custom_depth=1000+gap)
                self.assertEqual(ref.composite(**args), old.composite(**args))


if __name__ == '__main__':
    unittest.main()
