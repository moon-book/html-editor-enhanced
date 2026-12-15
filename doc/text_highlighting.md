# Automatic text highlighting (web)

Configure rules when creating the editor:

```dart
HtmlEditor(
  controller: controller,
  htmlEditorOptions: const HtmlEditorOptions(
    textHighlightRules: [
      TextHighlightRule(pattern: '[[1]]', textColor: Colors.yellow),
      TextHighlightRule(pattern: '[[2]]', textColor: Colors.red),
    ],
  ),
)
```

`backgroundColor` defaults to `Colors.white` and can be overridden per rule.
`pattern` is literal text by default. Set `isRegex: true` for a JavaScript
Unicode regex, e.g. `r'\[\[\d+\]\]'`. Set `caseSensitive: false` to ignore case.
Later rules take precedence over earlier rules when they overlap.

Highlights update after typing, paste, `setText`, undo and redo. They span inline
formatting but do not cross paragraphs or line breaks and skip non-editable
widgets. IME composition is left alone until composition ends.

Color rules use CSS Custom Highlights: DOM, caret, selection, undo history and
exported HTML remain unchanged. Colors are visual only; they are not saved by `getText()`.
Rules apply to rich text view only and are configured at initialization. Mobile
ignores them. Browsers without this API keep the editor working without automatic
highlighting and log a console warning.

Run the separate Flutter demo:

```powershell
cd example
flutter run -d chrome -t lib/text_highlight_test_main.dart
```

## ID colors and completion

Pass the screen's map and available IDs when initializing the editor:

```dart
final Map<int, Color> idColors = {
  1: Colors.yellow,
  2: Colors.red,
  20528092: Colors.blue,
};
final List<int> availableIds = [1, 2, 20528092];

HtmlEditor(
  controller: controller,
  htmlEditorOptions: HtmlEditorOptions(
    textAutocomplete: TextAutocompleteOptions(
      colors: idColors,
      onAvailableIds: () => availableIds,
      fontWeight: FontWeight.w700, // Default; can be changed, e.g. w400 or w900.
    ),
  ),
)
```

Typing `[[` opens the ID list at the caret. More digits filter by ID prefix.
Use Up/Down then Enter/Tab, or click an ID, to replace the incomplete token with
`[[id]]`. Escape closes the list. The caret stays after the completed token and
one undo restores the incomplete token. IDs are deduplicated in supplied order.

`onAvailableIds` is a `List<int> Function()` called when opening or filtering
suggestions, so adding/removing IDs in the returned list takes effect on the next
opening or keystroke without rebuilding the editor. It overrides the static `ids`
option. A popup already open updates on the next opening/filtering; there is no
polling. Empty lists are supported, including adding IDs later. Callback failures
hide suggestions and log a console warning. Changes to IDs do not delete existing
tokens or modify text, caret or undo history.

Without a callback, omit `ids` to suggest the keys of `colors`; pass `ids: []` to use only per-ID
colors without suggestions. IDs absent from `colors` still appear in the list
but keep their normal text color. The map colors tokens on load, paste and typing,
even for IDs omitted from the suggestion list, and overrides generic highlight
rules. Background defaults to white. `prefix`, `suffix`, `backgroundColor` and
`maxSuggestions` (default 20) can be configured. Colors and static IDs are configured at
initialization. Suggestions work independently of CSS Custom Highlight support.

The ID popup is confined to the editor iframe. It is never part of saved HTML.
Open `test/js/text_autocomplete_test.html` for completion regression checks.
Open `test/js/text_autocomplete_callback_test.html` for runtime list changes,
callback errors and delayed-response regression checks. The Flutter demo includes
Add ID, Remove last ID and Clear IDs buttons to test the Dart callback bridge.

## Token font weight

`TextAutocompleteOptions.fontWeight` defaults to `FontWeight.w700`. It applies to
the numeric ID inside every complete token, including IDs without a color or
omitted from suggestions. The prefix/suffix keep their surrounding formatting.
Load, typing, paste and autocomplete use the configured weight; `w400` gives IDs
normal weight even inside bold surrounding text.

Unlike color, font weight changes text layout and cannot be applied through the
[CSS Highlight properties](https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Selectors/::highlight#allowable_properties).
The editor uses editable `<span data-note-token-weight="true" style="font-weight: 700;">`
around the ID, preserving inline formatting, selection direction, caret and IME
composition. These spans are retained in `getText()` and change callbacks. Undo
and redo treat automatic styling as part of the corresponding user edit.
Generic `textHighlightRules` remain visual color rules without weight spans.

Open `test/js/text_token_font_weight_test.html` for weight, selection, paste, IME
and undo/redo regression checks.

Open `test/js/text_highlighter_test.html` in a browser to run the JavaScript
regression checks. Results are also exposed as `window.testResult`.
