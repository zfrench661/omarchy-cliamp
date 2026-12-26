import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons as Commons
import qs.Ui
import "Visualizers.js" as Visualizers

BarWidget {
  id: root
  moduleName: "io.github.zfrench661.cliamp"

  readonly property bool acceptsUnderFullscreen: true

  property var bars: []
  property int count: 22
  property int frame: 0
  property real energy: 0
  property bool eqRunning: false
  property bool popupOpen: false
  property bool visualizerMenuOpen: false
  property bool barMenuOpen: false
  property string savedPopupScale: ""
  property var uiPrefs: ({})
  property string visualizerPreset: "Rain"
  property var visualizerPresets: Visualizers.FALLBACK_PRESETS
  property var visState: ({ peaks: [] })
  property string visStdoutBuf: ""
  property var pendingVisArgs: null
  property string cachedBarArtUrl: ""
  property string requestedBarArtUrl: ""
  property string pendingBarArtUrl: ""
  property string barArtStdoutBuf: ""

  readonly property color barForeground: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property bool barVisibleOnScreen: root.visible
    && (!root.bar || (!root.bar.barHidden && !root.bar.sessionLocked))
    && !root.underFullscreen

  function urlToLocalPath(url) {
    var s = String(url || "")
    if (s.indexOf("file://") === 0) s = s.slice(7)
    try {
      return decodeURIComponent(s)
    } catch (e) {
      return s
    }
  }

  readonly property string eqScriptPath: urlToLocalPath(Qt.resolvedUrl("eq_stream.py"))
  readonly property string ctlScriptPath: urlToLocalPath(Qt.resolvedUrl("cliamp_ctl.py"))
  readonly property string artScriptPath: urlToLocalPath(Qt.resolvedUrl("art_cache.py"))

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property bool opened: popupOpen || visualizerMenuOpen || barMenuOpen

  function open() {
    visualizerMenuOpen = false
    barMenuOpen = false
    popupOpen = true
  }

  function close() {
    popupOpen = false
    visualizerMenuOpen = false
    barMenuOpen = false
  }

  function togglePopup() {
    visualizerMenuOpen = false
    barMenuOpen = false
    popupOpen = !popupOpen
  }

  function toggleVisualizerMenu() {
    popupOpen = false
    barMenuOpen = false
    visualizerMenuOpen = !visualizerMenuOpen
  }

  function toggleBarMenu() {
    popupOpen = false
    visualizerMenuOpen = false
    barMenuOpen = !barMenuOpen
  }

  function setUiPref(key, value) {
    var k = String(key || "")
    if (!k) return
    var next = Object.assign({}, root.uiPrefs || {})
    next[k] = value
    root.uiPrefs = next
    if (k === "popupScale") root.savedPopupScale = String(value || "")
    var wireVal = (typeof value === "boolean") ? (value ? "true" : "false") : String(value)
    root.runVisCtl(["set-ui-pref", k, wireVal])
    Qt.callLater(root.recomputeAvailableWidth)
  }

  function setPopupScale(preset) {
    var val = String(preset || "auto").trim().toLowerCase()
    if (val !== "auto" && val !== "compact" && val !== "normal" && val !== "large") return
    root.barMenuOpen = false
    root.setUiPref("popupScale", val)
  }

  function openSettingsFromBar() {
    root.barMenuOpen = false
    root.visualizerMenuOpen = false
    root.popupOpen = true
    Qt.callLater(function() {
      if (root.popupOpen) cliampPopup.openSettings()
    })
  }

  function openAccountsFromBar() {
    root.barMenuOpen = false
    root.visualizerMenuOpen = false
    root.popupOpen = true
    Qt.callLater(function() {
      if (root.popupOpen) cliampPopup.openServiceSetup("accounts")
    })
  }

  function openFullTui() {
    popupOpen = false
    visualizerMenuOpen = false
    barMenuOpen = false
    var cmd = "if [ -x \"$HOME/.local/bin/cliamp-open\" ]; then exec \"$HOME/.local/bin/cliamp-open\"; else exec omarchy-launch-tui --title=cliamp cliamp; fi"
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run(cmd)
    } else {
      Quickshell.execDetached(["sh", "-c", cmd])
    }
  }

  // Neutralize markup before passing dynamic text to shared tooltip sinks
  function safeTip(s) {
    return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  // Live MPRIS player discovery
  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var activePlayer: {
    var list = root.players
    if (!list || list.length === 0) return null
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].playbackState === MprisPlaybackState.Playing) return list[i]
    }
    for (var j = 0; j < list.length; j++) {
      if (list[j] && (list[j].trackTitle || list[j].trackArtist)) return list[j]
    }
    return null
  }
  readonly property var cliampPlayer: {
    var list = root.players
    if (!list || list.length === 0) return null
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      if (!p) continue
      var id = String(p.dbusName || p.identity || p.desktopEntry || "").toLowerCase()
      if (id.indexOf("cliamp") !== -1) return p
    }
    return null
  }
  readonly property var popupPlayer: cliampPlayer !== null ? cliampPlayer : activePlayer
  readonly property bool hasMedia: activePlayer !== null && !!(activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property bool isPlaying: activePlayer !== null && activePlayer.playbackState === MprisPlaybackState.Playing
  readonly property string trackTitle: activePlayer ? String(activePlayer.trackTitle || "") : ""
  readonly property string trackArtist: activePlayer ? String(activePlayer.trackArtist || "") : ""
  readonly property string trackAlbum: activePlayer ? String(activePlayer.trackAlbum || "") : ""
  readonly property string trackArtUrl: activePlayer ? String(activePlayer.trackArtUrl || "") : ""
  readonly property string displayTrack: trackTitle + (trackArtist ? "  ·  " + trackArtist : "")
  readonly property bool showBarArt: (root.uiPrefs && root.uiPrefs.showBarArt !== undefined && root.uiPrefs.showBarArt !== null)
    ? !!root.uiPrefs.showBarArt
    : (root.setting("showBarArt", false) === true)
  readonly property bool barArtActive: root.barVisibleOnScreen && root.showBarArt && !root.vertical
  readonly property bool showBarVisualizer: !(root.uiPrefs && root.uiPrefs.showBarVisualizer === false)
  readonly property bool scrollBarTitle: !(root.uiPrefs && root.uiPrefs.scrollBarTitle === false)
  readonly property string barWidthPreset: (root.uiPrefs && root.uiPrefs.barWidthPreset)
    ? String(root.uiPrefs.barWidthPreset)
    : "auto"
  readonly property string tabStyle: (root.uiPrefs && root.uiPrefs.tabStyle)
    ? String(root.uiPrefs.tabStyle)
    : "icons"
  readonly property string popupScalePreset: (root.uiPrefs && root.uiPrefs.popupScale && String(root.uiPrefs.popupScale) !== "")
    ? String(root.uiPrefs.popupScale)
    : (root.savedPopupScale !== "" ? root.savedPopupScale : String(root.setting("popupScale", "auto") || "auto"))

  function requestEqPaint() {
    if (root.vertical) verticalRainCanvas.requestPaint()
    else rainCanvas.requestPaint()
  }

  function paintVisualizer(ctx, canvasWidth, canvasHeight, cols, rows) {
    Visualizers.paint(
      root.visualizerPreset,
      ctx,
      canvasWidth,
      canvasHeight,
      cols,
      rows,
      root.bars,
      root.energy,
      root.frame,
      root.barForeground,
      Commons.Color.accent,
      root.visState
    )
  }

  function runVisCtl(args) {
    if (visProc.running) {
      root.pendingVisArgs = args
      return
    }
    root.visStdoutBuf = ""
    visProc.command = ["python3", "-I", root.ctlScriptPath].concat(args)
    visProc.running = true
  }

  function clearBarArtCache() {
    root.cachedBarArtUrl = ""
    root.requestedBarArtUrl = ""
    root.pendingBarArtUrl = ""
  }

  function refreshBarArt() {
    if (!root.barArtActive || root.trackArtUrl === "") {
      root.cachedBarArtUrl = ""
      root.requestedBarArtUrl = ""
      root.pendingBarArtUrl = ""
      return
    }
    var target = root.trackArtUrl
    if (target === root.requestedBarArtUrl && (root.cachedBarArtUrl !== "" || barArtProc.running)) {
      return
    }
    if (barArtProc.running) {
      root.pendingBarArtUrl = target
      return
    }
    root.requestedBarArtUrl = target
    root.cachedBarArtUrl = ""
    root.barArtStdoutBuf = ""
    barArtProc.payload = JSON.stringify({ urls: [target] }) + "\n"
    barArtProc.stdinEnabled = true
    barArtProc.command = ["python3", "-I", root.artScriptPath, "fetch"]
    barArtProc.running = true
  }

  onTrackArtUrlChanged: refreshBarArt()
  onBarArtActiveChanged: refreshBarArt()

  function syncVisualizerFromPopup(name, list) {
    if (Array.isArray(list) && list.length > 0) root.visualizerPresets = list
    if (name && String(name) !== "" && String(name) !== root.visualizerPreset) {
      root.visualizerPreset = String(name)
    }
  }

  function setVisualizer(name) {
    var target = String(name || "").trim()
    if (target === "") return
    root.visualizerPreset = target
    root.runVisCtl(["set-visualizer", target])
  }

  function stepVisualizer(delta) {
    var list = (root.visualizerPresets && root.visualizerPresets.length > 0)
      ? root.visualizerPresets
      : Visualizers.FALLBACK_PRESETS
    var idx = list.indexOf(root.visualizerPreset)
    if (idx < 0) idx = 0
    var step = delta < 0 ? -1 : 1
    var nextName = String(list[(idx + step + list.length) % list.length])
    root.setVisualizer(nextName)
    return nextName
  }

  function visualizerTooltip() {
    return root.safeTip(strings.t("tooltip.visualizerBar").arg(root.visualizerPreset))
  }

  function parseFrame(line) {
    var parts = String(line || "").trim().split(";")
    var out = []
    var sum = 0
    for (var i = 0; i < parts.length; i++) {
      var n = parseInt(parts[i], 10)
      if (isNaN(n)) continue
      var v = Math.max(0, Math.min(100, n)) / 100.0
      out.push(v)
      sum += v
    }
    if (out.length === 0) return
    root.bars = out
    root.count = out.length
    root.energy = sum / out.length
    root.frame += 1
    root.eqRunning = true
    root.requestEqPaint()
  }

  onBarForegroundChanged: requestEqPaint()
  onVerticalChanged: requestEqPaint()
  onVisualizerPresetChanged: {
    root.visState = ({ peaks: [] })
    root.requestEqPaint()
  }

  Component.onCompleted: {
    root.runVisCtl(["visualizers"])
    root.refreshBarArt()
  }

  Connections {
    target: Commons.Color
    function onAccentChanged() { root.requestEqPaint() }
  }

  Process {
    id: visProc
    running: false
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { root.visStdoutBuf += line }
    }
    onExited: {
      var raw = root.visStdoutBuf.trim()
      root.visStdoutBuf = ""
      if (raw !== "") {
        try {
          var obj = JSON.parse(raw)
          if (obj && obj.ok) {
            if (Array.isArray(obj.visualizers) && obj.visualizers.length > 0) {
              root.visualizerPresets = obj.visualizers
            }
            if (obj.visualizer && String(obj.visualizer) !== "" && !root.pendingVisArgs) {
              root.visualizerPreset = String(obj.visualizer)
            }
            if (obj.popupScale && String(obj.popupScale) !== "") {
              root.savedPopupScale = String(obj.popupScale)
            }
            if (obj.uiPrefs && typeof obj.uiPrefs === "object") {
              root.uiPrefs = obj.uiPrefs
            }
          }
        } catch (e) {}
      }
      if (root.pendingVisArgs) {
        var nextArgs = root.pendingVisArgs
        root.pendingVisArgs = null
        root.runVisCtl(nextArgs)
      }
    }
  }

  Process {
    id: barArtProc
    property string payload: ""
    running: false
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { root.barArtStdoutBuf += line }
    }
    onExited: {
      payload = ""
      stdinEnabled = false
      var raw = root.barArtStdoutBuf.trim()
      root.barArtStdoutBuf = ""
      var reqUrl = root.requestedBarArtUrl
      if (raw !== "" && root.barArtActive && reqUrl === root.trackArtUrl) {
        try {
          var obj = JSON.parse(raw)
          if (obj && obj.ok && obj.art && typeof obj.art === "object") {
            root.cachedBarArtUrl = String(obj.art[reqUrl] || "")
          }
        } catch (e) {}
      }
      if (root.pendingBarArtUrl !== "") {
        var nextUrl = root.pendingBarArtUrl
        root.pendingBarArtUrl = ""
        if (root.barArtActive && nextUrl === root.trackArtUrl && nextUrl !== reqUrl) {
          root.refreshBarArt()
        }
      }
    }
  }

  Process {
    id: eqProc
    running: root.barVisibleOnScreen && root.showBarVisualizer && root.visualizerPreset !== "None"
    command: ["python3", "-I", "-u", root.eqScriptPath]
    stdout: SplitParser {
      onRead: function(line) { root.parseFrame(line) }
    }
    onExited: {
      root.eqRunning = false
      if (root.barVisibleOnScreen && root.showBarVisualizer && root.visualizerPreset !== "None") restartTimer.restart()
    }
  }

  Timer {
    id: restartTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.barVisibleOnScreen && root.showBarVisualizer && root.visualizerPreset !== "None" && !eqProc.running) eqProc.running = true
    }
  }

  readonly property int verticalPadding: Commons.Style.space(6)
  readonly property var hostWindow: root.QsWindow ? root.QsWindow.window : null
  readonly property real barWindowWidth: (hostWindow && hostWindow.width > 0) ? hostWindow.width : 1920
  readonly property real configuredMaxTrack: {
    var p = root.barWidthPreset
    if (p === "compact") return Commons.Style.space(120)
    if (p === "medium") return Commons.Style.space(200)
    if (p === "wide") return Commons.Style.space(320)
    return Commons.Style.space(Math.max(80, Math.min(520, Number(root.setting("maxTrackWidth", 220)))))
  }

  // Dynamically measured free horizontal budget between this widget's siblings and neighboring bar sections
  property real measuredAvailWidth: 0
  readonly property real fallbackWidgetBudget: {
    var w = root.barWindowWidth
    // Standalone preview windows (e.g. omarchy agent look) use narrow test strips, not a full monitor bar
    if (w < 800) return root.configuredMaxTrack + Commons.Style.space(220)
    var ratio = w <= 1366 ? 0.24 : (w <= 1600 ? 0.27 : 0.30)
    return Math.max(Commons.Style.space(150), Math.floor(w * ratio))
  }
  readonly property real maxWidgetBudget: {
    var cap = root.fallbackWidgetBudget
    if (root.barWindowWidth >= 800 && root.measuredAvailWidth > 0) {
      return Math.max(Commons.Style.space(104), Math.min(root.measuredAvailWidth, Math.floor(root.barWindowWidth * 0.48)))
    }
    return cap
  }
  readonly property bool compactBar: root.maxWidgetBudget < Commons.Style.space(260)
  readonly property int leftPadding: Commons.Style.space(compactBar ? 6 : 10)
  readonly property int rightPadding: Commons.Style.space(compactBar ? 6 : 8)
  readonly property int rowSpacing: Commons.Style.space(compactBar ? 6 : 9)
  readonly property int visCols: {
    var base = Math.max(8, Math.min(22, root.count || 22))
    if (root.maxWidgetBudget < Commons.Style.space(210)) return Math.min(base, 10)
    if (root.maxWidgetBudget < Commons.Style.space(300)) return Math.min(base, 16)
    return base
  }
  readonly property int visColPitch: root.compactBar ? 3 : Math.max(3, Math.round(Commons.Style.space(4)))
  readonly property bool allowBarArt: root.showBarArt && barArt.ready && root.maxWidgetBudget >= Commons.Style.space(185)
  readonly property real fixedChromeWidth: {
    var visW = root.showBarVisualizer ? (root.visCols * root.visColPitch + 1) : 0
    var artW = root.allowBarArt ? barArtSlot.artSize : 0
    var gaps = (root.showBarVisualizer ? 2 : 0) + (root.allowBarArt ? 2 : 1)
    return root.leftPadding + root.rightPadding + visW + transportRow.implicitWidth + artW + gaps * root.rowSpacing
  }
  readonly property real maxTrackWidth: {
    var remaining = Math.floor(root.maxWidgetBudget - root.fixedChromeWidth)
    if (remaining < Commons.Style.space(44)) return 0
    return Math.min(root.configuredMaxTrack, remaining)
  }

  function detectBarSection() {
    var cfg = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : null
    if (cfg) {
      var names = ["left", "centerBegin", "center", "centerEnd", "right"]
      for (var i = 0; i < names.length; i++) {
        var arr = cfg[names[i]]
        if (!Array.isArray(arr)) continue
        for (var j = 0; j < arr.length; j++) {
          var item = arr[j]
          var id = (typeof item === "string") ? item : (item && item.id ? String(item.id) : "")
          if (id === root.moduleName) return names[i]
        }
      }
    }
    if (root.fixedEdge === "start") return "left"
    if (root.fixedEdge === "end") return "right"
    return "center"
  }

  function collectSectionBounds(node, container, barW, depth, out) {
    if (!node || depth > 3 || !node.visible) return
    var kids = node.children
    if (!kids || kids.length === 0) return
    for (var i = 0; i < kids.length; i++) {
      var ch = kids[i]
      if (!ch || !ch.visible || ch.width <= 1) continue
      // Skip full-bar wrappers and recurse into them to find actual section boxes
      if (ch.width >= barW - 32) {
        collectSectionBounds(ch, container, barW, depth + 1, out)
      } else {
        var pt = ch.mapToItem(container, 0, 0)
        if (pt && !isNaN(pt.x)) {
          var x1 = pt.x
          var x2 = pt.x + ch.width
          if (x1 < out.minX) out.minX = x1
          if (x2 > out.maxX) out.maxX = x2
          out.found = true
        }
      }
    }
  }

  function recomputeAvailableWidth() {
    if (root.vertical || !root.visible) return
    var win = root.hostWindow
    var barW = (win && win.width > 0) ? win.width : 0
    if (barW < 800) return

    // Walk up the scene graph to find the horizontal bar container holding Left / Center / Right sections
    var barContainer = null
    var anc = root.parent
    var hops = 0
    while (anc && hops < 12) {
      if (anc.width >= barW - 8 && anc.children && anc.children.length >= 2) {
        // Confirm it has at least one narrow section child (LeftModules / RightModules / CenterSections)
        var hasSection = false
        for (var k = 0; k < anc.children.length; k++) {
          var s = anc.children[k]
          if (s && s.visible && s.width > 1 && s.width < barW - 32) {
            hasSection = true
            break
          }
        }
        if (hasSection) {
          barContainer = anc
          break
        }
      }
      anc = anc.parent
      hops++
    }
    if (!barContainer) return

    var leftBox = null
    var rightBox = null
    var centerBounds = { found: false, minX: barW, maxX: 0 }
    var kids = barContainer.children
    for (var i = 0; i < kids.length; i++) {
      var c = kids[i]
      if (!c || !c.visible || c.width <= 1) continue
      if (c.width >= barW - 32) {
        collectSectionBounds(c, barContainer, barW, 0, centerBounds)
      } else {
        var pt = c.mapToItem(barContainer, 0, 0)
        if (!pt || isNaN(pt.x)) continue
        var cLeft = pt.x
        var cRight = pt.x + c.width
        if (cLeft <= Commons.Style.space(28) && (!leftBox || cLeft < leftBox.left)) {
          leftBox = { left: cLeft, right: cRight, width: c.width }
        } else if (cRight >= barW - Commons.Style.space(28) && (!rightBox || cRight > rightBox.right)) {
          rightBox = { left: cLeft, right: cRight, width: c.width }
        } else {
          // Beside-right CenterSections or standalone center group
          if (cLeft < centerBounds.minX) centerBounds.minX = cLeft
          if (cRight > centerBounds.maxX) centerBounds.maxX = cRight
          centerBounds.found = true
        }
      }
    }

    var sec = root.detectBarSection()
    var gap = Commons.Style.space(12)
    var myCurW = Math.max(0, root.width)
    var avail = 0

    if (sec === "left") {
      var leftStart = leftBox ? leftBox.left : Commons.Style.space(8)
      var otherLeft = leftBox ? Math.max(0, leftBox.width - myCurW) : 0
      var rightBarrier = centerBounds.found
        ? (centerBounds.minX - gap)
        : (rightBox ? (rightBox.left - gap) : (barW - Commons.Style.space(8)))
      avail = rightBarrier - leftStart - otherLeft
    } else if (sec === "right") {
      var rightEnd = rightBox ? rightBox.right : (barW - Commons.Style.space(8))
      var otherRight = rightBox ? Math.max(0, rightBox.width - myCurW) : 0
      var leftBarrier = centerBounds.found
        ? (centerBounds.maxX + gap)
        : (leftBox ? (leftBox.right + gap) : Commons.Style.space(8))
      avail = rightEnd - leftBarrier - otherRight
    } else {
      var lEdge = leftBox ? (leftBox.right + gap) : Commons.Style.space(8)
      var rEdge = rightBox ? (rightBox.left - gap) : (barW - Commons.Style.space(8))
      var span = Math.max(0, rEdge - lEdge)
      if (sec === "center") {
        var halfRoom = Math.max(0, Math.min(barW / 2 - lEdge, rEdge - barW / 2))
        span = Math.min(span, halfRoom * 2)
      }
      var otherCenter = centerBounds.found ? Math.max(0, (centerBounds.maxX - centerBounds.minX) - myCurW) : 0
      avail = span - otherCenter
    }

    var clamped = Math.max(Commons.Style.space(104), Math.floor(avail))
    if (root.measuredAvailWidth <= 0 || Math.abs(clamped - root.measuredAvailWidth) >= 4) {
      root.measuredAvailWidth = clamped
    }
  }

  onBarWindowWidthChanged: Qt.callLater(recomputeAvailableWidth)
  onVisibleChanged: if (visible) Qt.callLater(recomputeAvailableWidth)
  onFixedEdgeChanged: Qt.callLater(recomputeAvailableWidth)

  Connections {
    target: root.bar
    ignoreUnknownSignals: true
    function onLayoutConfigChanged() { Qt.callLater(root.recomputeAvailableWidth) }
  }

  Timer {
    id: layoutFitTimer
    interval: 1000
    repeat: true
    running: root.barVisibleOnScreen && !root.vertical
    triggeredOnStart: true
    onTriggered: root.recomputeAvailableWidth()
  }

  clip: true
  implicitWidth: root.vertical ? root.barSize : Math.min(root.maxWidgetBudget, contentRow.implicitWidth + leftPadding + rightPadding)
  implicitHeight: root.vertical ? (verticalCol.implicitHeight + verticalPadding * 2) : root.barSize

  // Horizontal bar layout
  Row {
    id: contentRow
    visible: !root.vertical
    x: {
      if (root.fixedEdge === "end") return Math.max(0, root.width - implicitWidth - root.rightPadding)
      if (root.fixedEdge === "center") return Math.max(0, Math.round((root.width - implicitWidth) / 2))
      return root.leftPadding
    }
    anchors.verticalCenter: parent.verticalCenter
    spacing: root.rowSpacing

    // Cliamp live audio visualizer (scales columns smoothly to fit any bar width)
    Canvas {
      id: rainCanvas
      visible: root.showBarVisualizer
      width: visible ? (root.visCols * root.visColPitch) : 0
      height: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      anchors.verticalCenter: parent.verticalCenter
      antialiasing: true

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            if (root.bar) root.bar.hideTooltip(root)
            root.toggleVisualizerMenu()
          } else if (mouse.button === Qt.MiddleButton) {
            root.stepVisualizer(1)
            if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
          } else root.togglePopup()
        }
        onWheel: function(wheel) {
          if (wheel.angleDelta.y === 0) return
          root.stepVisualizer(wheel.angleDelta.y > 0 ? -1 : 1)
          if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }

      onPaint: root.paintVisualizer(getContext("2d"), width, height, root.visCols, 7)
    }

    // Subtle divider between Rain EQ and transport controls
    Rectangle {
      visible: root.showBarVisualizer
      width: visible ? 1 : 0
      height: Commons.Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      color: Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.18)
    }

    // Back / Play-Pause / Skip transport controls (keep left-to-right playback order in RTL)
    Row {
      id: transportRow
      anchors.verticalCenter: parent.verticalCenter
      spacing: Commons.Style.space(root.compactBar ? 5 : 7)
      LayoutMirroring.enabled: false
      LayoutMirroring.childrenInherit: true

      Text {
        textFormat: Text.PlainText
        text: "\u{F04AE}"
        anchors.verticalCenter: parent.verticalCenter
        color: prevHover.containsMouse
          ? Commons.Color.accent
          : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, root.hasMedia ? 0.78 : 0.35)
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body + 1

        MouseArea {
          id: prevHover
          anchors.fill: parent
          anchors.margins: -Commons.Style.space(4)
          hoverEnabled: true
          cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: if (root.activePlayer && root.activePlayer.canGoPrevious) root.activePlayer.previous()
          onEntered: if (root.bar) root.bar.showTooltip(root, strings.t("tooltip.prev"))
          onExited: if (root.bar) root.bar.hideTooltip(root)
        }
      }

      Item {
        id: barPlayWrap
        readonly property int coreSize: Math.max(Commons.Style.space(18), Math.min(Commons.Style.space(22), root.barSize - Commons.Style.space(6)))
        width: coreSize + Commons.Style.space(4)
        height: coreSize + Commons.Style.space(4)
        anchors.verticalCenter: parent.verticalCenter

        // Soft illuminated accent halo ring
        Rectangle {
          anchors.centerIn: parent
          width: parent.width
          height: parent.height
          radius: width / 2
          color: Qt.rgba(
            Commons.Color.accent.r,
            Commons.Color.accent.g,
            Commons.Color.accent.b,
            playHover.containsMouse ? 0.42 : (root.isPlaying ? 0.34 : (root.hasMedia ? 0.24 : 0.14))
          )
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
        }

        // Solid illuminated accent circular button
        Rectangle {
          anchors.centerIn: parent
          width: barPlayWrap.coreSize
          height: barPlayWrap.coreSize
          radius: width / 2
          color: playHover.containsMouse
            ? Qt.lighter(Commons.Color.accent, 1.12)
            : (root.hasMedia
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45))
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.isPlaying ? "\u{F03E4}" : "\u{F040A}"
            color: Commons.Color.background
            font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
            font.pixelSize: Commons.Style.font.bodySmall + 1
          }
        }

        MouseArea {
          id: playHover
          anchors.fill: parent
          anchors.margins: -Commons.Style.space(2)
          hoverEnabled: true
          cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: if (root.activePlayer) root.activePlayer.togglePlaying()
          onEntered: if (root.bar) root.bar.showTooltip(root, root.isPlaying ? strings.t("tooltip.pause") : strings.t("tooltip.play"))
          onExited: if (root.bar) root.bar.hideTooltip(root)
        }
      }

      Text {
        textFormat: Text.PlainText
        text: "\u{F04AD}"
        anchors.verticalCenter: parent.verticalCenter
        color: nextHover.containsMouse
          ? Commons.Color.accent
          : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, root.hasMedia ? 0.78 : 0.35)
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body + 1

        MouseArea {
          id: nextHover
          anchors.fill: parent
          anchors.margins: -Commons.Style.space(4)
          hoverEnabled: true
          cursorShape: root.hasMedia ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: if (root.activePlayer && root.activePlayer.canGoNext) root.activePlayer.next()
          onEntered: if (root.bar) root.bar.showTooltip(root, strings.t("tooltip.next"))
          onExited: if (root.bar) root.bar.hideTooltip(root)
        }
      }
    }

    // Compact rounded album art thumbnail in the bar (hidden cleanly when unavailable, disabled, or bar is ultra-tight)
    Item {
      id: barArtSlot
      readonly property int artSize: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      visible: root.allowBarArt
      width: visible ? artSize : 0
      height: artSize
      anchors.verticalCenter: parent.verticalCenter

      AlbumArt {
        id: barArt
        width: barArtSlot.artSize
        height: barArtSlot.artSize
        artUrl: root.cachedBarArtUrl
        activeLoad: root.barArtActive
        cornerRadius: Math.min(Commons.Style.space(5), Math.round(barArtSlot.artSize * 0.24))
        showFallback: false
        borderWidth: 1
        borderColor: root.isPlaying
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
          : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.22)
        cacheImage: false
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            if (root.bar) root.bar.hideTooltip(root)
            root.toggleBarMenu()
          } else root.togglePopup()
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.hasMedia ? root.safeTip(root.displayTrack) : strings.t("tooltip.openPopup"))
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }
    }

    // Clickable Now Playing track title + artist (scales to available bar space; scrolls while playing, elides cleanly when paused)
    Item {
      id: scrollClip
      visible: root.maxTrackWidth >= Commons.Style.space(44)
      width: visible ? Math.min(root.maxTrackWidth, trackMeasure.implicitWidth) : 0
      height: trackMeasure.implicitHeight
      clip: true
      anchors.verticalCenter: parent.verticalCenter

      // Hidden unclipped metric so scrollClip.width & marquee know the true text width
      Text {
        id: trackMeasure
        visible: false
        textFormat: Text.PlainText
        text: (root.hasMedia && root.displayTrack !== "") ? root.displayTrack : strings.t("app.name")
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body
      }

      Text {
        id: trackLabel
        textFormat: Text.PlainText
        text: trackMeasure.text
        color: trackHover.containsMouse || root.popupOpen
          ? Commons.Color.accent
          : (root.hasMedia
              ? root.barForeground
              : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.58))
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body
        anchors.verticalCenter: parent.verticalCenter

        readonly property bool needsScroll: trackMeasure.implicitWidth > scrollClip.width + 1
        readonly property bool marqueeActive: needsScroll
          && root.scrollBarTitle
          && root.isPlaying
          && root.barVisibleOnScreen
          && !root.popupOpen
          && !root.vertical
          && !Commons.Style.reduceMotion

        width: marqueeActive ? trackMeasure.implicitWidth : scrollClip.width
        elide: marqueeActive ? Text.ElideNone : Text.ElideRight

        NumberAnimation on x {
          running: trackLabel.marqueeActive
          onRunningChanged: if (!running) trackLabel.x = 0
          loops: Animation.Infinite
          duration: Commons.Style.duration(Math.max(6000, (scrollClip.width + trackMeasure.implicitWidth) * 20))
          from: scrollClip.width
          to: -trackMeasure.implicitWidth
          easing.type: Easing.Linear
        }
      }

      MouseArea {
        id: trackHover
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            if (root.bar) root.bar.hideTooltip(root)
            root.toggleBarMenu()
          } else root.togglePopup()
        }
        onWheel: function(wheel) {
          if (!root.activePlayer) return
          if (wheel.angleDelta.y > 0 && root.activePlayer.canGoPrevious) root.activePlayer.previous()
          else if (wheel.angleDelta.y < 0 && root.activePlayer.canGoNext) root.activePlayer.next()
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.hasMedia ? root.safeTip(root.displayTrack) : strings.t("tooltip.openPopup"))
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }
    }
  }

  // Vertical bar layout (compact Rain EQ + Play/Pause icon)
  Column {
    id: verticalCol
    visible: root.vertical
    anchors.horizontalCenter: parent.horizontalCenter
    y: {
      if (root.fixedEdge === "end") return Math.max(0, root.height - implicitHeight - root.verticalPadding)
      if (root.fixedEdge === "center") return Math.round((root.height - implicitHeight) / 2)
      return root.verticalPadding
    }
    spacing: Commons.Style.space(6)

    Canvas {
      id: verticalRainCanvas
      visible: root.showBarVisualizer
      width: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      height: visible ? Commons.Style.space(22) : 0
      anchors.horizontalCenter: parent.horizontalCenter
      antialiasing: true

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) {
            if (root.bar) root.bar.hideTooltip(root)
            root.toggleVisualizerMenu()
          } else if (mouse.button === Qt.MiddleButton) {
            root.stepVisualizer(1)
            if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
          } else root.togglePopup()
        }
        onWheel: function(wheel) {
          if (wheel.angleDelta.y === 0) return
          root.stepVisualizer(wheel.angleDelta.y > 0 ? -1 : 1)
          if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.visualizerTooltip())
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }

      onPaint: root.paintVisualizer(getContext("2d"), width, height, 6, 6)
    }

    Rectangle {
      visible: root.showBarVisualizer
      width: Commons.Style.space(12)
      height: visible ? 1 : 0
      anchors.horizontalCenter: parent.horizontalCenter
      color: Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.18)
    }

    Item {
      id: verticalPlayWrap
      readonly property int coreSize: Math.max(Commons.Style.space(18), Math.min(Commons.Style.space(22), root.barSize - Commons.Style.space(6)))
      width: coreSize + Commons.Style.space(4)
      height: coreSize + Commons.Style.space(4)
      anchors.horizontalCenter: parent.horizontalCenter

      Rectangle {
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
        radius: width / 2
        color: Qt.rgba(
          Commons.Color.accent.r,
          Commons.Color.accent.g,
          Commons.Color.accent.b,
          verticalPlayHover.containsMouse || root.popupOpen ? 0.42 : (root.isPlaying ? 0.34 : (root.hasMedia ? 0.24 : 0.14))
        )
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
      }

      Rectangle {
        anchors.centerIn: parent
        width: verticalPlayWrap.coreSize
        height: verticalPlayWrap.coreSize
        radius: width / 2
        color: verticalPlayHover.containsMouse || root.popupOpen
          ? Qt.lighter(Commons.Color.accent, 1.12)
          : (root.hasMedia
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45))
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.isPlaying ? "\u{F03E4}" : "\u{F040A}"
          color: Commons.Color.background
          font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
          font.pixelSize: Commons.Style.font.bodySmall + 1
        }
      }

      MouseArea {
        id: verticalPlayHover
        anchors.fill: parent
        anchors.margins: -Commons.Style.space(2)
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) root.togglePopup()
          else if (root.activePlayer) root.activePlayer.togglePlaying()
          else root.togglePopup()
        }
        onWheel: function(wheel) {
          if (!root.activePlayer) return
          if (wheel.angleDelta.y > 0 && root.activePlayer.canGoPrevious) root.activePlayer.previous()
          else if (wheel.angleDelta.y < 0 && root.activePlayer.canGoNext) root.activePlayer.next()
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.hasMedia ? root.safeTip(root.displayTrack) : strings.t("tooltip.openPopup"))
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }
    }
  }

  QtObject {
    id: visMenuOwner
    function close() { root.visualizerMenuOpen = false }
  }

  QtObject {
    id: barMenuOwner
    function close() { root.barMenuOpen = false }
  }

  // Right-click options menu on the song title (Open Cliamp + Popup window scale presets)
  PopupCard {
    id: barOptionsMenu
    anchorItem: root.vertical ? verticalPlayWrap : (scrollClip.visible ? scrollClip : (barArtSlot.visible ? barArtSlot : root))
    bar: root.bar
    owner: barMenuOwner
    open: root.barMenuOpen
    padding: Commons.Style.space(8)
    contentWidth: barOptionsMenu.fittedContentWidth(Commons.Style.space(224))
    contentHeight: barOptionsMenu.fittedContentHeight(barMenuCol.implicitHeight)
    borderSpec: Commons.Border.flat(
      Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42),
      1
    )

    Column {
      id: barMenuCol
      width: parent.width
      spacing: Commons.Style.space(3)
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      // Open Cliamp TUI
      Rectangle {
        width: parent.width
        height: Commons.Style.space(30)
        radius: Math.max(4, Commons.Style.cornerRadius - 2)
        color: openTuiArea.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : "transparent"

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(8)
          anchors.rightMargin: Commons.Style.space(8)
          spacing: Commons.Style.space(8)

          Text {
            width: Commons.Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F018D}"
            color: openTuiArea.containsMouse
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.80)
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("menu.openCliamp")
            color: openTuiArea.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: openTuiArea.containsMouse
          }
        }

        MouseArea {
          id: openTuiArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openFullTui()
        }
      }

      // Open Plugin Settings
      Rectangle {
        width: parent.width
        height: Commons.Style.space(30)
        radius: Math.max(4, Commons.Style.cornerRadius - 2)
        color: openSetArea.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : "transparent"

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(8)
          anchors.rightMargin: Commons.Style.space(8)
          spacing: Commons.Style.space(8)

          Text {
            width: Commons.Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0493}"
            color: openSetArea.containsMouse
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.80)
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("menu.settings")
            color: openSetArea.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: openSetArea.containsMouse
          }
        }

        MouseArea {
          id: openSetArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openSettingsFromBar()
        }
      }

      // Quick jump to Accounts & Agent-Assisted Setup
      Rectangle {
        width: parent.width
        height: Commons.Style.space(30)
        radius: Math.max(4, Commons.Style.cornerRadius - 2)
        color: openAcctArea.containsMouse
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
          : "transparent"

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(8)
          anchors.rightMargin: Commons.Style.space(8)
          spacing: Commons.Style.space(8)

          Text {
            width: Commons.Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F06A9}"
            color: openAcctArea.containsMouse
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.80)
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("menu.accountsSetup")
            color: openAcctArea.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: openAcctArea.containsMouse
          }
        }

        MouseArea {
          id: openAcctArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.openAccountsFromBar()
        }
      }
    }
  }

  VisualizerMenu {
    id: visualizerMenu
    anchorItem: root.vertical ? verticalRainCanvas : rainCanvas
    bar: root.bar
    owner: visMenuOwner
    strings: strings
    open: root.visualizerMenuOpen
    popupScale: root.popupScalePreset
    activePreset: root.visualizerPreset
    presets: root.visualizerPresets
    onPresetSelected: function(name) { root.setVisualizer(name) }
  }

  CliampPopup {
    id: cliampPopup
    anchorItem: root
    bar: root.bar
    owner: root
    strings: strings
    open: root.popupOpen
    popupScale: root.popupScalePreset
    tabStyle: root.tabStyle
    showBarArtPref: root.showBarArt
    showBarVisualizerPref: root.showBarVisualizer
    scrollBarTitlePref: root.scrollBarTitle
    barWidthPresetPref: root.barWidthPreset
    mprisTitle: root.popupPlayer ? String(root.popupPlayer.trackTitle || "") : ""
    mprisArtist: root.popupPlayer ? String(root.popupPlayer.trackArtist || "") : ""
    mprisAlbum: root.popupPlayer ? String(root.popupPlayer.trackAlbum || "") : ""
    mprisArtUrl: root.popupPlayer ? String(root.popupPlayer.trackArtUrl || "") : ""
    mprisPlaying: root.popupPlayer !== null && root.popupPlayer.playbackState === MprisPlaybackState.Playing
  }
}
