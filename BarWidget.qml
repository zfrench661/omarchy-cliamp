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
  property string visualizerPreset: "Rain"
  property var visualizerPresets: Visualizers.FALLBACK_PRESETS
  property var visState: ({ peaks: [] })
  property string visStdoutBuf: ""
  property var pendingVisArgs: null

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

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property bool opened: popupOpen || visualizerMenuOpen

  function open() {
    visualizerMenuOpen = false
    popupOpen = true
  }

  function close() {
    popupOpen = false
    visualizerMenuOpen = false
  }

  function togglePopup() {
    visualizerMenuOpen = false
    popupOpen = !popupOpen
  }

  function toggleVisualizerMenu() {
    popupOpen = false
    visualizerMenuOpen = !visualizerMenuOpen
  }

  function openFullTui() {
    popupOpen = false
    visualizerMenuOpen = false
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
  readonly property bool showBarArt: root.setting("showBarArt", true) !== false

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

  Component.onCompleted: root.runVisCtl(["visualizers"])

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
    id: eqProc
    running: root.barVisibleOnScreen && root.visualizerPreset !== "None"
    command: ["python3", "-u", root.eqScriptPath]
    stdout: SplitParser {
      onRead: function(line) { root.parseFrame(line) }
    }
    onExited: {
      root.eqRunning = false
      if (root.barVisibleOnScreen && root.visualizerPreset !== "None") restartTimer.restart()
    }
  }

  Timer {
    id: restartTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.barVisibleOnScreen && root.visualizerPreset !== "None" && !eqProc.running) eqProc.running = true
    }
  }

  readonly property int leftPadding: Commons.Style.space(12)
  readonly property int rightPadding: Commons.Style.space(8)
  readonly property int verticalPadding: Commons.Style.space(6)
  readonly property var hostWindow: root.QsWindow ? root.QsWindow.window : null
  readonly property real configuredMaxTrack: Commons.Style.space(Math.max(120, Math.min(520, Number(root.setting("maxTrackWidth", 280)))))
  readonly property real maxTrackWidth: {
    var win = root.hostWindow
    var barW = (win && win.width > 0) ? win.width : 1920
    var viewportCap = Math.max(Commons.Style.space(140), Math.floor(barW * 0.26))
    return Math.min(configuredMaxTrack, viewportCap)
  }

  implicitWidth: root.vertical ? root.barSize : (contentRow.implicitWidth + leftPadding + rightPadding)
  implicitHeight: root.vertical ? (verticalCol.implicitHeight + verticalPadding * 2) : root.barSize

  // Horizontal bar layout
  Row {
    id: contentRow
    visible: !root.vertical
    x: {
      if (root.fixedEdge === "end") return Math.max(0, root.width - implicitWidth - root.rightPadding)
      if (root.fixedEdge === "center") return Math.round((root.width - implicitWidth) / 2)
      return root.leftPadding
    }
    anchors.verticalCenter: parent.verticalCenter
    spacing: Commons.Style.space(10)

    // Cliamp live audio visualizer (supports all Cliamp presets; scroll or middle-click to cycle)
    Canvas {
      id: rainCanvas
      width: root.count * Math.max(3, Math.round(Commons.Style.space(4)))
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

      onPaint: root.paintVisualizer(getContext("2d"), width, height, root.count, 7)
    }

    // Subtle divider between Rain EQ and transport controls
    Rectangle {
      width: 1
      height: Commons.Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      color: Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.18)
    }

    // Back / Play-Pause / Skip transport controls (keep left-to-right playback order in RTL)
    Row {
      id: transportRow
      anchors.verticalCenter: parent.verticalCenter
      spacing: Commons.Style.space(8)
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

    // Compact rounded album art thumbnail in the bar (hidden cleanly when unavailable or disabled)
    Item {
      id: barArtSlot
      readonly property int artSize: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      visible: root.showBarArt && barArt.ready
      width: artSize
      height: artSize
      anchors.verticalCenter: parent.verticalCenter

      AlbumArt {
        id: barArt
        width: barArtSlot.artSize
        height: barArtSlot.artSize
        artUrl: root.trackArtUrl
        activeLoad: root.barVisibleOnScreen && root.showBarArt && !root.vertical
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
          if (mouse.button === Qt.RightButton) root.openFullTui()
          else root.togglePopup()
        }
        onEntered: if (root.bar) root.bar.showTooltip(root, root.hasMedia ? root.safeTip(root.displayTrack) : strings.t("tooltip.openPopup"))
        onExited: if (root.bar) root.bar.hideTooltip(root)
      }
    }

    // Clickable Now Playing track title + artist (opens Cliamp switcher popup)
    Item {
      id: scrollClip
      visible: true
      width: Math.min(root.maxTrackWidth, trackLabel.implicitWidth)
      height: trackLabel.implicitHeight
      clip: true
      anchors.verticalCenter: parent.verticalCenter

      Text {
        id: trackLabel
        textFormat: Text.PlainText
        text: (root.hasMedia && root.displayTrack !== "") ? root.displayTrack : strings.t("app.name")
        color: trackHover.containsMouse || root.popupOpen
          ? Commons.Color.accent
          : (root.hasMedia
              ? root.barForeground
              : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.58))
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body
        anchors.verticalCenter: parent.verticalCenter

        property bool needsScroll: implicitWidth > scrollClip.width

        NumberAnimation on x {
          running: trackLabel.needsScroll
            && root.isPlaying
            && root.barVisibleOnScreen
            && !root.popupOpen
            && !root.vertical
            && !Commons.Style.reduceMotion
          onRunningChanged: if (!running) trackLabel.x = 0
          loops: Animation.Infinite
          duration: Commons.Style.duration(Math.max(6000, (scrollClip.width + trackLabel.implicitWidth) * 20))
          from: scrollClip.width
          to: -trackLabel.implicitWidth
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
          if (mouse.button === Qt.RightButton) root.openFullTui()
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
      width: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      height: Commons.Style.space(22)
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
      width: Commons.Style.space(12)
      height: 1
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

  VisualizerMenu {
    id: visualizerMenu
    anchorItem: root.vertical ? verticalRainCanvas : rainCanvas
    bar: root.bar
    owner: visMenuOwner
    strings: strings
    open: root.visualizerMenuOpen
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
    mprisTitle: root.popupPlayer ? String(root.popupPlayer.trackTitle || "") : ""
    mprisArtist: root.popupPlayer ? String(root.popupPlayer.trackArtist || "") : ""
    mprisAlbum: root.popupPlayer ? String(root.popupPlayer.trackAlbum || "") : ""
    mprisArtUrl: root.popupPlayer ? String(root.popupPlayer.trackArtUrl || "") : ""
    mprisPlaying: root.popupPlayer !== null && root.popupPlayer.playbackState === MprisPlaybackState.Playing
  }
}
