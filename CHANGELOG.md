# Changelog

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
