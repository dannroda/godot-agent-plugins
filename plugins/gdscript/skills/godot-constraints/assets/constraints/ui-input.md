# UI, input and scene flow

## Layout and styling

1. **Forbidden:** positioning or sizing UI from code in pixels, or fixed offsets outside containers.
   - *Instead:* containers, anchors, `size_flags` and `custom_minimum_size`.
   - *Why:* fixed layouts clip or overlap on other aspect ratios, and break when text changes length (translation, font size).
2. **Forbidden:** the same `theme_override_*` repeated across many nodes.
   - *Instead:* a shared `Theme` on the UI root, with `theme_type_variation` for variants.
   - *Why:* one style change then means editing every node, and every `.tscn` in the diff.
3. **Forbidden:** decorative `Control` nodes (backgrounds, icons, overlays) left with the default `mouse_filter` of Stop.
   - *Instead:* `MOUSE_FILTER_IGNORE` on decoration, `MOUSE_FILTER_PASS` on wrappers that shouldn't block.
   - *Why:* an invisible layer eats the clicks meant for the button under it.
4. **Forbidden:** player-facing text written in code, or sentences glued together from pieces.
   - *Instead:* translation keys with placeholders: `tr("COINS_LEFT") % n`, `tr_n()` for counts (`godot-localization`).
   - *Why:* word order and plurals differ between languages.

## Input

5. **Forbidden:** gameplay reading keys or buttons directly (`KEY_SPACE`, `MOUSE_BUTTON_LEFT`).
   - *Instead:* named actions in the Input Map: `Input.is_action_pressed(&"jump")`, `event.is_action_pressed(&"jump")`.
   - *Why:* no gamepad, no remapping, and no way to change controls without code.
6. **Forbidden:** gameplay input in `_input()`, where the UI hasn't had a chance to take the event.
   - *Instead:* gameplay in `_unhandled_input()`; a UI that consumes an event calls `get_viewport().set_input_as_handled()`.
   - *Why:* otherwise clicking a button or typing in a `LineEdit` also fires the gameplay action.
7. **Forbidden:** menus that only work with a mouse.
   - *Instead:* `focus_mode` on controls, `focus_neighbor_*` where the automatic order is wrong, and `grab_focus()` on the first control when a menu or dialog opens.
   - *Why:* keyboard and gamepad players get stuck, and adding focus later means touching every screen.

## Scene changes and pausing

8. **Forbidden:** changing the tree (`add_child()`, `reparent()`, changing scene) inside a physics callback, or from another node's `_ready()`.
   - *Instead:* defer it: `add_child.call_deferred(node)`, `get_tree().change_scene_to_packed.call_deferred(scene)`.
   - *Why:* the tree is locked during those calls; the change errors or runs in the wrong order.
9. **Forbidden:** pausing with your own `is_paused` flag checked in each script.
   - *Instead:* `get_tree().paused = true`, with `process_mode` set per branch (Pausable, When Paused, Always).
   - *Why:* a flag doesn't stop physics, timers, animations or tweens.

## Verification

- **Reflow:** run the game at a narrow window, at 16:9 and at ultrawide; nothing is clipped, overlapped or off screen.
- **Input isolation:** clicking buttons and typing in text fields triggers no gameplay action.
- **Focus:** every menu and dialog can be opened, used and closed with only a keyboard, and with only a gamepad.
- **Pause:** with `get_tree().paused = true`, gameplay, timers and animations stop and the pause menu still responds.
- **Text:** with pseudolocalization on (`godot-localization`), no label overflows and no untranslated string is left.
