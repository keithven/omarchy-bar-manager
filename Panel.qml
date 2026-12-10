import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar Manager: one pane for the top bar.
//
//  - Workspaces: name each of the ten workspaces, choose whether the number
//    shows beside the name, and how many are always on the bar. Names live in
//    ~/.config/omarchy/bar-manager/workspaces.json, which the bar widget reads.
//  - Bar: every widget on the bar by section, to reorder or remove, every
//    widget that isn't, to add back, undo for any layout change (a drag
//    included), and a lock that puts back anything dragged off.
//
// keepLoaded, so it watches the layout even while closed: that is what lets
// undo and the lock cover drags made on the bar itself.
//
// Open it with: omarchy-shell shell toggle io.github.keithven.bar-manager
// Payload: {"tab": "workspaces" | "bar", "workspace": "1".."9" | "0"}
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string pluginId: (root.manifest && root.manifest.id) || "io.github.keithven.bar-manager"
  readonly property string home: Quickshell.env("HOME")
  readonly property string helper: Qt.resolvedUrl("bar-layout").toString().replace(/^file:\/\//, "")

  property bool opened: false
  property string tab: "workspaces"
  property string focusKey: ""
  // Which monitor's names the Workspaces tab edits: its block (0 = first).
  property int screen: 0

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ------------------------------------------------------------ open / close

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    if (payload.tab === "bar" || payload.tab === "workspaces") root.tab = payload.tab
    root.focusKey = payload.workspace !== undefined ? String(payload.workspace) : ""
    if (payload.screen !== undefined) {
      var s = parseInt(String(payload.screen), 10)
      root.screen = isNaN(s) ? 0 : Math.max(0, s)
    }
    pluginsProc.running = false
    pluginsProc.running = true
    screensProc.running = false
    screensProc.running = true
    root.opened = true
    Qt.callLater(function() {
      if (!root.opened) return
      if (root.tab === "workspaces" && root.focusKey !== "") root.focusWorkspaceField(root.focusKey)
      else keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    root.flushNames()
    root.opened = false
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
    else close()
  }

  // --------------------------------------------------------------- workspaces

  readonly property var workspaceKeys: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
  property var names: ({})
  property bool namesLoaded: false

  FileView {
    id: namesFile
    path: root.home + "/.config/omarchy/bar-manager/workspaces.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.names = JSON.parse(text()) || ({}) } catch (e) { root.names = ({}) }
      root.namesLoaded = true
    }
    onLoadFailed: { root.names = ({}); root.namesLoaded = true }
  }

  // The first monitor's names are the top-level keys; any other monitor's are
  // under "screens": { "<block>": { ... } }, so each has its own set.
  function tableIn(obj, block, create) {
    if (block === 0) return obj
    if (!obj["screens"] || typeof obj["screens"] !== "object") {
      if (!create) return {}
      obj["screens"] = {}
    }
    var key = String(block)
    if (!obj["screens"][key] || typeof obj["screens"][key] !== "object") {
      if (!create) return {}
      obj["screens"][key] = {}
    }
    return obj["screens"][key]
  }

  function nameFor(key) {
    var value = root.tableIn(root.names || {}, root.screen, false)[key]
    return value ? String(value) : ""
  }

  // Monitors in left-to-right order, each with its block: [{ block, label }].
  property var blocks: ({})
  property var monitorsJson: []
  readonly property var screens: {
    var list = []
    var mons = (root.monitorsJson || []).slice().sort(function(a, b) { return a.x - b.x || a.y - b.y })
    for (var i = 0; i < mons.length; i++) {
      var block = root.blocks[mons[i].name]
      if (block === undefined) block = Math.floor(((mons[i].activeWorkspace ? mons[i].activeWorkspace.id : 1) - 1) / 10)
      var label = mons.length === 2 ? (i === 0 ? strings.t("ws.left") : strings.t("ws.right")) : strings.t("ws.screen").arg(i + 1)
      list.push({ value: String(block), label: label })
    }
    return list
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var next = {}
      var lines = String(text() || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var f = lines[i].split("\t")
        if (f.length >= 3 && f[1] !== "") next[f[1]] = parseInt(f[0], 10)
      }
      root.blocks = next
    }
    onLoadFailed: root.blocks = ({})
  }

  Process {
    id: screensProc
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = []
        try { parsed = JSON.parse(text) || [] } catch (e) { parsed = [] }
        root.monitorsJson = parsed
      }
    }
  }

  function updateNames(edit) {
    var next = JSON.parse(JSON.stringify(root.names || {}))
    edit(next)
    root.names = next
    saveNamesTimer.restart()
  }

  function setName(key, value) {
    var trimmed = String(value || "").trim().slice(0, 40)
    var block = root.screen
    root.updateNames(function(next) {
      var table = root.tableIn(next, block, trimmed !== "")
      if (trimmed === "") delete table[key]
      else table[key] = trimmed
    })
  }

  function flushNames() {
    if (!saveNamesTimer.running) return
    saveNamesTimer.stop()
    namesFile.setText(JSON.stringify(root.names, null, 2) + "\n")
  }

  // Saves a moment after typing stops, so the bar follows along.
  Timer {
    id: saveNamesTimer
    interval: 500
    onTriggered: namesFile.setText(JSON.stringify(root.names, null, 2) + "\n")
  }

  readonly property bool showNumbers: root.names["numbers"] === true
  readonly property int alwaysShow: {
    var n = parseInt(String(root.names["show"] !== undefined ? root.names["show"] : 10), 10)
    return isNaN(n) ? 10 : Math.max(1, Math.min(10, n))
  }

  readonly property int maxName: {
    var n = parseInt(String(root.names["maxName"] !== undefined ? root.names["maxName"] : 16), 10)
    return isNaN(n) ? 16 : n
  }

  function focusWorkspaceField(key) {
    for (var i = 0; i < workspaceRepeater.count; i++) {
      var row = workspaceRepeater.itemAt(i)
      if (row && row.key === key) {
        row.focusField()
        return
      }
    }
  }

  // ---------------------------------------------------------------- bar layout

  readonly property var sectionOrder: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
  property var layout: ({})
  property string layoutJson: ""
  property var history: []
  property string undoWrite: ""
  property string lockWrite: ""

  // Settings of the manager itself: { "locked": bool }.
  property bool locked: false
  // Puts the workspaces widget straight back if it's dragged off the bar.
  property bool keepWorkspaces: true
  property string lockedJson: ""

  FileView {
    id: settingsFile
    path: root.home + "/.config/omarchy/bar-manager/settings.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = {}
      try { parsed = JSON.parse(text()) || {} } catch (e) {}
      root.keepWorkspaces = parsed.keepWorkspaces !== false
      var wasLocked = root.locked
      root.locked = parsed.locked === true
      if (root.locked && !wasLocked && root.layoutJson !== "") root.lockedJson = root.layoutJson
      if (!root.locked) root.lockedJson = ""
    }
  }

  function setLocked(value) {
    root.locked = value
    root.lockedJson = value ? root.layoutJson : ""
    root.saveSettings()
  }

  function setKeepWorkspaces(value) {
    root.keepWorkspaces = value
    root.saveSettings()
  }

  function saveSettings() {
    settingsFile.setText(JSON.stringify({ locked: root.locked, keepWorkspaces: root.keepWorkspaces }, null, 2) + "\n")
  }

  // JSON with sorted keys, so the same layout always reads the same whoever
  // wrote the file.
  function canonical(value) {
    if (Array.isArray(value)) return "[" + value.map(root.canonical).join(",") + "]"
    if (value && typeof value === "object") {
      return "{" + Object.keys(value).sort().map(function(key) {
        return JSON.stringify(key) + ":" + root.canonical(value[key])
      }).join(",") + "}"
    }
    return JSON.stringify(value === undefined ? null : value)
  }

  function layoutFrom(config) {
    var source = config && config.bar && config.bar.layout ? config.bar.layout : {}
    var out = {}
    for (var key in source) out[key] = source[key]
    for (var i = 0; i < root.sectionOrder.length; i++) {
      var name = root.sectionOrder[i]
      if (!Array.isArray(out[name])) out[name] = []
    }
    return out
  }

  function applyLayout(nextLayout) {
    var nextJson = root.canonical(nextLayout)
    var previous = root.layoutJson
    if (nextJson === previous) return
    root.layout = nextLayout
    root.layoutJson = nextJson

    if (previous === "") {
      if (root.locked) root.lockedJson = nextJson
      return
    }

    if (root.locked && root.lockedJson !== "" && root.placementJson(nextLayout) !== root.placementJson(JSON.parse(root.lockedJson))) {
      // Put it back where it was, keeping any widget settings changed since.
      // The write comes round again as a change, matching lockWrite.
      var putBack = root.withCurrentSettings(JSON.parse(root.lockedJson), nextLayout)
      root.lockWrite = root.canonical(putBack)
      root.writeLayout(putBack, nextJson)
      notifyProc.command = ["omarchy-notification-send", strings.t("notify.title"), strings.t("notify.locked")]
      notifyProc.running = true
      return
    }
    if (nextJson === root.lockWrite) { root.lockWrite = ""; return }

    // Widgets that are always kept on the bar: dragging one off puts it
    // straight back where it was, since the workspaces widget is also the way
    // into this pane.
    // Only while switched on: when Omarchy switches the plugin off it takes
    // the widget off the bar too, and that must not be undone.
    var protectNow = root.registered
    var before = JSON.parse(previous)
    var fixed = JSON.parse(JSON.stringify(nextLayout))
    var restored = false
    for (var p = 0; p < root.protectedIds.length; p++) {
      var id = root.protectedIds[p]
      if (!protectNow || root.findEntry(fixed, id) || !root.findEntry(before, id)) continue
      var was = root.findEntry(before, id)
      var list = fixed[was.section] || (fixed[was.section] = [])
      list.splice(Math.min(was.index, list.length), 0, was.entry)
      restored = true
    }
    if (restored) {
      root.lockWrite = root.canonical(fixed)
      root.writeLayout(fixed, nextJson)
      notifyProc.command = ["omarchy-notification-send", strings.t("notify.keptTitle"), strings.t("notify.kept")]
      notifyProc.running = true
      return
    }
    if (nextJson === root.undoWrite) { root.undoWrite = ""; return }
    // A widget changing its own settings isn't a bar change: nothing to undo.
    if (root.placementJson(nextLayout) === root.placementJson(before)) return

    var next = root.history.slice()
    next.push(previous)
    if (next.length > 30) next.shift()
    root.history = next
  }

  FileView {
    id: shellConfigFile
    path: root.home + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = null
      try { parsed = JSON.parse(text()) } catch (e) { return }
      var wasRegistered = root.registered
      root.registered = root.listedInPlugins(parsed)
      // Switched off (Omarchy took it out of the plugins list and off the bar):
      // leave everything alone, so it really stays off.
      if (wasRegistered && !root.registered) {
        root.layout = root.layoutFrom(parsed)
        root.layoutJson = root.canonical(root.layout)
        return
      }
      root.ensureRegistered(parsed)
      root.applyLayout(root.layoutFrom(parsed))
    }
  }

  // Omarchy keeps a community plugin loaded only while shell.json names it.
  // A bar entry alone would mean dragging the widget off the bar unloads this
  // pane too (and with it undo and the lock), so the plugin also lists itself
  // in shell.json's plugins list, as Omarchy does for panels.
  property bool registering: false

  // Whether shell.json's plugins list names this plugin. Omarchy removes the
  // entry when the plugin is switched off or removed.
  property bool registered: false

  function listedInPlugins(config) {
    var list = config && Array.isArray(config.plugins) ? config.plugins : []
    for (var i = 0; i < list.length; i++)
      if (list[i] && String(list[i].id) === root.pluginId) return true
    return false
  }

  // Lists the plugin only while its widget is on the bar: that's a plugin the
  // user has switched on. One that's off the bar and not listed was switched
  // off, and stays off.
  function ensureRegistered(config) {
    if (root.registering || root.listedInPlugins(config)) return
    if (!root.findEntry(root.layoutFrom(config), root.pluginId)) return
    root.registering = true
    registerProc.command = [root.helper, "register", root.pluginId]
    registerProc.running = true
  }

  Process {
    id: registerProc
    onExited: root.registering = false
  }

  // Writes go out one at a time, in order. Each carries the layout it was
  // made from, and the helper writes nothing if shell.json no longer matches
  // that, so a change made elsewhere in the meantime is never overwritten.
  property var writeQueue: []
  // The layout shell.json will hold once the queued writes land; "" when
  // nothing is queued. Edits build on this, so quick clicks add up.
  property string expectedJson: ""

  function currentLayoutJson() {
    return root.expectedJson !== "" ? root.expectedJson : root.layoutJson
  }

  function workingLayout() {
    var json = root.currentLayoutJson()
    return json !== "" ? JSON.parse(json) : JSON.parse(JSON.stringify(root.layout))
  }

  // base: canonical JSON of the layout nextLayout was made from. Defaults to
  // what the file holds once earlier queued writes land.
  function writeLayout(nextLayout, base) {
    var baseJson = base !== undefined ? base : root.currentLayoutJson()
    var q = root.writeQueue.slice()
    q.push({ layout: JSON.stringify(nextLayout), base: baseJson })
    root.writeQueue = q
    root.expectedJson = root.canonical(nextLayout)
    root.startNextWrite()
  }

  function startNextWrite() {
    if (writeProc.running || root.writeQueue.length === 0) return
    var q = root.writeQueue.slice()
    var job = q.shift()
    root.writeQueue = q
    writeProc.command = [root.helper, "set", job.layout, job.base]
    writeProc.running = true
  }

  Process {
    id: writeProc
    stderr: StdioCollector {
      onStreamFinished: { if (String(text).trim() !== "") console.warn("bar-manager:", String(text).trim()) }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        // Something else changed the bar first: drop what's queued (it was
        // built on the old layout), show the bar as it is now, and say so.
        root.writeQueue = []
        root.expectedJson = ""
        root.lockWrite = ""
        root.undoWrite = ""
        shellConfigFile.reload()
        notifyProc.command = ["omarchy-notification-send", strings.t("notify.title"), strings.t("notify.stale")]
        notifyProc.running = true
        return
      }
      if (root.writeQueue.length === 0) { root.expectedJson = ""; return }
      Qt.callLater(root.startNextWrite)
    }
  }

  Process { id: notifyProc }

  function undo() {
    if (root.history.length === 0) return
    var next = root.history.slice()
    var previous = next.pop()
    root.history = next
    var restored = root.withCurrentSettings(JSON.parse(previous), root.workingLayout())
    root.undoWrite = root.canonical(restored)
    root.writeLayout(restored)
  }

  // The plugin's own workspaces widget: also the way into this pane.
  readonly property var protectedIds: root.keepWorkspaces ? [root.pluginId] : []

  function isProtected(id) { return root.protectedIds.indexOf(id) !== -1 }

  // Where widgets sit, and nothing else: each section's widget ids in order.
  // The manager looks after placement only. A widget's own settings (the
  // clock's format, say) are saved in its layout entry too, but they're the
  // widget's business: the lock, undo and history leave them alone.
  function placementJson(layout) {
    var out = {}
    for (var s = 0; s < root.sectionOrder.length; s++) {
      var list = layout && Array.isArray(layout[root.sectionOrder[s]]) ? layout[root.sectionOrder[s]] : []
      out[root.sectionOrder[s]] = list.map(root.entryId)
    }
    return root.canonical(out)
  }

  // target's placement, with each widget's entry (and so its settings) taken
  // from current where current has that widget. Repeated ids pair up in order.
  function withCurrentSettings(target, current) {
    var pool = {}
    for (var s = 0; s < root.sectionOrder.length; s++) {
      var list = current && Array.isArray(current[root.sectionOrder[s]]) ? current[root.sectionOrder[s]] : []
      for (var i = 0; i < list.length; i++) {
        var id = root.entryId(list[i])
        ;(pool[id] = pool[id] || []).push(list[i])
      }
    }
    var out = {}
    for (var key in current) out[key] = current[key]
    for (var t = 0; t < root.sectionOrder.length; t++) {
      var name = root.sectionOrder[t]
      var src = target && Array.isArray(target[name]) ? target[name] : []
      out[name] = src.map(function(entry) {
        var matches = pool[root.entryId(entry)]
        return matches && matches.length > 0 ? matches.shift() : entry
      })
    }
    return out
  }

  function findEntry(layout, id) {
    for (var s = 0; s < root.sectionOrder.length; s++) {
      var list = layout[root.sectionOrder[s]] || []
      for (var i = 0; i < list.length; i++)
        if (root.entryId(list[i]) === id) return { section: root.sectionOrder[s], index: i, entry: list[i] }
    }
    return null
  }

  function entryId(entry) {
    return typeof entry === "string" ? entry : (entry && entry.id ? String(entry.id) : "")
  }

  // Every widget on the bar as a flat list, section by section, so moving up
  // from the top of a section carries it to the end of the one before.
  readonly property var rows: {
    var out = []
    for (var s = 0; s < root.sectionOrder.length; s++) {
      var section = root.sectionOrder[s]
      var list = root.layout[section] || []
      for (var i = 0; i < list.length; i++)
        out.push({ section: section, index: i, count: list.length, id: root.entryId(list[i]), first: i === 0 })
    }
    return out
  }

  function moveEntry(section, index, direction) {
    var next = root.workingLayout()
    var list = next[section]
    var entry = list[index]
    var target = index + direction
    if (target >= 0 && target < list.length) {
      list.splice(index, 1)
      list.splice(target, 0, entry)
    } else {
      var s = root.sectionOrder.indexOf(section) + direction
      if (s < 0 || s >= root.sectionOrder.length) return
      list.splice(index, 1)
      var other = next[root.sectionOrder[s]]
      if (direction < 0) other.push(entry)
      else other.unshift(entry)
    }
    root.writeLayout(next)
  }

  function removeEntry(section, index) {
    var next = root.workingLayout()
    next[section].splice(index, 1)
    root.writeLayout(next)
  }

  // Bar widgets Omarchy knows, from `omarchy plugin list --json`.
  property var plugins: []

  Process {
    id: pluginsProc
    command: ["omarchy", "plugin", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = []
        try { parsed = JSON.parse(text) || [] } catch (e) { parsed = [] }
        // A cloned widget replaces its original (adding the original swaps
        // the clone out), so an original that has a clone is never offered.
        var replaced = {}
        for (var i = 0; i < parsed.length; i++)
          if (parsed[i] && parsed[i].clonedFrom) replaced[parsed[i].clonedFrom] = true
        root.plugins = parsed.filter(function(p) {
          return p && Array.isArray(p.kinds) && p.kinds.indexOf("bar-widget") !== -1 && !replaced[p.id]
        })
      }
    }
  }

  function pluginName(id) {
    if (id === root.pluginId) return strings.t("bar.ownWidget")
    for (var i = 0; i < root.plugins.length; i++)
      if (root.plugins[i].id === id) return String(root.plugins[i].name || id)
    return id
  }

  readonly property var offBar: {
    var on = {}
    for (var i = 0; i < root.rows.length; i++) on[root.rows[i].id] = true
    return root.plugins.filter(function(p) { return !on[p.id] })
      .sort(function(a, b) { return String(a.name).localeCompare(String(b.name)) })
  }

  function addWidget(plugin) {
    addProc.command = plugin.enabled
      ? ["omarchy", "bar", "put", plugin.id]
      : ["omarchy", "plugin", "enable", plugin.id]
    addProc.running = true
  }

  Process {
    id: addProc
    onExited: {
      pluginsProc.running = false
      pluginsProc.running = true
    }
  }

  function sectionLabel(section) {
    return strings.t("section." + section)
  }

  // ---------------------------------------------------------------------- UI

  readonly property color textColor: Commons.Color.popups.text
  readonly property color dimColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.55)
  readonly property string fontFamily: Style.font.family

  component Label: Text {
    textFormat: Text.PlainText
    color: root.textColor
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component IconButton: Button {
    property string glyph: ""
    iconText: glyph
    horizontalPadding: Style.space(6)
    verticalPadding: Style.space(3)
  }

  OverlayWindow {
    shown: root.opened
    WlrLayershell.namespace: "bar-manager"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.5)
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.dismiss()

      Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(Style.space(560), keyCatcher.width - Style.space(32))
        height: Math.min(column.implicitHeight + Style.space(32), keyCatcher.height - Style.space(32))
        color: Commons.Color.popups.background
        border.color: Commons.Color.popups.border
        border.width: Style.normalBorderWidth
        radius: Style.cornerRadius

        MouseArea { anchors.fill: parent; onClicked: keyCatcher.forceActiveFocus() }

        ColumnLayout {
          id: column
          anchors.fill: parent
          anchors.margins: Style.space(16)
          spacing: Style.space(12)

          RowLayout {
            Layout.fillWidth: true
            Label {
              text: strings.t("title")
              font.pixelSize: Style.font.heading
              font.bold: true
              Layout.fillWidth: true
            }
            ButtonGroup {
              options: [
                { value: "workspaces", label: strings.t("tab.workspaces") },
                { value: "bar", label: strings.t("tab.bar") }
              ]
              value: root.tab
              onChanged: function(value) { root.tab = value }
            }
          }

          Flickable {
            id: scroller
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Math.min(contentHeight, Style.space(560))
            contentHeight: root.tab === "workspaces" ? workspacesPane.implicitHeight : barPane.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            // ---------------------------------------------------- Workspaces
            ColumnLayout {
              id: workspacesPane
              visible: root.tab === "workspaces"
              width: scroller.width
              spacing: Style.space(8)

              Toggle {
                Layout.fillWidth: true
                label: strings.t("ws.numbers")
                description: strings.t("ws.numbersHint")
                checked: root.showNumbers
                onClicked: root.updateNames(function(next) {
                  if (root.showNumbers) delete next["numbers"]
                  else next["numbers"] = true
                })
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(8)
                Label { text: strings.t("ws.alwaysShow"); Layout.fillWidth: true }
                ButtonGroup {
                  options: ["5", "6", "7", "8", "9", "10"]
                  value: String(root.alwaysShow)
                  onChanged: function(value) {
                    root.updateNames(function(next) { next["show"] = parseInt(value, 10) })
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(8)
                Label { text: strings.t("ws.maxName"); Layout.fillWidth: true }
                ButtonGroup {
                  options: ["10", "12", "16", "20", "30"]
                  value: String(root.maxName)
                  onChanged: function(value) {
                    root.updateNames(function(next) { next["maxName"] = parseInt(value, 10) })
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                visible: root.screens.length > 1
                spacing: Style.space(8)
                Label { text: strings.t("ws.screenPick"); font.bold: true; Layout.fillWidth: true }
                ButtonGroup {
                  options: root.screens
                  value: String(root.screen)
                  onChanged: function(value) {
                    root.flushNames()
                    root.screen = parseInt(value, 10)
                  }
                }
              }

              Label {
                text: strings.t("ws.hint")
                color: root.dimColor
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
              }

              Repeater {
                id: workspaceRepeater
                model: root.workspaceKeys

                RowLayout {
                  id: wsRow
                  required property string modelData
                  readonly property string key: modelData
                  Layout.fillWidth: true
                  spacing: Style.space(10)

                  function focusField() { field.forceActiveFocus(); field.selectAll() }

                  Label {
                    text: wsRow.key
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    Layout.preferredWidth: Style.space(20)
                  }
                  TextField {
                    id: field
                    Layout.fillWidth: true
                    placeholderText: strings.t("ws.placeholder").arg(wsRow.key)
                    maximumLength: 40
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    Component.onCompleted: text = root.nameFor(wsRow.key)
                    Connections {
                      target: root
                      function onNamesChanged() {
                        if (!field.activeFocus) field.text = root.nameFor(wsRow.key)
                      }
                      function onScreenChanged() {
                        field.text = root.nameFor(wsRow.key)
                      }
                    }
                    onTextEdited: root.setName(wsRow.key, text)
                    onAccepted: {
                      var next = (root.workspaceKeys.indexOf(wsRow.key) + 1) % root.workspaceKeys.length
                      root.focusWorkspaceField(root.workspaceKeys[next])
                    }
                    Keys.onEscapePressed: root.dismiss()
                  }
                }
              }
            }

            // ----------------------------------------------------------- Bar
            ColumnLayout {
              id: barPane
              visible: root.tab === "bar"
              width: scroller.width
              spacing: Style.space(6)

              Toggle {
                Layout.fillWidth: true
                label: strings.t("bar.lock")
                description: strings.t("bar.lockHint")
                checked: root.locked
                onClicked: root.setLocked(!root.locked)
              }

              Toggle {
                Layout.fillWidth: true
                label: strings.t("bar.keep")
                description: strings.t("bar.keepHint")
                checked: root.keepWorkspaces
                onClicked: root.setKeepWorkspaces(!root.keepWorkspaces)
              }

              RowLayout {
                Layout.fillWidth: true
                Label {
                  text: root.locked ? strings.t("bar.lockedNote") : strings.t("bar.onBar")
                  color: root.dimColor
                  font.pixelSize: Style.font.caption
                  Layout.fillWidth: true
                }
                Button {
                  text: strings.t("bar.undo")
                  iconText: "󰕌"
                  enabled: !root.locked && root.history.length > 0
                  opacity: enabled ? 1 : 0.4
                  bordered: true
                  onClicked: root.undo()
                }
              }

              Repeater {
                model: root.rows

                ColumnLayout {
                  id: barRow
                  required property var modelData
                  required property int index
                  Layout.fillWidth: true
                  spacing: Style.space(2)

                  Label {
                    visible: barRow.modelData.first
                    text: root.sectionLabel(barRow.modelData.section)
                    color: Commons.Color.accent
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    Layout.topMargin: barRow.index === 0 ? 0 : Style.space(6)
                  }

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(4)
                    Label {
                      text: root.pluginName(barRow.modelData.id)
                      Layout.fillWidth: true
                      Layout.leftMargin: Style.space(8)
                    }
                    IconButton {
                      glyph: "󰁝"
                      tooltipText: strings.t("bar.up")
                      enabled: !root.locked && barRow.index > 0
                      opacity: enabled ? 1 : 0.3
                      onClicked: root.moveEntry(barRow.modelData.section, barRow.modelData.index, -1)
                    }
                    IconButton {
                      glyph: "󰁅"
                      tooltipText: strings.t("bar.down")
                      enabled: !root.locked && barRow.index < root.rows.length - 1
                      opacity: enabled ? 1 : 0.3
                      onClicked: root.moveEntry(barRow.modelData.section, barRow.modelData.index, 1)
                    }
                    IconButton {
                      glyph: "󰅖"
                      tooltipText: root.isProtected(barRow.modelData.id) ? strings.t("bar.keptTip") : strings.t("bar.remove")
                      enabled: !root.locked && !root.isProtected(barRow.modelData.id)
                      opacity: enabled ? 1 : 0.3
                      onClicked: root.removeEntry(barRow.modelData.section, barRow.modelData.index)
                    }
                  }
                }
              }

              Label {
                text: strings.t("bar.offBar")
                color: Commons.Color.accent
                font.pixelSize: Style.font.caption
                font.bold: true
                Layout.topMargin: Style.space(10)
              }

              Label {
                visible: root.offBar.length === 0
                text: strings.t("bar.allOn")
                color: root.dimColor
                Layout.leftMargin: Style.space(8)
              }

              Repeater {
                model: root.offBar

                RowLayout {
                  id: offRow
                  required property var modelData
                  Layout.fillWidth: true
                  spacing: Style.space(4)
                  Label {
                    text: offRow.modelData.name
                    color: root.dimColor
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(8)
                  }
                  Button {
                    text: strings.t("bar.add")
                    iconText: "󰐕"
                    enabled: !root.locked
                    opacity: enabled ? 1 : 0.3
                    onClicked: root.addWidget(offRow.modelData)
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
