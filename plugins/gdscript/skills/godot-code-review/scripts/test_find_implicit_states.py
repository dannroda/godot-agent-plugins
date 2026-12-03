#!/usr/bin/env python3
"""Tests for find_implicit_states.py. Run: python3 test_find_implicit_states.py"""

import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import find_implicit_states  # noqa: E402


def rules_of(source):
    return [rule for _, rule, _ in find_implicit_states.check_text(source)]


IMPLICIT = '''extends CharacterBody2D

var is_dashing := false
var is_attacking := false
@export var is_stunned: bool = false
var state := "idle"


func attack() -> void:
	if is_stunned or is_dashing:
		return
	is_attacking = true
	is_dashing = false


func _on_hit() -> void:
	is_attacking = false
	is_dashing = false
	is_stunned = true


func _physics_process(delta: float) -> void:
	if is_stunned or is_dashing:
		return
	if $Anim.current_animation == "hurt":
		return
	if $DashTimer.is_stopped():
		is_dashing = false
	if state == "jump":
		pass
'''

STATE_MACHINE = '''extends CharacterBody2D

enum State { IDLE, DASH, ATTACK, STUNNED }

var state := State.IDLE
var is_on_ladder := false
var can_double_jump := true


func set_state(next: State) -> void:
	state = next


func _physics_process(delta: float) -> void:
	match state:
		State.DASH:
			if is_on_ladder and can_double_jump:
				pass
'''


class FindImplicitStatesTest(unittest.TestCase):
    def test_flags_every_rule(self):
        rules = rules_of(IMPLICIT)
        self.assertEqual(rules.count("flag-cluster"), 1)  # is_attacking + is_dashing in attack() and _on_hit()
        self.assertEqual(rules.count("flag-guard"), 1)    # is_dashing + is_stunned, twice
        self.assertEqual(rules.count("mode-from-data"), 2)
        self.assertEqual(rules.count("string-state"), 1)

    def test_enum_state_machine_is_clean(self):
        self.assertEqual(rules_of(STATE_MACHINE), [])

    def test_defaults_in_ready_are_not_a_cluster(self):
        source = IMPLICIT.replace("func _on_hit() -> void:", "func _ready() -> void:")
        self.assertNotIn("flag-cluster", rules_of(source))

    def test_two_flags_stay_a_bool(self):
        source = "var a := false\nvar b := false\n\nfunc f() -> void:\n\ta = true\n\tb = true\n\nfunc g() -> void:\n\ta = false\n\tb = false\n"
        self.assertEqual(rules_of(source), [])

    def test_comparisons_are_not_assignments(self):
        source = IMPLICIT.replace("\tis_attacking = true\n\tis_dashing = false\n", "\tprint(is_attacking == is_dashing)\n")
        self.assertNotIn("flag-cluster", rules_of(source))

    def test_nostate_keeps_a_line(self):
        source = IMPLICIT.replace('if state == "jump":', 'if state == "jump":  # nostate')
        self.assertNotIn("string-state", rules_of(source))

    def test_main_skips_addons_and_exits_1(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "addons").mkdir()
            (Path(tmp) / "addons" / "x.gd").write_text(IMPLICIT)
            (Path(tmp) / "test_player.gd").write_text(IMPLICIT)
            self.assertEqual(find_implicit_states.main([tmp]), 0)
            (Path(tmp) / "player.gd").write_text(IMPLICIT)
            self.assertEqual(find_implicit_states.main([tmp]), 1)


if __name__ == "__main__":
    unittest.main()
