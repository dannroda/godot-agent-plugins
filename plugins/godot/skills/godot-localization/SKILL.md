---
name: "godot-localization"
description: "Use when translating a Godot 4 game or preparing it for translation: CSV or PO/gettext files, tr() and tr_n() plurals, automatic translation of Control text and when it gets in the way, switching language at runtime, saving the player's choice, fonts with fallbacks for other scripts, right-to-left layouts, text that grows and breaks the UI, pseudolocalization, and per-language images and audio."
---

# Localizing a Godot 4 game

Translation is cheap to plan for and expensive to retrofit: every string glued together in code, every label sized to its English text and every font without the needed glyphs has to be found later. Checked on Godot 4.7.2 with a headless project.

Related: `godot-ui-control` for containers that let text grow, `save-systems` for storing the language choice.

## 1. Pick a format

| | CSV | PO (gettext) |
|---|---|---|
| Key | An id (`MENU_QUIT`) | The English text itself |
| Good for | Small games, a spreadsheet the translators share | Many languages, translators with PO tools (Poedit, Weblate), context and comments |
| Plurals | A `?plural` column (below) | Native |
| From the code | You list the keys yourself | Project Settings → Localization → POT Generation collects the strings from scenes and scripts |

CSV, UTF-8, first column the keys, one column per locale:

```csv
keys,?plural,en,es
MENU_QUIT,,Quit,Salir
GREETING,,"Hello, %s!","¡Hola, %s!"
APPLES,APPLES_PL,%d apple,%d manzana
,,%d apples,%d manzanas
```

Godot imports it into one `.translation` file per locale (`text.es.translation` beside `text.csv`). Add those files in Project Settings → Localization → Translations (`internationalization/locale/translations`); importing alone doesn't load them. For PO, add the `.po` files there directly.

## 2. Write strings that translate

| Don't | Do |
|---|---|
| `tr("You have ") + str(n) + tr(" coins")` | One key with a placeholder: `tr("COINS_LEFT") % n`, or named ones: `tr("HIT").format({"who": a, "dmg": d})`. Word order differs between languages. |
| `"%d coin" + ("s" if n != 1 else "")` | `tr_n("COIN", "COIN_PL", n) % n`. Some languages have three or more plural forms. |
| The same English word with two meanings in one key (`"Open"` the door, `"Open"` the status) | Two keys, or the `context` argument: `tr("Open", "door")` |
| Text baked into images | A text node over the image, or a per-language image (section 6) |
| Uppercasing in code (`text.to_upper()`) | Uppercase in the translation, or the `uppercase` property of the Label; case rules differ by language |

`tr()` is a method of `Object`, so it works in any node, `Resource`, or `RefCounted` script. In a static function (no `Object` `self`), call `TranslationServer.translate("KEY")`.

## 3. Automatic translation

A `Control` with `auto_translate_mode` on (the default, inherited from the parent) translates its own `text`, `tooltip_text` and similar properties: set `label.text = "MENU_QUIT"` and it shows "Salir" in Spanish, and changes again when the locale does.

- Text you build with `tr()` in code doesn't update when the language changes. Rebuild it on the notification:

```gdscript
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_text()
```

- For text that must never be translated (player names, numbers, chat), set `auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED` on that node, so a name that happens to equal a key isn't replaced.
- In an editor plugin, use `atr()`/`atr_n()` so the text follows the node's own mode.

## 4. Switching and saving the language

```gdscript
func _ready() -> void:
	var saved: String = settings.get_value("game", "locale", "")
	TranslationServer.set_locale(saved if not saved.is_empty() else OS.get_locale_language())


func set_language(locale: String) -> void:
	TranslationServer.set_locale(locale)
	settings.set_value("game", "locale", locale)
	settings.save(SETTINGS_PATH)
```

- `OS.get_locale_language()` gives the system language (`"es"`). A locale with a region (`es_AR`) falls back to `es` when there's no `es_AR` translation, then to `internationalization/locale/fallback` (default `en`).
- List the choices from `TranslationServer.get_loaded_locales()`, and show each language in its own name ("Español", not "Spanish").
- To test a language without changing the system, set `internationalization/locale/test` in Project Settings. Clear it before shipping.

## 5. Fonts, scripts and direction

- The default font covers Latin, Greek and Cyrillic. For Chinese, Japanese, Korean, Arabic, Hebrew, Thai or Devanagari, add fonts that have those glyphs as **fallbacks** of the theme font (`Font.fallbacks`, or the Fallbacks list in the font's inspector), so mixed text works. Don't count on system fonts in exported games; ship the font.
- Set `internationalization/locale/include_text_server_data` to `true` when shipping Thai, Chinese, Japanese, Khmer, Lao or Burmese: their line breaking needs data that is left out of exports by default.
- Right-to-left (Arabic, Hebrew): set `layout_direction` on the root `Control` of each screen to Locale (or inherit it), and build the UI with containers so it mirrors. To test it in any language, turn on `internationalization/rendering/force_right_to_left_layout_direction`.

## 6. Text that doesn't fit, and per-language assets

- German and Finnish run 30–40% longer than English; Chinese is shorter and taller. Build menus from containers, give buttons a minimum size instead of a fixed one, and set `autowrap_mode` or `text_overrun_behavior` on labels that can't grow.
- **Pseudolocalization** finds these before translators do: turn on `internationalization/pseudolocalization/use_pseudolocalization`, set `expansion_ratio` to about `0.3`, and turn on `double_vowels`. Untranslated strings stand out, and longer text shows which layouts break. Run every screen with it on.
- Per-language images, voice lines or fonts: Project Settings → Localization → Remaps (`internationalization/locale/translation_remaps`) loads `title_es.png` instead of `title.png` when the locale is Spanish, with no code.

## Checklist before sending text to translators

- [ ] Every string the player sees comes from a key or goes through `tr()`; none is glued from pieces.
- [ ] Every count uses `tr_n()`.
- [ ] Each key has a comment or context for the translator: where it appears, the maximum length, what each placeholder is.
- [ ] Every screen tested with pseudolocalization on and with right-to-left forced.
- [ ] The language choice is saved and applied before the first screen draws.
