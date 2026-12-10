# Bar Manager for Omarchy

Named workspaces for the Omarchy bar, and one pane to manage the whole bar.

![Bar Manager](preview.png)

## What it does

**Workspaces on the bar**
- Give each workspace a name ("Email", "Code", "Music") instead of a number.
- Optionally show the number beside the name ("3 Chrome") while you learn
  which Super + number goes where.
- Long names are shortened with "…"; hover to see the full name.
- If the names don't fit, the row stops before the clock and ‹ › arrows let
  you slide along it. The workspace you're on always stays in view.
- The workspace you're on sits on a tinted box, so it's easy to spot on any
  theme.

**Bar Manager pane** (right-click any workspace)
- **Workspaces:** name all ten, show or hide numbers, choose how many are
  always shown and how long a name can get.
- **Bar:** every widget on the bar by section, with arrows to reorder and ✕ to
  remove. Every widget that isn't on the bar, with **Add** to bring it back.
- **Undo** any change to the bar, including dragging a widget off it.
- **Lock the bar layout**: anything dragged off or moved is put straight back.
- **Keep workspaces on the bar**: the workspaces widget can't be dragged off by
  accident, since it's also the way into this pane.

## Install

    omarchy plugin add https://github.com/keithven/omarchy-bar-manager.git --enable

It takes the place of Omarchy's built-in Workspaces widget on the bar. Remove
it and the built-in one comes back:

    omarchy plugin remove io.github.keithven.bar-manager

## Dependencies

None beyond Omarchy itself. The plugin uses `jq` and Omarchy's own `omarchy`
and `omarchy-shell` commands, which every Omarchy install has. Tested on
Omarchy with the Quickshell-based shell (the "Quattro" shell).

## Open the pane

- Right-click any workspace on the bar.
- Or bind a key in `~/.config/hypr/bindings.lua`:

      o.bind("SUPER + ALT + B", "Bar Manager", { panel = "io.github.keithven.bar-manager" })

- Or add it to the Omarchy menu in
  `~/.config/omarchy/extensions/omarchy-menu.jsonc`:

      "barmanager": {"icon":"󰕮","label":"Bar Manager","action":"omarchy-shell shell summon io.github.keithven.bar-manager"}

A key or menu entry is handy if you turn off "Keep workspaces on the bar" and
then drag them off.

## Settings files

Everything is set from the pane. The files live in `~/.config/omarchy/bar-manager/`:

- `workspaces.json`: names by key (`"1"` … `"9"`, `"0"` for the tenth), plus
  `numbers` (true/false), `show` (5–10), `maxName` (characters), and
  `maxWidth` (share of the bar, used only if the clock can't be found).
  Those top-level names are the first screen's. With more than one monitor,
  each other screen's names go under `"screens"`, keyed by the block Omarchy
  gives that monitor (`"1"` for its 11–20): `"screens": { "1": { "1": "Mail" } }`.
- `settings.json`: `locked` and `keepWorkspaces`.

## What it changes on your system

Nothing until you use it, apart from one entry: on first start the plugin adds
itself to the `plugins` list in `~/.config/omarchy/shell.json`, so its pane
stays loaded if the widget is ever off the bar. Removing the plugin with
`omarchy plugin remove` takes that entry out again and brings back Omarchy's
built-in Workspaces widget. Your workspace names and settings stay in
`~/.config/omarchy/bar-manager/`; delete that folder too for a clean removal.

## How it changes the bar

Layout changes are written to `~/.config/omarchy/shell.json` the same way
`omarchy bar` does it (an atomic write, then the shell reloads its config).
Adding a widget uses `omarchy bar put` or `omarchy plugin enable`. The plugin
also lists itself in `shell.json`'s `plugins` list, so its pane stays loaded
while the widget is off the bar.

Undo history is kept in memory and clears when the shell restarts.

## License

MIT
