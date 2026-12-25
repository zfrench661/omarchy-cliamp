import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons as Commons

PopupWindow {
  id: popup

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property var strings: null
  property bool open: false

  // Live fallback info from MPRIS in BarWidget
  property string mprisTitle: ""
  property string mprisArtist: ""
  property bool mprisPlaying: false

  function urlToLocalPath(url) {
    var s = String(url || "")
    if (s.indexOf("file://") === 0) s = s.slice(7)
    try {
      return decodeURIComponent(s)
    } catch (e) {
      return s
    }
  }

  readonly property string ctlScript: urlToLocalPath(Qt.resolvedUrl("cliamp_ctl.py"))

  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property var popupScreen: anchorWindow ? anchorWindow.screen : null
  readonly property var coordinatorKey: owner || popup
  readonly property int cardMargin: Commons.Style.gapsOut

  // State from cliamp IPC
  property string playState: "stopped"
  property string snapTitle: ""
  property string snapArtist: ""
  property int currentIndex: -1
  property bool shuffleOn: false
  property string repeatMode: "Off"
  property var queueItems: []

  // Active top tab: "queue" | "spotify" | "local" | "navidrome" | "cliamp" | "ytmusic"
  property string activeTab: "queue"
  property bool tabPickedByUser: false

  // Navidrome sub-tab: "artists" | "albums" | "playlists"
  property string navSubTab: "artists"

  // Cached collections
  property var playlistsByProvider: ({})
  property var navArtists: null
  property var navAlbums: null

  // Drill-down state:
  //   mode: "" | "playlist" | "artist" | "album"
  //   For Artist -> Album -> Tracks, we remember artistId/artistName so Back returns to that artist's albums.
  property string drillMode: ""
  property string drillProvider: ""
  property string drillId: ""
  property string drillName: ""
  property string drillParentArtistId: ""
  property string drillParentArtistName: ""
  property var drillArtistAlbums: []
  property var drillTracks: []

  property bool loadingSnap: false
  property bool loadingList: false
  property string errorText: ""

  readonly property bool isPlaying: playState === "playing" || (playState === "" && mprisPlaying)
  readonly property string shownTitle: snapTitle !== "" ? snapTitle : mprisTitle
  readonly property string shownArtist: snapArtist !== "" ? snapArtist : mprisArtist
  readonly property bool inDrillDown: activeTab !== "queue" && drillMode !== ""
  readonly property bool showNavSubTabs: activeTab === "navidrome" && !inDrillDown

  // Row kind currently displayed in ListView: "track" | "playlist" | "artist" | "album"
  readonly property string currentRowKind: {
    if (activeTab === "queue") return "track"
    if (drillMode === "playlist" || drillMode === "album") return "track"
    if (drillMode === "artist") return "album"
    if (activeTab === "navidrome") {
      if (navSubTab === "artists") return "artist"
      if (navSubTab === "albums") return "album"
    }
    return "playlist"
  }

  readonly property var currentListModel: {
    if (activeTab === "queue") return queueItems || []
    if (drillMode === "playlist" || drillMode === "album") return drillTracks || []
    if (drillMode === "artist") return drillArtistAlbums || []
    if (activeTab === "navidrome") {
      if (navSubTab === "artists") return navArtists || []
      if (navSubTab === "albums") return navAlbums || []
    }
    return playlistsByProvider[activeTab] || []
  }

  function tr(key, fallback) {
    return strings ? strings.t(key) : (fallback || key)
  }

  function trn(key, count, fallback) {
    return strings ? strings.tn(key, count) : (fallback || key)
  }

  function close() {
    if (owner && "close" in owner) owner.close()
    else popup.open = false
  }

  function openFullTui() {
    popup.close()
    var cmd = "if [ -x \"$HOME/.local/bin/cliamp-open\" ]; then exec \"$HOME/.local/bin/cliamp-open\"; else exec omarchy-launch-tui --title=cliamp cliamp; fi"
    if (bar && typeof bar.run === "function") {
      bar.run(cmd)
    } else {
      Quickshell.execDetached(["sh", "-c", cmd])
    }
  }

  function clearDrill() {
    drillMode = ""
    drillProvider = ""
    drillId = ""
    drillName = ""
    drillParentArtistId = ""
    drillParentArtistName = ""
    drillArtistAlbums = []
    drillTracks = []
  }

  function stepBack() {
    errorText = ""
    if (drillMode === "album" && drillParentArtistId !== "") {
      // Return from an artist's album tracks back to that artist's album list
      drillMode = "artist"
      drillId = drillParentArtistId
      drillName = drillParentArtistName
      drillTracks = []
      if (drillArtistAlbums.length === 0) {
        runCtl("artist-albums", drillId, ["artist-albums", drillProvider, drillId])
      }
      return
    }
    clearDrill()
  }

  // Run a single cliamp_ctl.py call; queued if another call is in flight
  property var pendingOp: null
  property string runningKind: ""
  property string runningTag: ""
  property string stdoutBuf: ""

  function runCtl(kind, tag, args) {
    if (ctlProc.running) {
      pendingOp = { kind: kind, tag: tag, args: args }
      return
    }
    runningKind = kind
    runningTag = tag
    stdoutBuf = ""
    if (kind === "snapshot" || kind === "action") loadingSnap = true
    else loadingList = true
    ctlProc.command = ["python3", "-I", ctlScript].concat(args)
    ctlProc.running = true
  }

  function applySnapshot(obj) {
    playState = String(obj.state || "stopped")
    snapTitle = String(obj.title || "")
    snapArtist = String(obj.artist || "")
    currentIndex = (obj.index !== undefined && obj.index !== null) ? Number(obj.index) : -1
    shuffleOn = !!obj.shuffle
    repeatMode = String(obj.repeat || "Off")
    queueItems = Array.isArray(obj.queue) ? obj.queue : []

    if (!tabPickedByUser && activeTab === "queue" && queueItems.length === 0) {
      selectTab("spotify", false)
    }
  }

  function loadNavSubTab(sub, forceRefresh) {
    if (sub === "artists") {
      if (forceRefresh || navArtists === null) {
        var args = ["artists", "navidrome"]
        if (forceRefresh) args.push("--refresh")
        runCtl("artists", "navidrome", args)
      }
    } else if (sub === "albums") {
      if (forceRefresh || navAlbums === null) {
        var args2 = ["albums", "navidrome"]
        if (forceRefresh) args2.push("--refresh")
        runCtl("albums", "navidrome", args2)
      }
    } else {
      if (forceRefresh || !playlistsByProvider["navidrome"]) {
        var args3 = ["playlists", "navidrome"]
        if (forceRefresh) args3.push("--refresh")
        runCtl("playlists", "navidrome", args3)
      }
    }
  }

  function selectNavSubTab(sub) {
    navSubTab = sub
    clearDrill()
    errorText = ""
    loadNavSubTab(sub, false)
  }

  function selectTab(tab, userInitiated) {
    if (userInitiated) tabPickedByUser = true
    activeTab = tab
    clearDrill()
    errorText = ""
    if (tab === "queue") {
      if (queueItems.length === 0) runCtl("snapshot", "snap", ["snapshot"])
    } else if (tab === "navidrome") {
      loadNavSubTab(navSubTab, false)
    } else {
      if (!playlistsByProvider[tab]) {
        runCtl("playlists", tab, ["playlists", tab])
      }
    }
  }

  function openPlaylistTracks(provider, pid, pname) {
    clearDrill()
    drillMode = "playlist"
    drillProvider = provider
    drillId = pid
    drillName = pname
    errorText = ""
    runCtl("tracks", pid, ["tracks", provider, pid])
  }

  function openArtistAlbums(provider, aid, aname) {
    clearDrill()
    drillMode = "artist"
    drillProvider = provider
    drillId = aid
    drillName = aname
    drillParentArtistId = aid
    drillParentArtistName = aname
    errorText = ""
    runCtl("artist-albums", aid, ["artist-albums", provider, aid])
  }

  function openAlbumTracks(provider, albumId, albumName, keepArtistParent) {
    var parentId = keepArtistParent ? drillParentArtistId : ""
    var parentName = keepArtistParent ? drillParentArtistName : ""
    var savedAlbums = keepArtistParent ? drillArtistAlbums : []
    clearDrill()
    drillMode = "album"
    drillProvider = provider
    drillId = albumId
    drillName = albumName
    drillParentArtistId = parentId
    drillParentArtistName = parentName
    drillArtistAlbums = savedAlbums
    errorText = ""
    runCtl("album-tracks", albumId, ["album-tracks", provider, albumId])
  }

  function playPlaylist(provider, pid, trackIndex) {
    errorText = ""
    var args = ["play-playlist", provider, pid]
    if (trackIndex !== undefined && trackIndex !== null && trackIndex >= 0) {
      args.push(String(trackIndex))
    }
    tabPickedByUser = true
    runCtl("action", "play-source", args)
  }

  function playAlbum(provider, albumId, trackIndex) {
    errorText = ""
    var args = ["play-album", provider, albumId]
    if (trackIndex !== undefined && trackIndex !== null && trackIndex >= 0) {
      args.push(String(trackIndex))
    }
    tabPickedByUser = true
    runCtl("action", "play-source", args)
  }

  function playQueueIndex(idx) {
    errorText = ""
    runCtl("action", "play-queue", ["play-queue", String(idx)])
  }

  function refreshCurrent() {
    errorText = ""
    if (activeTab === "queue") {
      runCtl("snapshot", "snap", ["snapshot"])
    } else if (drillMode === "playlist") {
      runCtl("tracks", drillId, ["tracks", drillProvider, drillId])
    } else if (drillMode === "artist") {
      runCtl("artist-albums", drillId, ["artist-albums", drillProvider, drillId])
    } else if (drillMode === "album") {
      runCtl("album-tracks", drillId, ["album-tracks", drillProvider, drillId])
    } else if (activeTab === "navidrome") {
      loadNavSubTab(navSubTab, true)
    } else {
      runCtl("playlists", activeTab, ["playlists", activeTab, "--refresh"])
    }
  }

  Process {
    id: ctlProc
    running: false
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { popup.stdoutBuf += line }
    }
    onExited: {
      popup.loadingSnap = false
      popup.loadingList = false
      var raw = popup.stdoutBuf.trim()
      var kind = popup.runningKind
      var tag = popup.runningTag
      popup.stdoutBuf = ""
      popup.runningKind = ""
      popup.runningTag = ""

      if (raw !== "") {
        try {
          var obj = JSON.parse(raw)
          if (!obj.ok) {
            popup.errorText = String(obj.error || "Cliamp unavailable")
          } else {
            popup.errorText = ""
            if (kind === "snapshot" || kind === "action") {
              popup.applySnapshot(obj)
              if (tag === "play-source") {
                popup.clearDrill()
                popup.activeTab = "queue"
              }
            } else if (kind === "playlists") {
              var nextMap = Object.assign({}, popup.playlistsByProvider)
              nextMap[tag] = Array.isArray(obj.playlists) ? obj.playlists : []
              popup.playlistsByProvider = nextMap
            } else if (kind === "artists") {
              popup.navArtists = Array.isArray(obj.artists) ? obj.artists : []
            } else if (kind === "albums") {
              popup.navAlbums = Array.isArray(obj.albums) ? obj.albums : []
            } else if (kind === "artist-albums") {
              if (tag === popup.drillId && popup.drillMode === "artist") {
                popup.drillArtistAlbums = Array.isArray(obj.albums) ? obj.albums : []
              }
            } else if (kind === "tracks" || kind === "album-tracks") {
              if (tag === popup.drillId) {
                popup.drillTracks = Array.isArray(obj.tracks) ? obj.tracks : []
              }
            }
          }
        } catch (e) {
          popup.errorText = "Couldn't read Cliamp response"
        }
      }

      if (popup.pendingOp) {
        var next = popup.pendingOp
        popup.pendingOp = null
        popup.runCtl(next.kind, next.tag, next.args)
      }
    }
  }

  onOpenChanged: {
    if (bar) {
      if (open) bar.requestPopout(coordinatorKey)
      else if (bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
    }
    if (open) {
      tabPickedByUser = false
      errorText = ""
      runCtl("snapshot", "snap", ["snapshot"])
    }
  }

  // Sizing: wide pill-capsule popup adapting smoothly to list length and screen size
  readonly property real availableWidth: popupScreen && popupScreen.width > 0
    ? Math.max(Commons.Style.space(300), popupScreen.width - ((bar && bar.vertical) ? bar.barSize : 0) - cardMargin * 2)
    : Commons.Style.space(536)
  readonly property real availableHeight: popupScreen && popupScreen.height > 0
    ? Math.max(Commons.Style.space(220), popupScreen.height - ((bar && !bar.vertical) ? bar.barSize : 0) - cardMargin * 2)
    : Commons.Style.space(480)
  readonly property int listDesiredHeight: {
    var n = currentListModel ? currentListModel.length : 0
    if (n === 0) return Commons.Style.space(76)
    var rowH = currentRowKind === "track" ? Commons.Style.space(44) : Commons.Style.space(46)
    return Math.min(Commons.Style.space(300), n * rowH + Commons.Style.space(4))
  }
  readonly property int targetWidth: Math.round(Math.min(Commons.Style.space(536), availableWidth))
  readonly property int headerHeight: (inDrillDown || showNavSubTabs) ? Commons.Style.space(146) : Commons.Style.space(106)
  readonly property int targetHeight: Math.round(Math.min(Commons.Style.space(480), availableHeight, headerHeight + listDesiredHeight + Commons.Style.space(28)))

  visible: open || card.opacity > 0
  color: "transparent"
  mask: Region { item: popup.open ? card : null }
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  HyprlandFocusGrab {
    active: popup.open
    windows: popup.anchorWindow ? [popup, popup.anchorWindow] : [popup]
    onCleared: popup.close()
  }

  anchor {
    window: anchorItem ? anchorItem.QsWindow.window : null
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: Edges.Bottom | Edges.Right
    rect.width: 1
    rect.height: 1

    onAnchoring: {
      if (!popup.anchorItem || !popup.bar) return
      var target = popup.anchorItem
      var win = target.QsWindow.window
      if (!win) return

      var localX = target.width / 2 - popup.implicitWidth / 2
      var localY = target.height + popup.cardMargin
      if (popup.bar.position === "bottom") {
        localY = -popup.implicitHeight - popup.cardMargin
      } else if (popup.bar.position === "left") {
        localX = target.width + popup.cardMargin
        localY = target.height / 2 - popup.implicitHeight / 2
      } else if (popup.bar.position === "right") {
        localX = -popup.implicitWidth - popup.cardMargin
        localY = target.height / 2 - popup.implicitHeight / 2
      }

      var pt = win.contentItem.mapFromItem(target, localX, localY)
      if (popup.bar.position === "top" || popup.bar.position === "bottom") {
        pt.x = Math.max(popup.cardMargin, Math.min(pt.x, win.width - popup.implicitWidth - popup.cardMargin))
      } else {
        pt.y = Math.max(popup.cardMargin, Math.min(pt.y, win.height - popup.implicitHeight - popup.cardMargin))
      }
      // qmllint disable unresolved-type
      popup.anchor.rect.x = Math.round(pt.x)
      popup.anchor.rect.y = Math.round(pt.y)
      // qmllint enable unresolved-type
    }
  }

  // Floating popup container matching Omarchy's default window corners
  Rectangle {
    id: card
    anchors.fill: parent
    radius: Commons.Style.cornerRadius
    clip: true
    LayoutMirroring.enabled: Commons.I18n.rightToLeft
    LayoutMirroring.childrenInherit: true
    color: Qt.rgba(
      Commons.Color.popups.background.r,
      Commons.Color.popups.background.g,
      Commons.Color.popups.background.b,
      0.95
    )
    border.width: 1
    border.color: popup.isPlaying
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)

    property real shown: popup.open ? 1 : 0
    Behavior on shown {
      id: showingAnim
      NumberAnimation {
        duration: Commons.Style.duration(showingAnim.targetValue > 0 ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Commons.Style.easeOut
      }
    }
    opacity: shown
    scale: 0.97 + 0.03 * shown
    transformOrigin: !popup.bar || popup.bar.position === "top" ? Item.Top
      : popup.bar.position === "bottom" ? Item.Bottom
      : popup.bar.position === "left" ? Item.Left : Item.Right

    Column {
      id: mainCol
      anchors.fill: parent
      anchors.margins: Commons.Style.space(14)
      spacing: Commons.Style.space(10)

      // 1. Now-Playing Header
      Rectangle {
        width: parent.width
        height: Commons.Style.space(54)
        radius: Commons.Style.cornerRadius
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(10)
          anchors.rightMargin: Commons.Style.space(10)
          spacing: Commons.Style.space(10)

          Rectangle {
            width: Commons.Style.space(34)
            height: Commons.Style.space(34)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: popup.isPlaying
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: popup.isPlaying ? "\u{F075A}" : "\u{F0387}"
              color: popup.isPlaying ? Commons.Color.accent : Commons.Color.popups.text
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.subtitle
            }
          }

          Column {
            width: Math.max(Commons.Style.space(80), parent.width - Commons.Style.space(34) - headerControls.implicitWidth - Commons.Style.space(20))
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(1)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: popup.shownTitle !== "" ? popup.shownTitle : popup.tr("status.ready", "Nothing playing")
              color: Commons.Color.popups.text
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
              font.bold: true
            }
            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: popup.shownArtist !== ""
                ? popup.shownArtist
                : (popup.shownTitle !== "" ? popup.tr("app.name", "Cliamp") : popup.tr("status.pickPrompt", "Pick a playlist or album"))
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.62)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }
          }

          Row {
            id: headerControls
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(6)
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            Rectangle {
              width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: prevBtnArea.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                : "transparent"
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F04AE}"
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.body
              }
              MouseArea {
                id: prevBtnArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.runCtl("action", "prev", ["prev"])
              }
            }

            Rectangle {
              width: Commons.Style.space(32); height: Commons.Style.space(32); radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: playBtnArea.containsMouse
                ? Qt.lighter(Commons.Color.accent, 1.1)
                : Commons.Color.accent
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: popup.isPlaying ? "\u{F03E4}" : "\u{F040A}"
                color: Commons.Color.background
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.body + 1
              }
              MouseArea {
                id: playBtnArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.runCtl("action", "toggle", ["toggle"])
              }
            }

            Rectangle {
              width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: nextBtnArea.containsMouse
                ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
                : "transparent"
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F04AD}"
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.body
              }
              MouseArea {
                id: nextBtnArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.runCtl("action", "next", ["next"])
              }
            }

            Rectangle {
              width: 1
              height: Commons.Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
            }

            Rectangle {
              width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: tuiBtnArea.containsMouse
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F018D}"
                color: tuiBtnArea.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.bodySmall
              }
              MouseArea {
                id: tuiBtnArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.openFullTui()
              }
            }
          }
        }
      }

      // 2. Scrollable Top Provider Pill Tabs + Shuffle / Repeat / Refresh pills
      Item {
        width: parent.width
        height: Commons.Style.space(32)

        Item {
          id: tabStrip
          anchors.left: parent.left
          anchors.right: tabDivider.left
          anchors.rightMargin: Commons.Style.space(8)
          anchors.top: parent.top
          anchors.bottom: parent.bottom

          readonly property bool overflows: tabRow.implicitWidth > tabStrip.width

          // Support both horizontal trackpad swipes and standard vertical mouse wheel scrolling
          WheelHandler {
            target: null
            onWheel: function(event) {
              var maxX = tabFlick.maxScrollX
              if (maxX <= 0) return
              var step = 0
              if (event.pixelDelta && Math.abs(event.pixelDelta.x) > 0) {
                step = -event.pixelDelta.x
              } else if (event.pixelDelta && Math.abs(event.pixelDelta.y) > 0) {
                step = -event.pixelDelta.y
              } else {
                var delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                  ? event.angleDelta.x
                  : event.angleDelta.y
                if (delta === 0) return
                step = (-delta / 120.0) * Commons.Style.space(64)
              }
              tabScrollAnim.stop()
              tabFlick.contentX = Math.max(0, Math.min(maxX, tabFlick.contentX + step))
              event.accepted = true
            }
          }

          Rectangle {
            id: tabScrollLeftBtn
            visible: tabStrip.overflows
            width: visible ? Commons.Style.space(22) : 0
            height: Commons.Style.space(28)
            radius: Commons.Style.cornerRadius
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: (tabFlick.canScrollLeft && leftScrollArea.containsMouse)
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"
              color: Qt.rgba(
                Commons.Color.popups.text.r,
                Commons.Color.popups.text.g,
                Commons.Color.popups.text.b,
                tabFlick.canScrollLeft ? 0.85 : 0.25
              )
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
            }

            MouseArea {
              id: leftScrollArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: tabFlick.canScrollLeft ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: if (tabFlick.canScrollLeft) tabFlick.scrollBy(-Commons.Style.space(120))
            }
          }

          Flickable {
            id: tabFlick
            anchors.left: tabScrollLeftBtn.right
            anchors.leftMargin: tabStrip.overflows ? Commons.Style.space(4) : 0
            anchors.right: tabScrollRightBtn.left
            anchors.rightMargin: tabStrip.overflows ? Commons.Style.space(4) : 0
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            clip: true
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: tabRow.implicitWidth
            contentHeight: height
            interactive: contentWidth > width

            readonly property real maxScrollX: Math.max(0, contentWidth - width)
            readonly property bool canScrollLeft: contentX > 1
            readonly property bool canScrollRight: contentX < maxScrollX - 1

            function scrollToX(targetX) {
              var clamped = Math.max(0, Math.min(maxScrollX, targetX))
              tabScrollAnim.stop()
              tabScrollAnim.to = clamped
              tabScrollAnim.start()
            }

            function scrollBy(deltaX) {
              scrollToX(contentX + deltaX)
            }

            function ensureItemVisible(item) {
              if (!item || maxScrollX <= 0) return
              var left = item.x
              var right = item.x + item.width
              if (left < contentX) scrollToX(left)
              else if (right > contentX + width) scrollToX(right - width)
            }

            onDraggingChanged: if (dragging) tabScrollAnim.stop()
            onContentWidthChanged: if (contentX > maxScrollX) contentX = maxScrollX
            onWidthChanged: if (contentX > maxScrollX) contentX = maxScrollX

            NumberAnimation {
              id: tabScrollAnim
              target: tabFlick
              property: "contentX"
              duration: Commons.Style.duration(180)
              easing.type: Easing.Bezier
              easing.bezierCurve: Commons.Style.easeOut
            }

            Row {
              id: tabRow
              anchors.verticalCenter: parent.verticalCenter
              spacing: Commons.Style.space(6)

              Repeater {
                model: [
                  { id: "queue", label: popup.tr("tab.queue", "Queue") },
                  { id: "spotify", label: popup.tr("tab.spotify", "Spotify") },
                  { id: "local", label: popup.tr("tab.local", "Local") },
                  { id: "navidrome", label: popup.tr("tab.navidrome", "Navidrome") },
                  { id: "cliamp", label: popup.tr("tab.radio", "Radio") },
                  { id: "ytmusic", label: popup.tr("tab.ytmusic", "YT Music") }
                ]

                delegate: Rectangle {
                  id: tabPill
                  required property var modelData
                  readonly property bool selected: popup.activeTab === modelData.id
                  width: tabLabel.implicitWidth + Commons.Style.space(20)
                  height: Commons.Style.space(28)
                  radius: Commons.Style.cornerRadius
                  color: selected
                    ? Commons.Color.accent
                    : (tabHover.containsMouse
                        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))

                  onSelectedChanged: if (selected) tabFlick.ensureItemVisible(tabPill)

                  Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }

                  Text {
                    id: tabLabel
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: modelData.id === "queue" && popup.queueItems.length > 0
                      ? modelData.label + " (" + Commons.I18n.formatNumber(popup.queueItems.length) + ")"
                      : modelData.label
                    color: selected ? Commons.Color.background : Commons.Color.popups.text
                    font.family: Commons.Style.font.family
                    font.pixelSize: Commons.Style.font.bodySmall
                    font.bold: selected
                  }

                  MouseArea {
                    id: tabHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      popup.selectTab(modelData.id, true)
                      tabFlick.ensureItemVisible(tabPill)
                    }
                  }
                }
              }
            }
          }

          Rectangle {
            id: tabScrollRightBtn
            visible: tabStrip.overflows
            width: visible ? Commons.Style.space(22) : 0
            height: Commons.Style.space(28)
            radius: Commons.Style.cornerRadius
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            color: (tabFlick.canScrollRight && rightScrollArea.containsMouse)
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
              color: Qt.rgba(
                Commons.Color.popups.text.r,
                Commons.Color.popups.text.g,
                Commons.Color.popups.text.b,
                tabFlick.canScrollRight ? 0.85 : 0.25
              )
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
            }

            MouseArea {
              id: rightScrollArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: tabFlick.canScrollRight ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: if (tabFlick.canScrollRight) tabFlick.scrollBy(Commons.Style.space(120))
            }
          }
        }

        Rectangle {
          id: tabDivider
          width: 1
          height: Commons.Style.space(16)
          anchors.right: actionButtonsRow.left
          anchors.rightMargin: Commons.Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
        }

        Row {
          id: actionButtonsRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Commons.Style.space(6)

          Rectangle {
            width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
            color: popup.shuffleOn
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : (shufHover.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F049D}"
              color: popup.shuffleOn ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }
            MouseArea {
              id: shufHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.runCtl("action", "shuffle", ["shuffle"])
            }
          }

          Rectangle {
            width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
            readonly property bool repeatOn: popup.repeatMode.toLowerCase() !== "off"
            color: repeatOn
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : (repHover.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12) : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: popup.repeatMode.toLowerCase() === "one" ? "\u{F0458}" : "\u{F0456}"
              color: parent.repeatOn ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }
            MouseArea {
              id: repHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.runCtl("action", "repeat", ["repeat"])
            }
          }

          Rectangle {
            width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
            color: refHover.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              : "transparent"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }
            MouseArea {
              id: refHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.refreshCurrent()
            }
          }
        }
      }

      // 3a. Navidrome Sub-Tabs (Artists · Albums · Playlists)
      Item {
        visible: popup.showNavSubTabs
        width: parent.width
        height: visible ? Commons.Style.space(30) : 0

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Commons.Style.space(8)

          Repeater {
            model: [
              { id: "artists", icon: "\u{F0004}", label: popup.tr("sub.artists", "Artists") },
              { id: "albums", icon: "\u{F0025}", label: popup.tr("sub.albums", "Albums") },
              { id: "playlists", icon: "\u{F0CB8}", label: popup.tr("sub.playlists", "Playlists") }
            ]

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: popup.navSubTab === modelData.id
              width: subRow.implicitWidth + Commons.Style.space(20)
              height: Commons.Style.space(28)
              radius: Commons.Style.cornerRadius
              color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : (subHover.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04))
              border.width: selected ? 1 : 0
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)

              Row {
                id: subRow
                anchors.centerIn: parent
                spacing: Commons.Style.space(5)
                Text {
                  textFormat: Text.PlainText
                  text: modelData.icon
                  color: selected ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  textFormat: Text.PlainText
                  text: {
                    var base = modelData.label
                    if (modelData.id === "artists" && popup.navArtists && popup.navArtists.length > 0)
                      return base + " (" + Commons.I18n.formatNumber(popup.navArtists.length) + ")"
                    if (modelData.id === "albums" && popup.navAlbums && popup.navAlbums.length > 0)
                      return base + " (" + Commons.I18n.formatNumber(popup.navAlbums.length) + ")"
                    return base
                  }
                  color: selected ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.bodySmall
                  font.bold: selected
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: subHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.selectNavSubTab(modelData.id)
              }
            }
          }
        }
      }

      // 3b. Drill-Down Header (Back pill + Title + Play All pill when inside playlist/album)
      Item {
        visible: popup.inDrillDown
        width: parent.width
        height: visible ? Commons.Style.space(30) : 0

        Row {
          anchors.fill: parent
          spacing: Commons.Style.space(8)

          Rectangle {
            id: backBtn
            width: backRow.implicitWidth + Commons.Style.space(18)
            height: Commons.Style.space(28)
            radius: Commons.Style.cornerRadius
            anchors.verticalCenter: parent.verticalCenter
            color: backArea.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)

            Row {
              id: backRow
              anchors.centerIn: parent
              spacing: Commons.Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.rightToLeft ? "\u{F0054}" : "\u{F004D}"
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: (popup.drillMode === "album" && popup.drillParentArtistName !== "")
                  ? popup.drillParentArtistName
                  : popup.tr("action.back", "Back")
                elide: Text.ElideRight
                width: Math.min(implicitWidth, Commons.Style.space(120))
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            MouseArea {
              id: backArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: popup.stepBack()
            }
          }

          Text {
            width: Math.max(Commons.Style.space(40), parent.width - backBtn.width - (playAllBtn.visible ? playAllBtn.width + Commons.Style.space(16) : Commons.Style.space(8)))
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: popup.drillName
            color: Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
            font.bold: true
          }

          Rectangle {
            id: playAllBtn
            visible: popup.drillMode === "playlist" || popup.drillMode === "album"
            width: visible ? playAllRow.implicitWidth + Commons.Style.space(18) : 0
            height: Commons.Style.space(28)
            radius: Commons.Style.cornerRadius
            anchors.verticalCenter: parent.verticalCenter
            color: playAllArea.containsMouse ? Qt.lighter(Commons.Color.accent, 1.1) : Commons.Color.accent

            Row {
              id: playAllRow
              anchors.centerIn: parent
              spacing: Commons.Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: "\u{F040A}"
                color: Commons.Color.background
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: popup.tr("action.playAll", "Play all")
                color: Commons.Color.background
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            MouseArea {
              id: playAllArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (popup.drillMode === "album") popup.playAlbum(popup.drillProvider, popup.drillId, 0)
                else popup.playPlaylist(popup.drillProvider, popup.drillId, 0)
              }
            }
          }
        }
      }

      // 4. Scrollable Song / Playlist / Artist / Album List
      Item {
        width: parent.width
        height: popup.listDesiredHeight

        Text {
          anchors.centerIn: parent
          width: parent.width - Commons.Style.space(24)
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          visible: listView.count === 0
          text: {
            if (popup.errorText !== "") return popup.errorText
            if (popup.loadingSnap || popup.loadingList) return popup.tr("status.loading", "Loading…")
            if (popup.activeTab === "queue") return popup.tr("status.emptyQueue", "Queue is empty")
            if (popup.currentRowKind === "artist") return popup.tr("status.emptyArtists", "No artists found")
            if (popup.currentRowKind === "album") return popup.tr("status.emptyAlbums", "No albums found")
            if (popup.currentRowKind === "track") return popup.tr("status.emptyTracks", "No tracks found")
            return popup.tr("status.emptyPlaylists", "No playlists found")
          }
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.6)
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.body
        }

        ListView {
          id: listView
          anchors.fill: parent
          clip: true
          spacing: Commons.Style.space(4)
          boundsBehavior: Flickable.StopAtBounds
          model: popup.currentListModel

          delegate: Rectangle {
            required property var modelData
            required property int index

            readonly property string rowKind: popup.currentRowKind
            readonly property bool isTrackRow: rowKind === "track"
            readonly property bool hasQuickPlay: rowKind === "playlist" || rowKind === "album"
            readonly property bool isCurrentTrack: popup.activeTab === "queue" && Number(modelData.index) === popup.currentIndex

            width: listView.width
            height: isTrackRow ? Commons.Style.space(40) : Commons.Style.space(42)
            radius: Commons.Style.cornerRadius
            color: isCurrentTrack
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
              : (rowArea.containsMouse
                  ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.035))
            border.width: isCurrentTrack ? 1 : 0
            border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.48)

            MouseArea {
              id: rowArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (popup.activeTab === "queue") {
                  popup.playQueueIndex(Number(modelData.index))
                } else if (popup.drillMode === "playlist") {
                  popup.playPlaylist(popup.drillProvider, popup.drillId, Number(modelData.index))
                } else if (popup.drillMode === "album") {
                  popup.playAlbum(popup.drillProvider, popup.drillId, Number(modelData.index))
                } else if (rowKind === "artist") {
                  popup.openArtistAlbums(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name))
                } else if (rowKind === "album") {
                  popup.openAlbumTracks(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name), popup.drillMode === "artist")
                } else {
                  popup.openPlaylistTracks(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name))
                }
              }
            }

            Row {
              anchors.fill: parent
              anchors.leftMargin: Commons.Style.space(12)
              anchors.rightMargin: Commons.Style.space(10)
              spacing: Commons.Style.space(10)

              // Left glyph / track number
              Text {
                width: Commons.Style.space(22)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: {
                  if (isCurrentTrack) return "\u{F057E}"
                  if (isTrackRow) return Commons.I18n.formatNumber(Number(modelData.index) + 1)
                  if (rowKind === "artist") return "\u{F0004}"
                  if (rowKind === "album") return "\u{F0025}"
                  return "\u{F0CB8}"
                }
                color: isCurrentTrack || !isTrackRow
                  ? Commons.Color.accent
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.50)
                font.family: Commons.Style.font.family
                font.pixelSize: isTrackRow && !isCurrentTrack ? Commons.Style.font.bodySmall : Commons.Style.font.body
                font.bold: isCurrentTrack
              }

              // Main label + subtitle
              Column {
                width: Math.max(Commons.Style.space(60), parent.width - Commons.Style.space(22) - rightSlot.width - Commons.Style.space(20))
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: isTrackRow ? String(modelData.title || "") : String(modelData.name || "")
                  color: isCurrentTrack ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.body
                  font.bold: isCurrentTrack || !isTrackRow
                }

                Text {
                  width: parent.width
                  visible: text !== ""
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: {
                    if (isTrackRow) return String(modelData.artist || "")
                    var cnt = Number(modelData.count)
                    if (rowKind === "artist") {
                      return cnt >= 0 ? popup.trn("meta.albums", cnt, "%1 albums").arg(Commons.I18n.formatNumber(cnt)) : ""
                    }
                    if (rowKind === "album") {
                      var parts = []
                      if (modelData.artist && popup.drillMode !== "artist") parts.push(String(modelData.artist))
                      if (Number(modelData.year) > 0) parts.push(String(modelData.year))
                      if (cnt >= 0) parts.push(popup.trn("meta.tracks", cnt, "%1 tracks").arg(Commons.I18n.formatNumber(cnt)))
                      return parts.join(" · ")
                    }
                    if (cnt >= 0) return popup.trn("meta.tracks", cnt, "%1 tracks").arg(Commons.I18n.formatNumber(cnt))
                    return ""
                  }
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.56)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                }
              }

              // Right slot: duration (track), quick Play pill (playlist/album), or chevron (artist)
              Item {
                id: rightSlot
                width: isTrackRow ? Math.max(Commons.Style.space(36), durText.implicitWidth) : Commons.Style.space(30)
                height: Commons.Style.space(28)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  id: durText
                  visible: isTrackRow
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: isTrackRow ? String(modelData.duration || "") : ""
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                }

                Text {
                  visible: rowKind === "artist"
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.subtitle
                }

                Rectangle {
                  visible: hasQuickPlay
                  anchors.centerIn: parent
                  width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
                  color: quickPlayArea.containsMouse
                    ? Commons.Color.accent
                    : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u{F040A}"
                    color: quickPlayArea.containsMouse ? Commons.Color.background : Commons.Color.accent
                    font.family: Commons.Style.font.family
                    font.pixelSize: Commons.Style.font.bodySmall
                  }

                  MouseArea {
                    id: quickPlayArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                      mouse.accepted = true
                      if (rowKind === "album") {
                        popup.playAlbum(String(modelData.provider || popup.activeTab), String(modelData.id), 0)
                      } else {
                        popup.playPlaylist(String(modelData.provider || popup.activeTab), String(modelData.id), 0)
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
  }
}
