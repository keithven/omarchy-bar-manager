# Changelog

## 1.1.0

- Dual monitor support: each screen now has its own workspace names. The
  first screen keeps the existing names (top-level keys in
  `workspaces.json`); other screens' names live under
  `"screens": { "<block>": { "1": "Mail", ... } }`, where the block is the
  one Omarchy assigns that monitor. Right-clicking a workspace opens the
  names for that screen, and the Workspaces tab has a Left/Right switch.

## 1.0.3

- The lock no longer blocks widget settings. Widgets such as the clock save
  their settings (the clock's format, pinned tray icons) in their bar entry;
  the lock used to treat that as a layout change and put it back, so
  right-clicking the clock did nothing while locked. The lock, undo and
  history now look only at where widgets sit, and putting the bar back keeps
  each widget's current settings.

## 1.0.2

- Layout writes can no longer overwrite a change made elsewhere. Each write
  carries the layout it was made from, and `bar-layout set` writes nothing
  (exit 3) if `shell.json` no longer matches it; the check runs inside the
  same atomic write. The pane then shows the bar as it is and says so.
- Quick clicks in the Bar tab now build on each other instead of the second
  replacing the first.

## 1.0.1

- Switching the plugin off with `omarchy plugin disable` now sticks; before, its
  own "keep workspaces on the bar" protection put it straight back.
- Fixed a "binding loop" warning in the shell log when measuring the bar.

## 1.0.0

First release.

- Workspaces widget with names, optional numbers beside names, long names
  shortened with the full name on hover, and ‹ › scrolling when the row would
  run into the clock group.
- The active workspace sits on a tinted box, so it stands out on any theme.
- Bar Manager pane (right-click a workspace): rename workspaces; add back,
  remove and reorder bar widgets; undo any layout change, drags included; lock
  the layout; keep the workspaces widget from being dragged off the bar.
