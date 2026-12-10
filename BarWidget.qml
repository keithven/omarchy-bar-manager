import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.workspaces"

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: 10

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  // Names for workspaces, from ~/.config/omarchy/bar-manager/workspaces.json, e.g.
  // { "1": "Web", "2": "Code" }. Keys are the workspace number as on the
  // keyboard (1-9, 0 for the tenth). Unnamed workspaces keep their number.
  property var names: ({})

  // "maxName" in workspaces.json: longest name shown before it's cut
  // short with an ellipsis (default 16). The full name is in the tooltip.
  readonly property int maxNameChars: {
    var n = parseInt(String(root.names["maxName"] !== undefined ? root.names["maxName"] : 16), 10)
    return isNaN(n) ? 16 : Math.max(4, Math.min(60, n))
  }

  function shortName(name) {
    return name.length > root.maxNameChars ? name.slice(0, root.maxNameChars - 1).trim() + "…" : name
  }

  // Each monitor has its own names. The first monitor's (block 0) are the
  // top-level keys, as before; any other monitor's are under
  // "screens": { "<block>": { "1": "Mail", ... } }. Settings (show, maxName,
  // numbers) stay top-level and apply to every monitor.
  function namesFor(block) {
    if (block === 0) return root.names
    var screens = root.names["screens"]
    var table = screens ? screens[String(block)] : null
    return table || ({})
  }

  function nameOf(slot) {
    var key = slot === root.slots ? "0" : String(slot)
    var n = root.namesFor(root.block)[key]
    return n ? String(n) : ""
  }

  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/bar-manager/workspaces.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.names = JSON.parse(text()) || ({}) } catch (e) { root.names = ({}) }
    }
    onLoadFailed: root.names = ({})
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // The first five of the monitor's own, and any of the rest that exist. After
  // them come workspaces that are only visiting: those of a monitor that is
  // unplugged, which had no room to join this one's.
  function workspaceIds() {
    var base = root.block * root.slots
    // "show" in workspaces.json: how many are always on the bar (default 10).
    var show = parseInt(String(root.names["show"] !== undefined ? root.names["show"] : root.slots), 10)
    if (isNaN(show)) show = root.slots
    show = Math.max(1, Math.min(root.slots, show))
    var ids = []
    for (var s = 1; s <= show; s++) ids.push(base + s)
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function dispatch(expression) {
    Hyprland.dispatch(expression)
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  // A wheel notch moves one entry along the row, and a touchpad adds up its
  // smaller deltas until they make a notch's worth.
  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    // Holds at either end rather than wrapping, so a touchpad swipe that runs
    // long stops on the last workspace.
    var ids = root.workspaceIds()
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  // The workspace each monitor shows carries its layout: a square tiles, a
  // circle scrolls, and a triangle floats. Clicking it cycles to the next one,
  // as Super + L does.
  property string activeMode: "dwindle"
  property bool modeStale: false

  function modeGlyph(mode) {
    if (mode === "scrolling") return "󰝥"
    if (mode === "floating") return "󰔶"
    return "󱓻"
  }

  // A layout only changes through the layout commands, which ask for a refresh,
  // or a config reload, so each workspace's mode is read once and cached rather
  // than running the script on every workspace switch.
  property var modeCache: ({})
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function showActiveMode() {
    var mode = root.modeCache[root.activeWorkspaceId()]
    if (mode !== undefined) root.activeMode = mode
    else readMode()
  }

  function readMode() {
    if (modeProc.running) {
      root.modeStale = true
      return
    }
    var id = root.activeWorkspaceId()
    if (id === -1) return
    root.modeProcWorkspace = id
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(id)]
    modeProc.running = true
  }

  function refresh() {
    root.modeCache = ({})
    root.modeGeneration++
    readMode()
  }

  // The layout commands act on the focused workspace, so a click on another
  // monitor's bar focuses that monitor first.
  function cycleLayout() {
    if (!root.bar) return
    var command = "omarchy-hyprland-workspace-layout-toggle"
    if (root.monitor && !root.monitor.focused) {
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + root.monitorName + "\" })") + " >/dev/null && " + command
    }
    root.bar.run(command)
  }

  Component.onCompleted: { refresh(); findCenterTimer.restart() }
  onMonitorChanged: root.showActiveMode()

  Connections {
    target: root.monitor
    function onActiveWorkspaceChanged() { root.showActiveMode() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        root.modeCache[root.modeProcWorkspace] = mode
        if (root.modeProcWorkspace === root.activeWorkspaceId()) root.activeMode = mode
      }
    }
    onExited: {
      if (!root.modeStale) return
      root.modeStale = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.showActiveMode)
    }
  }

  // Super + L and the default layout change the mode without a focus change,
  // so they ask every bar to read it again.
  ShellIpc {
    target: "omarchy.workspaces"

    function refresh(): void { root.broadcast("refresh") }
  }

  // Text of the active workspace: the bar's text color, lifted toward white
  // so it stands out from the others whatever the theme.
  readonly property color activeText: {
    var c = root.bar ? root.bar.barForeground : Commons.Color.foreground
    return Qt.rgba(c.r + (1 - c.r) * 0.55, c.g + (1 - c.g) * 0.55, c.b + (1 - c.b) * 0.55, 1)
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  // How wide the row may get before it scrolls: "maxWidth" in
  // workspace-names.json, as a share of the bar's width (default 0.43), less
  // whatever sits before the widget. Keeps the row clear of the clock.
  readonly property real maxWidthShare: {
    var n = parseFloat(String(root.names["maxWidth"] !== undefined ? root.names["maxWidth"] : 0.43))
    return isNaN(n) ? 0.43 : Math.max(0.1, Math.min(0.9, n))
  }
  readonly property real barWidth: {
    var window = root.QsWindow.window
    return window ? window.width : 1600
  }
  // Where the clock group starts on this bar, so the row stops before it.
  // The widgets in the centerBegin and center sections are found in this
  // bar's own window (a widget can't ask the bar for its neighbours), and
  // the indicators' hidden icons, which slide out on hover, get room kept for
  // them. Their positions are read through the parent chain, so the edge
  // follows them as they move.
  property var centerItems: []

  function windowX(item) {
    var x = 0
    for (var i = item; i; i = i.parent) x += i.x
    return x
  }

  function layoutIds(section) {
    var layout = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : {}
    var list = Array.isArray(layout[section]) ? layout[section] : []
    return list.map(function(entry) { return typeof entry === "string" ? entry : String(entry && entry.id || "") })
  }

  function findCenterItems() {
    var ids = root.layoutIds("centerBegin").concat(root.layoutIds("center"))
    var top = root
    while (top.parent) top = top.parent
    var found = []
    var queue = [top]
    var visited = 0
    while (queue.length > 0 && visited < 4000) {
      var item = queue.shift()
      visited++
      if (item !== root && item.moduleName !== undefined && ids.indexOf(String(item.moduleName)) !== -1
          && item.settings !== undefined) {
        found.push(item)
        continue
      }
      var kids = item.children || []
      for (var k = 0; k < kids.length; k++) queue.push(kids[k])
    }
    root.centerItems = found
  }

  // Room the indicators' hidden icons take when they slide out (0 while out).
  function hiddenLength(item) {
    if (item.revealInactiveIndicators === undefined || item.revealInactiveIndicators) return 0
    var kids = item.children || []
    for (var k = 0; k < kids.length; k++) {
      var loaded = kids[k].item
      if (loaded && loaded.inactiveLength !== undefined) return loaded.inactiveLength
    }
    return 0
  }

  function anyRevealed() {
    for (var i = 0; i < root.centerItems.length; i++)
      if (root.centerItems[i].revealInactiveIndicators === true) return true
    return false
  }

  readonly property real centerEdgeLive: {
    var edge = -1
    for (var i = 0; i < root.centerItems.length; i++) {
      var item = root.centerItems[i]
      var hidden = root.hiddenLength(item)
      // The indicators take no width at all while nothing is on, but still
      // need their hidden icons' room.
      if (!item.visible || (item.width <= 0 && hidden <= 0)) continue
      var left = root.windowX(item) - hidden
      if (edge < 0 || left < edge) edge = left
    }
    return edge
  }
  // Held still while the indicators are out, so hovering them doesn't make
  // the row jump.
  property real centerEdge: -1
  onCenterEdgeLiveChanged: if (root.centerEdge < 0 || !root.anyRevealed()) root.centerEdge = root.centerEdgeLive

  Timer {
    id: findCenterTimer
    interval: 400
    onTriggered: { root.findCenterItems(); root.measureLeft() }
  }
  Connections {
    target: root.bar
    function onLayoutConfigChanged() { findCenterTimer.restart() }
  }
  onBarWidthChanged: findCenterTimer.restart()

  // Where this widget starts on its bar. Measured once layout has settled
  // rather than bound, since the row's width can move the widget itself.
  property real myLeft: 0
  function measureLeft() { root.myLeft = root.windowX(root) }
  onXChanged: Qt.callLater(root.measureLeft)

  readonly property real rowLimit: root.centerEdge > 0
    ? Math.max(Style.space(120), root.centerEdge - root.myLeft - Style.space(16))
    : Math.max(Style.space(120), root.barWidth * root.maxWidthShare - root.x)
  readonly property bool overflowing: !root.vertical && grid.implicitWidth > root.rowLimit
  readonly property real arrowWidth: Style.space(18)
  readonly property real viewWidth: root.overflowing ? root.rowLimit - 2 * root.arrowWidth : grid.implicitWidth

  // How far along the row is scrolled, kept within the row.
  property real scrollX: 0
  readonly property real maxScroll: Math.max(0, grid.implicitWidth - root.viewWidth)
  onMaxScrollChanged: if (root.scrollX > root.maxScroll) root.scrollX = root.maxScroll
  Behavior on scrollX { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

  function scrollBy(direction) {
    root.scrollX = Util.clamp(root.scrollX + direction * root.viewWidth * 0.8, 0, root.maxScroll)
  }

  // Slides the row so the item (a workspace button) is in view.
  function ensureVisible(item) {
    if (!root.overflowing || !item) return
    var margin = Style.space(8)
    if (item.x - margin < root.scrollX) root.scrollX = Math.max(0, item.x - margin)
    else if (item.x + item.width + margin > root.scrollX + root.viewWidth)
      root.scrollX = Math.min(root.maxScroll, item.x + item.width + margin - root.viewWidth)
  }

  implicitWidth: (root.overflowing ? root.rowLimit : grid.implicitWidth) + trailingGap
  implicitHeight: grid.implicitHeight

  WidgetButton {
    id: leftArrow
    visible: root.overflowing
    x: 0
    bar: root.bar
    text: "‹"
    opacity: root.scrollX > 0 ? 1 : 0.3
    horizontalMargin: 2
    fixedWidth: root.arrowWidth
    fixedHeight: root.barSize
    onPressed: root.scrollBy(-1)
    onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
  }

  Item {
    id: viewport
    x: root.overflowing ? root.arrowWidth : 0
    width: root.viewWidth
    height: root.vertical ? grid.implicitHeight : parent.height
    clip: root.overflowing

  GridLayout {
    id: grid
    x: root.overflowing ? -root.scrollX : 0
    width: implicitWidth
    height: parent.height
    columns: root.vertical ? 1 : root.workspaceIds().length
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      model: root.workspaceIds()

      WidgetButton {
        required property int modelData

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool shown: root.monitor !== null && root.monitor.activeWorkspace !== null && root.monitor.activeWorkspace.id === modelData
        readonly property int slot: root.slotOf(modelData)
        readonly property bool firstGuest: root.blockOf(modelData) !== root.block && index > 0 && root.blockOf(root.workspaceIds()[index - 1]) === root.block
        required property int index

        // A gap sets visiting workspaces apart from the monitor's own.
        Layout.leftMargin: firstGuest && !root.vertical ? Style.space(6) : 0
        Layout.topMargin: firstGuest && root.vertical ? Style.space(6) : 0

        bar: root.bar
        readonly property string slotKey: slot === root.slots ? "0" : String(slot)
        // "numbers": true in workspaces.json puts the key before the name.
        readonly property string wsName: {
          var name = root.blockOf(modelData) === root.block ? root.nameOf(slot) : ""
          return name !== "" && root.names["numbers"] === true ? slotKey + " " + root.shortName(name) : root.shortName(name)
        }
        readonly property string fullName: root.blockOf(modelData) === root.block ? root.nameOf(slot) : ""
        tooltipText: fullName.length > root.maxNameChars ? fullName : ""
        onShownChanged: if (shown) Qt.callLater(root.ensureVisible, this)
        onXChanged: if (shown) Qt.callLater(root.ensureVisible, this)
        text: wsName !== "" && !root.vertical
          ? (shown ? root.modeGlyph(root.activeMode) + " " + wsName : wsName)
          : (shown ? root.modeGlyph(root.activeMode) : (slot === root.slots ? "0" : String(slot)))
        opacity: occupied || shown ? 1 : 0.5
        // The workspace this monitor shows sits on a tinted box in the theme's
        // accent color, with its text brightened. Works even when a theme's
        // accent is the same as (or darker than) its text color.
        active: shown
        activeColor: root.activeText

        Rectangle {
          z: -1
          visible: parent.shown
          anchors.fill: parent
          anchors.topMargin: Style.space(3)
          anchors.bottomMargin: Style.space(3)
          radius: Math.max(Style.cornerRadius, Style.space(3))
          color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.8)
        }
        horizontalMargin: 6
        verticalPadding: 6
        fixedWidth: root.vertical ? root.barSize : (wsName !== "" ? -1 : Style.space(20))
        fixedHeight: root.barSize
        onPressed: function(button) {
          if (button === Qt.RightButton) {
            if (root.blockOf(modelData) === root.block)
              root.bar.run("omarchy-shell shell summon io.github.keithven.bar-manager " + Util.shellQuote(JSON.stringify({ tab: "workspaces", workspace: slotKey, screen: root.block })))
            return
          }
          if (shown) root.cycleLayout()
          else root.focusWorkspace(modelData)
        }
        onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
      }
    }
  }
  }

  WidgetButton {
    id: rightArrow
    visible: root.overflowing
    x: root.rowLimit - root.arrowWidth
    bar: root.bar
    text: "›"
    opacity: root.scrollX < root.maxScroll - 1 ? 1 : 0.3
    horizontalMargin: 2
    fixedWidth: root.arrowWidth
    fixedHeight: root.barSize
    onPressed: root.scrollBy(1)
    onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
  }
}
