import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons as Commons
import qs.Ui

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

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property bool opened: popupOpen

  function open() {
    popupOpen = true
  }

  function close() {
    popupOpen = false
  }

  function togglePopup() {
    popupOpen = !popupOpen
  }

  function openFullTui() {
    popupOpen = false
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

  function paintRain(ctx, canvasWidth, canvasHeight, cols, rows) {
    ctx.clearRect(0, 0, canvasWidth, canvasHeight)
    if (cols <= 0 || rows <= 0) return

    var colPitch = canvasWidth / cols
    var barW = Math.max(1.5, Math.min(2.5, colPitch * 0.52))
    var rowH = canvasHeight / rows
    var tick = Math.floor(root.frame / 2)

    var fg = root.barForeground
    var acc = Commons.Color.accent

    var headCol = Qt.rgba(Math.min(1, fg.r * 1.08), Math.min(1, fg.g * 1.08), Math.min(1, fg.b * 1.08), 0.98)
    var bodyCol = Qt.rgba(acc.r, acc.g, acc.b, 0.86)
    var tailCol = Qt.rgba(
      Math.min(1, (fg.r + acc.r) * 0.5),
      Math.min(1, (fg.g + acc.g) * 0.55),
      Math.min(1, (fg.b + acc.b) * 0.55),
      0.44
    )
    var baseCol = Qt.rgba(acc.r, acc.g, acc.b, 0.18)

    for (var c = 0; c < cols; c++) {
      var srcIdx = root.bars && root.bars.length > 0
        ? Math.min(root.bars.length - 1, Math.floor(c * root.bars.length / cols))
        : c
      var level = (root.bars && srcIdx < root.bars.length) ? Number(root.bars[srcIdx] || 0) : 0
      var effLevel = root.energy > 0.015 ? Math.max(0.22, Math.min(1.0, level * 1.15)) : 0.16

      var seed = (c * 7919 + 104729) >>> 0
      var speed = 1 + (seed % 2)
      var dropLen = 3 + (Math.floor(seed / 7) % 2)
      var cycleLen = rows + 2
      var offset1 = Math.floor(seed / 13) % cycleLen
      var offset2 = (offset1 + Math.floor(cycleLen / 2)) % cycleLen
      var pos1 = (Math.floor(tick / speed) + offset1) % cycleLen
      var pos2 = (Math.floor(tick / speed) + offset2) % cycleLen

      var x = c * colPitch + Math.max(0, (colPitch - barW) * 0.5)
      var drewInCol = false

      for (var r = 0; r < rows; r++) {
        var rowNorm = (rows - 1 - r) / rows
        if (rowNorm >= effLevel) continue

        var d1 = pos1 - r
        var d2 = (effLevel > 0.45) ? (pos2 - r) : -1
        var dist = (d1 >= 0 && d1 < dropLen) ? d1 : ((d2 >= 0 && d2 < dropLen) ? d2 : -1)

        var y = Math.round(r * rowH)
        if (dist === 0) {
          ctx.fillStyle = headCol
          ctx.fillRect(x, y, barW, Math.max(2, Math.ceil(rowH)))
          drewInCol = true
        } else if (dist === 1) {
          ctx.fillStyle = bodyCol
          ctx.fillRect(x, y, barW, Math.max(2, Math.floor(rowH)))
          drewInCol = true
        } else if (dist >= 2 && dist < dropLen) {
          ctx.fillStyle = tailCol
          ctx.fillRect(x, y + 1, Math.max(1, barW * 0.75), Math.max(1, Math.floor(rowH * 0.65)))
          drewInCol = true
        }
      }

      if (!drewInCol) {
        ctx.fillStyle = baseCol
        ctx.fillRect(x, Math.round((rows - 1) * rowH) + 1, barW, 1.5)
      }
    }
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

  Connections {
    target: Commons.Color
    function onAccentChanged() { root.requestEqPaint() }
  }

  Process {
    id: eqProc
    running: root.barVisibleOnScreen
    command: ["python3", "-u", root.eqScriptPath]
    stdout: SplitParser {
      onRead: function(line) { root.parseFrame(line) }
    }
    onExited: {
      root.eqRunning = false
      if (root.barVisibleOnScreen) restartTimer.restart()
    }
  }

  Timer {
    id: restartTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.barVisibleOnScreen && !eqProc.running) eqProc.running = true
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

    // Cliamp "Rain" visualizer: falling head/body/tail rain streaks capped by live audio band levels
    Canvas {
      id: rainCanvas
      width: root.count * Math.max(3, Math.round(Commons.Style.space(4)))
      height: Math.max(Commons.Style.space(16), root.barSize - Commons.Style.space(6))
      anchors.verticalCenter: parent.verticalCenter
      antialiasing: false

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

      onPaint: root.paintRain(getContext("2d"), width, height, root.count, 7)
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

      Text {
        textFormat: Text.PlainText
        text: root.isPlaying ? "\u{F03E4}" : "\u{F040A}"
        anchors.verticalCenter: parent.verticalCenter
        color: playHover.containsMouse
          ? Commons.Color.accent
          : (root.hasMedia ? root.barForeground : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.38))
        font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
        font.pixelSize: Commons.Style.font.body + 2

        MouseArea {
          id: playHover
          anchors.fill: parent
          anchors.margins: -Commons.Style.space(4)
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
      antialiasing: false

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

      onPaint: root.paintRain(getContext("2d"), width, height, 6, 6)
    }

    Rectangle {
      width: Commons.Style.space(12)
      height: 1
      anchors.horizontalCenter: parent.horizontalCenter
      color: Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.18)
    }

    Text {
      textFormat: Text.PlainText
      text: root.isPlaying ? "\u{F03E4}" : "\u{F040A}"
      anchors.horizontalCenter: parent.horizontalCenter
      color: verticalPlayHover.containsMouse || root.popupOpen
        ? Commons.Color.accent
        : (root.hasMedia ? root.barForeground : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.45))
      font.family: root.bar ? root.bar.fontFamily : Commons.Style.font.family
      font.pixelSize: Commons.Style.font.body + 2

      MouseArea {
        id: verticalPlayHover
        anchors.fill: parent
        anchors.margins: -Commons.Style.space(4)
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
