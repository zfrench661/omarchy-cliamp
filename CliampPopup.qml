import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui
import "Visualizers.js" as Visualizers

KeyboardPanel {
  id: popup

  property var strings: null
  property string popupScale: "auto"
  property string tabStyle: "icons"
  property bool showBarArtPref: false
  property bool showBarVisualizerPref: true
  property bool showPopupVisualizerPref: false
  property bool scrollBarTitlePref: true
  property bool hotkeyEnabledPref: false
  property string hotkeyComboPref: "SUPER + SHIFT + M"
  property bool recordingHotkey: false
  property string barWidthPresetPref: "auto"

  function qtKeyToHyprKey(key) {
    if (key >= Qt.Key_A && key <= Qt.Key_Z) return String.fromCharCode(65 + (key - Qt.Key_A))
    if (key >= Qt.Key_0 && key <= Qt.Key_9) return String.fromCharCode(48 + (key - Qt.Key_0))
    if (key >= Qt.Key_F1 && key <= Qt.Key_F12) return "F" + String(1 + (key - Qt.Key_F1))
    var map = ({})
    map[Qt.Key_Space] = "Space"
    map[Qt.Key_Tab] = "Tab"
    map[Qt.Key_Backtab] = "Tab"
    map[Qt.Key_Return] = "Return"
    map[Qt.Key_Enter] = "Return"
    map[Qt.Key_Backspace] = "BackSpace"
    map[Qt.Key_Delete] = "Delete"
    map[Qt.Key_Insert] = "Insert"
    map[Qt.Key_Home] = "Home"
    map[Qt.Key_End] = "End"
    map[Qt.Key_PageUp] = "Page_Up"
    map[Qt.Key_PageDown] = "Page_Down"
    map[Qt.Key_Up] = "Up"
    map[Qt.Key_Down] = "Down"
    map[Qt.Key_Left] = "Left"
    map[Qt.Key_Right] = "Right"
    map[Qt.Key_Minus] = "minus"
    map[Qt.Key_Equal] = "equal"
    map[Qt.Key_BracketLeft] = "bracketleft"
    map[Qt.Key_BracketRight] = "bracketright"
    map[Qt.Key_Semicolon] = "semicolon"
    map[Qt.Key_Apostrophe] = "apostrophe"
    map[Qt.Key_QuoteLeft] = "grave"
    map[Qt.Key_Comma] = "comma"
    map[Qt.Key_Period] = "period"
    map[Qt.Key_Slash] = "slash"
    map[Qt.Key_Backslash] = "backslash"
    map[Qt.Key_Print] = "Print"
    map[Qt.Key_Exclam] = "1"
    map[Qt.Key_At] = "2"
    map[Qt.Key_NumberSign] = "3"
    map[Qt.Key_Dollar] = "4"
    map[Qt.Key_Percent] = "5"
    map[Qt.Key_AsciiCircum] = "6"
    map[Qt.Key_Ampersand] = "7"
    map[Qt.Key_Asterisk] = "8"
    map[Qt.Key_ParenLeft] = "9"
    map[Qt.Key_ParenRight] = "0"
    map[Qt.Key_Underscore] = "minus"
    map[Qt.Key_Plus] = "equal"
    map[Qt.Key_BraceLeft] = "bracketleft"
    map[Qt.Key_BraceRight] = "bracketright"
    map[Qt.Key_Colon] = "semicolon"
    map[Qt.Key_QuoteDbl] = "apostrophe"
    map[Qt.Key_AsciiTilde] = "grave"
    map[Qt.Key_Less] = "comma"
    map[Qt.Key_Greater] = "period"
    map[Qt.Key_Question] = "slash"
    map[Qt.Key_Bar] = "backslash"
    return map[key] || ""
  }

  function captureHotkeyEvent(event) {
    if (!popup.recordingHotkey) return false
    var k = event.key
    if (k === Qt.Key_Escape) {
      popup.recordingHotkey = false
      event.accepted = true
      return true
    }
    if (k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_Meta
        || k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_AltGr) {
      event.accepted = true
      return true
    }
    var keyName = popup.qtKeyToHyprKey(k)
    if (keyName === "") {
      event.accepted = true
      return true
    }
    var mods = []
    if (event.modifiers & Qt.MetaModifier) mods.push("SUPER")
    if (event.modifiers & Qt.ControlModifier) mods.push("CTRL")
    if (event.modifiers & Qt.AltModifier) mods.push("ALT")
    if (event.modifiers & Qt.ShiftModifier) mods.push("SHIFT")
    var combo = mods.concat([keyName]).join(" + ")
    popup.recordingHotkey = false
    popup.errorText = ""
    popup.updateUiPref("hotkey", combo)
    event.accepted = true
    return true
  }

  function showHotkeyNotice(msg, isError) {
    var text = String(msg || "").trim()
    if (text === "") return
    if (isError) popup.errorText = text
    popup.showToast(text)
  }
  property string themeId: "default"
  property var themesMap: ({})
  property var visBars: []
  property real visEnergy: 0
  property int visFrame: 0
  property string visPreset: "Rain"
  property var popupVisState: ({ peaks: [] })
  property var headerVisState: ({ peaks: [] })

  function resolveThemeId(rawId, themesMap) {
    if (typeof rawId === "string" && themesMap && Object.prototype.hasOwnProperty.call(themesMap, rawId)) {
      return rawId
    }
    return "default"
  }

  readonly property string resolvedThemeId: popup.resolveThemeId(popup.themeId, popup.themesMap)
  readonly property bool isTuiTheme: popup.resolvedThemeId === "tui"
  readonly property bool showPopupVisualizer: popup.showPopupVisualizerPref
  readonly property string effectiveVisPreset: (popup.visPreset && popup.visPreset !== "None") ? popup.visPreset : "Rain"
  readonly property var activeTheme: (popup.themesMap && Object.prototype.hasOwnProperty.call(popup.themesMap, popup.resolvedThemeId))
    ? popup.themesMap[popup.resolvedThemeId]
    : null
  readonly property bool tCustom: popup.isTuiTheme && popup.activeTheme !== null
  readonly property color tBg: popup.tCustom ? Commons.Color.background : Commons.Color.popups.background
  readonly property color tSurface: popup.tCustom
    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.035)
    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.055)
  readonly property color tRowSurface: popup.tCustom
    ? "transparent"
    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)
  readonly property color tBorder: popup.tCustom
    ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)
    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
  readonly property color tText: Commons.Color.popups.text
  readonly property color tTextMuted: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.58)
  readonly property color tAccent: Commons.Color.accent
  readonly property color tOnAccent: Commons.Color.background
  readonly property string tFont: popup.tCustom
    ? String(popup.activeTheme.fontFamily || "JetBrainsMono Nerd Font")
    : Commons.Style.font.family
  readonly property int tRadius: popup.tCustom ? Math.max(0, Number(popup.activeTheme.radius || 0)) : Commons.Style.cornerRadius
  readonly property int tBorderWidth: popup.tCustom ? Math.max(0, Number(popup.activeTheme.borderWidth || 1)) : 1

  function requestPopupVisPaint() {
    if (!popup.open) return
    if (popup.showPopupVisualizer) {
      if (typeof popupVisCanvas !== "undefined" && popupVisCanvas) popupVisCanvas.requestPaint()
      if (!popup.isTuiTheme && typeof headerVisCanvas !== "undefined" && headerVisCanvas) headerVisCanvas.requestPaint()
    }
    if (popup.isTuiTheme) {
      if (typeof tuiDeckVisCanvas !== "undefined" && tuiDeckVisCanvas) tuiDeckVisCanvas.requestPaint()
    }
  }

  onVisFrameChanged: requestPopupVisPaint()
  onShowPopupVisualizerChanged: requestPopupVisPaint()
  onIsTuiThemeChanged: requestPopupVisPaint()
  onVisPresetChanged: {
    popup.popupVisState = ({ peaks: [] })
    popup.headerVisState = ({ peaks: [] })
    requestPopupVisPaint()
  }

  // Live fallback info from MPRIS in BarWidget
  property string mprisTitle: ""
  property string mprisArtist: ""
  property string mprisAlbum: ""
  property string mprisArtUrl: ""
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
  readonly property string artScript: urlToLocalPath(Qt.resolvedUrl("art_cache.py"))

  // Bounded local artwork cache mapping (remote/source URL -> verified file:// path in art cache)
  property var resolvedArtMap: ({})
  property var artRequestedMap: ({})
  property var artPendingList: []
  property string artFetchStdoutBuf: ""

  function resolveArtUrl(rawUrl) {
    if (popup.isTuiTheme) return ""
    var u = String(rawUrl || "").trim()
    if (u === "") return ""
    var map = popup.resolvedArtMap
    if (map && map[u] !== undefined) return String(map[u] || "")
    if (popup.visible && !popup.artRequestedMap[u]) {
      popup.artRequestedMap[u] = true
      popup.artPendingList.push(u)
      artFetchDebounce.restart()
    }
    return ""
  }

  function flushArtFetchQueue() {
    if (!popup.visible || artFetchProc.running || popup.artPendingList.length === 0) return
    var batch = popup.artPendingList.splice(0, 40)
    popup.artFetchStdoutBuf = ""
    artFetchProc.payload = JSON.stringify({ urls: batch }) + "\n"
    artFetchProc.stdinEnabled = true
    artFetchProc.command = ["python3", "-I", popup.artScript, "fetch"]
    artFetchProc.running = true
  }

  // State from cliamp IPC
  property string playState: "stopped"
  property string snapTitle: ""
  property string snapArtist: ""
  property string snapAlbum: ""
  property string snapArtUrl: ""
  property int currentIndex: -1
  property bool shuffleOn: false
  property string repeatMode: "Off"
  property var queueItems: []
  property real trackPosition: 0
  property real trackDuration: 0
  property bool trackSeekable: false
  property bool seekingDrag: false
  property real seekPreviewPos: 0
  property int progressTickCount: 0
  property int kbIndex: 0
  property bool kbPlayAllFocused: false

  readonly property bool hasPlayAllHeader: !popup.showingSetupCard && (popup.drillMode === "playlist" || popup.drillMode === "album")

  function clampKbIndex() {
    var list = popup.currentListModel || []
    if (!popup.hasPlayAllHeader) popup.kbPlayAllFocused = false
    if (list.length === 0) {
      popup.kbIndex = -1
      return
    }
    if (popup.kbIndex < 0) popup.kbIndex = 0
    else if (popup.kbIndex >= list.length) popup.kbIndex = list.length - 1
  }

  function moveKbCursor(delta) {
    var list = popup.currentListModel || []
    if (popup.kbPlayAllFocused) {
      if (delta > 0 && list.length > 0) {
        popup.kbPlayAllFocused = false
        popup.kbIndex = 0
        if (typeof listView !== "undefined" && listView) {
          kbScrollAnim.stop()
          kbScrollAnim.to = 0
          kbScrollAnim.start()
        }
      }
      return
    }
    if (delta < 0 && popup.hasPlayAllHeader && (popup.kbIndex <= 0 || list.length === 0)) {
      popup.kbPlayAllFocused = true
      if (typeof listView !== "undefined" && listView) {
        kbScrollAnim.stop()
        kbScrollAnim.to = 0
        kbScrollAnim.start()
      }
      return
    }
    if (list.length === 0) {
      popup.kbIndex = -1
      return
    }
    var cur = popup.kbIndex
    if (cur < 0 || cur >= list.length) cur = delta > 0 ? -1 : list.length
    var next = Math.max(0, Math.min(list.length - 1, cur + delta))
    popup.kbIndex = next
    if (typeof listView !== "undefined" && listView && listView.height > 0) {
      var pitch = listContainer.rowPitch
      var rowTop = next * pitch
      var rowBottom = rowTop + pitch
      var maxY = Math.max(0, listView.contentHeight - listView.height)
      var targetY = listView.contentY
      var margin = Math.min(pitch, listView.height * 0.25)
      if (rowTop < targetY + margin) {
        targetY = Math.max(0, rowTop - margin)
      } else if (rowBottom > targetY + listView.height - margin) {
        targetY = Math.min(maxY, rowBottom - listView.height + margin)
      }
      if (Math.abs(targetY - listView.contentY) > 0.5) {
        kbScrollAnim.stop()
        kbScrollAnim.to = targetY
        kbScrollAnim.start()
      }
    }
  }

  function stepTab(delta) {
    var tabs = popup.tabModel || []
    if (tabs.length <= 1) return
    var idx = 0
    for (var i = 0; i < tabs.length; i++) {
      if (tabs[i] && tabs[i].id === popup.activeTab) {
        idx = i
        break
      }
    }
    var nextIdx = (idx + (delta < 0 ? -1 : 1) + tabs.length) % tabs.length
    popup.selectTab(tabs[nextIdx].id, true)
    popup.kbIndex = 0
    if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
  }

  function cyclePodcastFilter() {
    if (!popup.showPodcastFilter) return
    var opts = popup.spotifySignedIn ? ["all", "spotify", "youtube", "podcast"] : ["all", "youtube", "podcast"]
    var idx = opts.indexOf(String(popup.podcastSearchFilter || "all"))
    popup.podcastSearchFilter = opts[(idx + 1) % opts.length]
    popup.kbPlayAllFocused = false
    popup.kbIndex = 0
    if (typeof card !== "undefined" && card) card.forceActiveFocus()
  }

  function activateKbRow() {
    if (popup.kbPlayAllFocused && popup.hasPlayAllHeader) {
      popup.playAllActive()
      return
    }
    var list = popup.currentListModel || []
    if (list.length === 0) return
    popup.clampKbIndex()
    if (popup.kbIndex < 0 || popup.kbIndex >= list.length) return
    var item = list[popup.kbIndex]
    if (!item) return
    var rk = ((popup.searchActive || popup.activeTab === "podcast") && !popup.inDrillDown && item.kind)
      ? String(item.kind)
      : popup.currentRowKind
    if (popup.activeTab === "queue") {
      popup.currentIndex = Number(item.index)
      popup.snapTitle = String(item.title || "")
      popup.snapArtist = String(item.artist || "")
      popup.playState = "playing"
      popup.playQueueIndex(Number(item.index))
    } else if (popup.drillMode === "playlist") {
      popup.snapTitle = String(item.title || "")
      popup.snapArtist = String(item.artist || "")
      popup.playState = "playing"
      popup.playPlaylistTrack(popup.drillProvider, popup.drillId, Number(item.index))
    } else if (popup.drillMode === "album") {
      popup.snapTitle = String(item.title || "")
      popup.snapArtist = String(item.artist || "")
      popup.playState = "playing"
      popup.playAlbumTrack(popup.drillProvider, popup.drillId, Number(item.index))
    } else if (popup.searchActive && rk === "track") {
      popup.snapTitle = String(item.title || "")
      popup.snapArtist = String(item.artist || "")
      popup.playState = "playing"
      popup.playSearchTrack(popup.searchProvider || popup.activeTab, popup.searchQuery, Number(item.index))
    } else if (popup.activeTab === "podcast" && rk === "track") {
      popup.snapTitle = String(item.title || item.name || "")
      popup.snapArtist = String(item.artist || "")
      popup.playState = "playing"
      popup.playSavedPodcast(String(item.id || ""))
    } else if (rk === "artist") {
      popup.openArtistAlbums(String(item.provider || popup.activeTab), String(item.id), String(item.name))
      popup.kbIndex = 0
    } else if (rk === "album") {
      popup.openAlbumTracks(String(item.provider || popup.activeTab), String(item.id), String(item.name), popup.drillMode === "artist")
      popup.kbIndex = 0
    } else {
      popup.openPlaylistTracks(String(item.provider || popup.activeTab), String(item.id), String(item.name), !!item.writable, !!item.canRemoveTrack)
      popup.kbIndex = 0
    }
    if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
  }

  function playAllActive() {
    if (popup.showingSetupCard) return false
    if (popup.drillMode === "playlist" && popup.drillId !== "") {
      if (popup.drillTracks && popup.drillTracks.length > 0 && popup.drillTracks[0]) {
        popup.snapTitle = String(popup.drillTracks[0].title || "")
        popup.snapArtist = String(popup.drillTracks[0].artist || "")
      }
      popup.playState = "playing"
      popup.playPlaylist(popup.drillProvider, popup.drillId, 0)
      if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
      return true
    }
    if (popup.drillMode === "album" && popup.drillId !== "") {
      if (popup.drillTracks && popup.drillTracks.length > 0 && popup.drillTracks[0]) {
        popup.snapTitle = String(popup.drillTracks[0].title || "")
        popup.snapArtist = String(popup.drillTracks[0].artist || "")
      }
      popup.playState = "playing"
      popup.playAlbum(popup.drillProvider, popup.drillId, 0)
      if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
      return true
    }
    var list = popup.currentListModel || []
    if (list.length === 0) return false
    popup.clampKbIndex()
    if (popup.kbIndex < 0 || popup.kbIndex >= list.length) return false
    var item = list[popup.kbIndex]
    if (!item || !item.id) return false
    var rk = ((popup.searchActive || popup.activeTab === "podcast") && !popup.inDrillDown && item.kind)
      ? String(item.kind)
      : popup.currentRowKind
    if (rk === "playlist") {
      popup.playState = "playing"
      popup.playPlaylist(String(item.provider || popup.activeTab), String(item.id), 0)
      if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
      return true
    }
    if (rk === "album") {
      popup.playState = "playing"
      popup.playAlbum(String(item.provider || popup.activeTab), String(item.id), 0)
      if (popup.isTuiTheme && typeof card !== "undefined" && card) card.forceActiveFocus()
      return true
    }
    return false
  }

  onCurrentListModelChanged: clampKbIndex()
  onActiveTabChanged: { kbIndex = 0; kbPlayAllFocused = false }
  onDrillModeChanged: { kbIndex = 0; kbPlayAllFocused = false }

  // Active top tab: "queue" or an enabled cliamp provider id
  property string activeTab: "queue"
  property bool tabPickedByUser: false

  // Providers discovered from cliamp + user-enabled sources on the tab bar
  property var availableProviders: [
    { id: "spotify", name: "Spotify", artists: false, albums: false },
    { id: "local", name: "Local", artists: false, albums: false },
    { id: "navidrome", name: "Navidrome", artists: true, albums: true },
    { id: "cliamp", name: "Cliamp Radio", artists: false, albums: false },
    { id: "ytmusic", name: "YT Music", artists: false, albums: false }
  ]
  property var enabledSources: ["queue", "spotify", "local", "navidrome", "cliamp", "ytmusic"]

  function providerLabel(pid, fallback) {
    if (pid === "queue") return popup.tr("tab.queue", "Queue")
    if (pid === "spotify") return popup.tr("tab.spotify", "Spotify")
    if (pid === "local") return popup.tr("tab.local", "Local")
    if (pid === "navidrome") return popup.tr("tab.navidrome", "Navidrome")
    if (pid === "ytmusic") return popup.tr("tab.ytmusic", "YT Music")
    if (pid === "cliamp") {
      return enabledSources.indexOf("radio") !== -1
        ? popup.tr("tab.cliampRadio", "Cliamp Radio")
        : popup.tr("tab.radio", "Radio")
    }
    if (pid === "radio") return popup.tr("tab.radio", "Radio")
    if (pid === "podcast") return popup.tr("tab.podcasts", "Podcasts")
    if (fallback && String(fallback) !== "") return String(fallback)
    for (var i = 0; i < availableProviders.length; i++) {
      if (availableProviders[i] && availableProviders[i].id === pid) {
        return String(availableProviders[i].name || pid)
      }
    }
    return String(pid)
  }

  readonly property var tabModel: {
    var out = []
    var sources = enabledSources || []
    var hasQueue = false
    for (var i = 0; i < sources.length; i++) {
      var sid = String(sources[i] || "")
      if (!sid) continue
      if (sid === "queue") hasQueue = true
      out.push({ id: sid, label: popup.providerLabel(sid, "") })
    }
    if (!hasQueue) out.unshift({ id: "queue", label: popup.tr("tab.queue", "Queue") })
    return out
  }

  // Right-click context menu overlay state
  property bool contextMenuOpen: false
  property real contextMenuAnchorX: 0
  property real contextMenuAnchorY: 0
  property var contextMenuItems: []

  // In-card hover tooltip state
  property Item tipTarget: null
  property string tipText: ""
  property bool tipVisible: false
  property real tipAnchorX: 0
  property real tipAnchorTopY: 0
  property real tipAnchorBottomY: 0
  property bool manualRefreshPending: false

  function showTip(item, text) {
    if (!item || !text || popup.contextMenuOpen || tabStrip.dragActive || listContainer.dragActive) {
      hideTip(item)
      return
    }
    var pt = item.mapToItem(card, item.width / 2, 0)
    tipTarget = item
    tipText = String(text)
    tipAnchorX = pt.x
    tipAnchorTopY = pt.y
    tipAnchorBottomY = pt.y + item.height
    if (tipVisible) tipDelayTimer.stop()
    else tipDelayTimer.restart()
  }

  function hideTip(item) {
    if (item && tipTarget && item !== tipTarget) return
    tipDelayTimer.stop()
    tipVisible = false
    tipTarget = null
    tipText = ""
  }

  function closeContextMenu() {
    contextMenuOpen = false
    contextMenuItems = []
  }

  function openContextMenu(sourceItem, localX, localY, items) {
    if (!sourceItem || !items || items.length === 0) return
    hideTip(null)
    var pt = sourceItem.mapToItem(card, localX, localY)
    contextMenuAnchorX = pt.x
    contextMenuAnchorY = pt.y
    contextMenuItems = items
    contextMenuOpen = true
  }

  function openSourceContextMenu(sourceItem, localX, localY, clickedTab) {
    var items = []
    var agentTarget = "all"
    if (clickedTab && clickedTab.id === "queue") {
      items.push({
        kind: "action",
        icon: "\u{F0A79}",
        label: popup.tr("menu.clearQueue", "Clear queue"),
        danger: true,
        action: "clear-queue",
        payload: ({})
      })
      items.push({ kind: "separator" })
    }
    if (clickedTab && clickedTab.id && popup.isServiceConnectable(clickedTab.id)) {
      var sid = popup.canonicalServiceId(clickedTab.id)
      var connected = popup.isServiceConnected(sid)
      agentTarget = sid
      items.push({
        kind: "action",
        icon: popup.sourceIcon(sid) || "\u{F0004}",
        iconColor: popup.sourceBrandColor(sid),
        label: connected
          ? popup.tr("menu.manageAccount", "%1 account & setup…").arg(clickedTab.label)
          : popup.tr("menu.connectService", "Connect %1…").arg(clickedTab.label),
        danger: false,
        action: "open-service-setup",
        payload: { service: sid }
      })
    }
    items.push({
      kind: "action",
      icon: "\u{F06A9}",
      label: popup.tr("menu.agentAssistedSetup", "Agent-Assisted Setup…"),
      danger: false,
      action: "open-agent-setup",
      payload: { service: agentTarget }
    })
    items.push({
      kind: "action",
      icon: "\u{F0004}",
      label: popup.tr("menu.accountsSetup", "Accounts & Services…"),
      danger: false,
      action: "open-service-setup",
      payload: { service: "accounts" }
    })
    items.push({
      kind: "action",
      icon: "\u{F0493}",
      label: popup.tr("menu.settings", "Settings…"),
      danger: false,
      action: "open-settings",
      payload: ({})
    })
    items.push({ kind: "separator" })

    if (clickedTab && clickedTab.id && clickedTab.id !== "queue") {
      items.push({
        kind: "action",
        icon: "\u{F0374}",
        label: popup.tr("menu.removeSource", "Remove \"%1\"").arg(clickedTab.label),
        danger: true,
        action: "remove-source",
        payload: { id: clickedTab.id, label: clickedTab.label }
      })
      items.push({ kind: "separator" })
    }

    items.push({ kind: "header", label: popup.tr("menu.addSourceHeader", "Add source") })

    var enabled = enabledSources || []
    var avail = availableProviders || []
    var addCount = 0
    for (var i = 0; i < avail.length; i++) {
      var p = avail[i]
      if (!p || !p.id) continue
      if (enabled.indexOf(p.id) !== -1) continue
      var label = String(p.name || popup.providerLabel(p.id, p.id))
      var pIcon = popup.sourceIcon(p.id)
      items.push({
        kind: "action",
        icon: pIcon !== "" ? pIcon : "\u{F0415}",
        iconColor: popup.sourceBrandColor(p.id),
        label: label,
        danger: false,
        action: "add-source",
        payload: { id: p.id, label: label }
      })
      addCount++
    }
    if (addCount === 0) {
      items.push({ kind: "info", label: popup.tr("menu.allSourcesAdded", "All sources added") })
    }

    items.push({ kind: "separator" })
    items.push({
      kind: "action",
      icon: "\u{F0450}",
      label: popup.tr("menu.resetSources", "Reset default sources"),
      danger: false,
      action: "reset-sources",
      payload: ({})
    })

    openContextMenu(sourceItem, localX, localY, items)
  }

  function openRowContextMenu(sourceItem, localX, localY, rowKind, rowData) {
    if (!rowData) return
    var items = []
    if (popup.activeTab === "queue") {
      var qIdx = Number(rowData.index)
      var qTitle = String(rowData.title || "")
      items.push({
        kind: "action",
        icon: "\u{F040A}",
        label: popup.tr("menu.playNow", "Play now"),
        danger: false,
        action: "play-queue",
        payload: { index: qIdx }
      })
      items.push({
        kind: "action",
        icon: "\u{F0411}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "play-next-queue",
        payload: { index: qIdx, title: qTitle }
      })
      var qSrc = String(rowData.sourceName || "")
      if (qSrc !== "") {
        var qIsVid = !!rowData.sourceIsVideo
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(qSrc, qIsVid),
          iconColor: popup.sourceOpenIconColor(qSrc),
          label: popup.sourceOpenLabel(qSrc, qIsVid),
          danger: false,
          action: "open-source-queue",
          payload: { index: qIdx, title: qTitle }
        })
      }
      items.push({
        kind: "action",
        icon: "\u{F0156}",
        label: popup.tr("menu.removeFromQueue", "Remove from queue"),
        danger: true,
        action: "remove-queue",
        payload: { index: qIdx, title: qTitle }
      })
      items.push({ kind: "separator" })
      items.push({
        kind: "action",
        icon: "\u{F0A79}",
        label: popup.tr("menu.clearQueue", "Clear queue"),
        danger: true,
        action: "clear-queue",
        payload: ({})
      })
    } else if (popup.drillMode === "playlist" || popup.drillMode === "album") {
      var tIdx = Number(rowData.index)
      var tTitle = String(rowData.title || "")
      items.push({
        kind: "action",
        icon: "\u{F040A}",
        label: popup.tr("menu.playNow", "Play now"),
        danger: false,
        action: "play-drill-track",
        payload: { mode: popup.drillMode, provider: popup.drillProvider, id: popup.drillId, index: tIdx }
      })
      items.push({
        kind: "action",
        icon: "\u{F0411}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-drill-track",
        payload: { mode: popup.drillMode, provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0412}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-drill-track",
        payload: { mode: popup.drillMode, provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle, next: false }
      })
      if (popup.activeTab === "podcast" && popup.drillMode === "album") {
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(popup.drillId, true),
          iconColor: popup.sourceOpenIconColor(popup.drillId),
          label: popup.sourceOpenLabel(popup.drillId, true),
          danger: false,
          action: "open-video-album",
          payload: { provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle }
        })
      } else if (popup.hasExternalSource(popup.drillProvider)) {
        var drillIsVid = (popup.drillProvider === "yt" || popup.drillProvider === "youtube")
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(popup.drillProvider, drillIsVid),
          iconColor: popup.sourceOpenIconColor(popup.drillProvider),
          label: popup.sourceOpenLabel(popup.drillProvider, drillIsVid),
          danger: false,
          action: popup.drillMode === "album" ? "open-video-album" : "open-video-playlist",
          payload: { provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle }
        })
      }
      if (popup.canCreatePlaylist) {
        items.push({
          kind: "action",
          icon: "\u{F075A}",
          label: popup.tr("menu.addToPlaylist", "Add to playlist…"),
          danger: false,
          action: "pick-playlist-for-track",
          payload: {
            targetProvider: popup.activeTab,
            sourceKind: popup.drillMode,
            sourceProvider: popup.drillProvider,
            sourceRef: popup.drillId,
            index: tIdx,
            title: tTitle
          }
        })
      }
      if (popup.drillMode === "playlist") {
        items.push({ kind: "separator" })
        if (!!rowData.hidden) {
          items.push({
            kind: "action",
            icon: "\u{F0208}",
            label: popup.tr("menu.unhideTrack", "Unhide track"),
            danger: false,
            action: "unhide-track",
            payload: { provider: popup.drillProvider, id: popup.drillId, key: String(rowData.trackKey || ""), title: tTitle }
          })
          if (popup.drillHiddenCount > 1) {
            items.push({
              kind: "action",
              icon: "\u{F0208}",
              label: popup.tr("menu.unhideAll", "Unhide all (%1)").arg(Commons.I18n.formatNumber(popup.drillHiddenCount)),
              danger: false,
              action: "unhide-all",
              payload: { provider: popup.drillProvider, id: popup.drillId }
            })
          }
        } else {
          items.push({
            kind: "action",
            icon: "\u{F0209}",
            label: popup.tr("menu.hideFromPlaylist", "Hide from playlist"),
            danger: false,
            action: "hide-track",
            payload: { provider: popup.drillProvider, id: popup.drillId, key: String(rowData.trackKey || ""), title: tTitle }
          })
        }
        if (popup.drillCanDelete) {
          items.push({
            kind: "action",
            icon: "\u{F0156}",
            label: popup.tr("menu.removeFromPlaylist", "Remove from playlist"),
            danger: true,
            action: "remove-from-playlist",
            payload: { provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle }
          })
        }
      }
    } else if (popup.searchActive && !popup.inDrillDown && rowKind === "track") {
      var sIdx = Number(rowData.index)
      var sTitle = String(rowData.title || "")
      var sProv = popup.searchProvider || popup.activeTab
      items.push({
        kind: "action",
        icon: "\u{F040A}",
        label: popup.tr("menu.playNow", "Play now"),
        danger: false,
        action: "play-search-track",
        payload: { provider: sProv, query: popup.searchQuery, index: sIdx }
      })
      items.push({
        kind: "action",
        icon: "\u{F0411}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-search-track",
        payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0412}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-search-track",
        payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle, next: false }
      })
      if (popup.canCreatePlaylist) {
        items.push({
          kind: "action",
          icon: "\u{F075A}",
          label: popup.tr("menu.addToPlaylist", "Add to playlist…"),
          danger: false,
          action: "pick-playlist-for-track",
          payload: {
            targetProvider: popup.activeTab,
            sourceKind: "search",
            sourceProvider: sProv,
            sourceRef: popup.searchQuery,
            index: sIdx,
            title: sTitle
          }
        })
      }
      if (popup.activeTab === "podcast") {
        var podSrcHint = rowData.source || rowData.id
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(podSrcHint, true),
          iconColor: popup.sourceOpenIconColor(podSrcHint),
          label: popup.sourceOpenLabel(podSrcHint, true),
          danger: false,
          action: "open-video-search",
          payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle }
        })
        var sPodId = String(rowData.id || "")
        items.push({ kind: "separator" })
        if (sPodId !== "" && popup.isPodcastSaved(sPodId)) {
          items.push({
            kind: "action",
            icon: "\u{F0A7A}",
            label: popup.tr("menu.removePodcast", "Remove from Podcasts"),
            danger: true,
            action: "remove-podcast",
            payload: { id: sPodId, title: sTitle }
          })
        } else {
          items.push({
            kind: "action",
            icon: "\u{F0415}",
            label: popup.tr("menu.addPodcast", "Add to Podcasts"),
            danger: false,
            action: "add-podcast",
            payload: { query: popup.searchQuery, index: sIdx, title: sTitle }
          })
        }
      } else if (popup.hasExternalSource(sProv)) {
        var sIsVid = (sProv === "yt" || sProv === "youtube")
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(sProv, sIsVid),
          iconColor: popup.sourceOpenIconColor(sProv),
          label: popup.sourceOpenLabel(sProv, sIsVid),
          danger: false,
          action: "open-video-search",
          payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle }
        })
      }
    } else if (popup.activeTab === "podcast" && !popup.searchActive && !popup.inDrillDown && rowKind === "track") {
      var spId = String(rowData.id || "")
      var spTitle = String(rowData.title || rowData.name || "")
      items.push({
        kind: "action",
        icon: "\u{F040A}",
        label: popup.tr("menu.playNow", "Play now"),
        danger: false,
        action: "play-saved-podcast",
        payload: { id: spId }
      })
      items.push({
        kind: "action",
        icon: "\u{F0411}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-saved-podcast",
        payload: { id: spId, title: spTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0412}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-saved-podcast",
        payload: { id: spId, title: spTitle, next: false }
      })
      var savedPodHint = rowData.source || rowData.provider || rowData.id
      items.push({
        kind: "action",
        icon: popup.sourceOpenIcon(savedPodHint, true),
        iconColor: popup.sourceOpenIconColor(savedPodHint),
        label: popup.sourceOpenLabel(savedPodHint, true),
        danger: false,
        action: "open-video-saved",
        payload: { id: spId, title: spTitle }
      })
      items.push({
        kind: "action",
        icon: "\uF160",
        label: popup.tr("menu.sortPodcasts", "Sort podcasts…"),
        danger: false,
        action: "open-playlist-sort-submenu",
        payload: { provider: "podcast" }
      })
      items.push({ kind: "separator" })
      items.push({
        kind: "action",
        icon: "\u{F0A7A}",
        label: popup.tr("menu.removePodcast", "Remove from Podcasts"),
        danger: true,
        action: "remove-podcast",
        payload: { id: spId, title: spTitle }
      })
    } else if (rowKind === "playlist" || rowKind === "album") {
      var prov = String(rowData.provider || popup.activeTab)
      var cid = String(rowData.id || "")
      var cname = String(rowData.name || "")
      items.push({
        kind: "action",
        icon: "\u{F024B}",
        label: popup.tr("menu.open", "Open"),
        danger: false,
        action: "open-collection",
        payload: { rowKind: rowKind, provider: prov, id: cid, name: cname, writable: !!rowData.writable, canRemoveTrack: !!rowData.canRemoveTrack }
      })
      items.push({
        kind: "action",
        icon: "\u{F040A}",
        label: popup.tr("action.playAll", "Play all"),
        danger: false,
        action: "play-collection",
        payload: { rowKind: rowKind, provider: prov, id: cid }
      })
      items.push({
        kind: "action",
        icon: "\u{F0412}",
        label: popup.tr("menu.addAllToQueue", "Add all to queue"),
        danger: false,
        action: "enqueue-collection",
        payload: { rowKind: rowKind, provider: prov, id: cid, name: cname }
      })
      if (popup.activeTab !== "podcast" && (prov === "spotify" || ((prov === "ytmusic" || prov === "yt" || prov === "youtube") && rowKind === "playlist" && cid.indexOf("local-yt:") !== 0))) {
        items.push({
          kind: "action",
          icon: popup.sourceOpenIcon(prov, false),
          iconColor: popup.sourceOpenIconColor(prov),
          label: popup.sourceOpenLabel(prov, false),
          danger: false,
          action: "open-source-collection",
          payload: { provider: prov, rowKind: rowKind, id: cid, name: cname }
        })
      }
      if (rowKind === "playlist" && !popup.inDrillDown && !popup.searchActive && popup.activeTab !== "podcast") {
        items.push({
          kind: "action",
          icon: "\uF160",
          label: popup.tr("menu.sortPlaylists", "Sort playlists…"),
          danger: false,
          action: "open-playlist-sort-submenu",
          payload: { provider: prov }
        })
      } else if (popup.activeTab === "podcast" && !popup.inDrillDown && !popup.searchActive) {
        items.push({
          kind: "action",
          icon: "\uF160",
          label: popup.tr("menu.sortPodcasts", "Sort podcasts…"),
          danger: false,
          action: "open-playlist-sort-submenu",
          payload: { provider: "podcast" }
        })
      }
      if (popup.activeTab === "podcast" && !popup.inDrillDown) {
        items.push({ kind: "separator" })
        if (popup.searchActive) {
          if (cid !== "" && popup.isPodcastSaved(cid)) {
            items.push({
              kind: "action",
              icon: "\u{F0A7A}",
              label: popup.tr("menu.removePodcast", "Remove from Podcasts"),
              danger: true,
              action: "remove-podcast",
              payload: { id: cid, title: cname }
            })
          } else {
            items.push({
              kind: "action",
              icon: "\u{F0415}",
              label: popup.tr("menu.addPodcast", "Add to Podcasts"),
              danger: false,
              action: "add-podcast",
              payload: { query: popup.searchQuery, index: Number(rowData.index), title: cname }
            })
          }
        } else {
          items.push({
            kind: "action",
            icon: "\u{F0A7A}",
            label: popup.tr("menu.removePodcast", "Remove from Podcasts"),
            danger: true,
            action: "remove-podcast",
            payload: { id: cid, title: cname }
          })
        }
      } else if (rowKind === "playlist") {
        if (popup.canHidePlaylists || !!rowData.canDelete) {
          items.push({ kind: "separator" })
        }
        if (popup.canHidePlaylists) {
          if (!!rowData.hidden) {
            items.push({
              kind: "action",
              icon: "\u{F0208}",
              label: popup.tr("menu.unhidePlaylist", "Unhide playlist"),
              danger: false,
              action: "unhide-playlist",
              payload: { provider: prov, id: cid, name: cname }
            })
            if (popup.currentHiddenPlaylistsCount > 1) {
              items.push({
                kind: "action",
                icon: "\u{F0208}",
                label: popup.tr("menu.unhideAll", "Unhide all (%1)").arg(Commons.I18n.formatNumber(popup.currentHiddenPlaylistsCount)),
                danger: false,
                action: "unhide-all-playlists",
                payload: { provider: prov }
              })
            }
          } else {
            items.push({
              kind: "action",
              icon: "\u{F0209}",
              label: popup.tr("menu.hidePlaylist", "Hide playlist"),
              danger: false,
              action: "hide-playlist",
              payload: { provider: prov, id: cid, name: cname }
            })
          }
        }
        if (!!rowData.canDelete) {
          items.push({
            kind: "action",
            icon: "\u{F0A7A}",
            label: popup.tr("menu.deletePlaylist", "Delete playlist"),
            danger: true,
            action: "delete-playlist",
            payload: { provider: prov, id: cid, name: cname }
          })
        }
      }
    } else if (rowKind === "artist") {
      items.push({
        kind: "action",
        icon: "\u{F0004}",
        label: popup.tr("menu.openArtist", "View albums"),
        danger: false,
        action: "open-artist",
        payload: { provider: String(rowData.provider || popup.activeTab), id: String(rowData.id || ""), name: String(rowData.name || "") }
      })
    }

    openContextMenu(sourceItem, localX, localY, items)
  }

  function playlistSortLabel(mode) {
    var m = String(mode || "default")
    if (m === "name_asc") return popup.tr("sort.nameAsc", "Name (A–Z)")
    if (m === "name_desc") return popup.tr("sort.nameDesc", "Name (Z–A)")
    if (m === "custom") return popup.tr("sort.custom", "Custom order")
    return popup.tr("sort.default", "Default order")
  }

  function playlistSortIcon(mode) {
    var m = String(mode || "default")
    if (m === "name_desc") return "\uF161"
    return "\uF160"
  }

  function buildPlaylistSortMenuItems(prov) {
    var p = String(prov || popup.activeTab)
    var isPod = (p === "podcast")
    var curMode = String((popup.playlistSortModeByProvider || {})[p] || "default")
    var hasCustom = !!((popup.playlistHasCustomByProvider || {})[p])
    var items = [
      { kind: "header", label: isPod ? popup.tr("menu.sortPodcastsHeader", "Sort podcasts") : popup.tr("menu.sortPlaylistsHeader", "Sort playlists") },
      {
        kind: "action",
        icon: curMode === "default" ? "\u{F012C}" : "\uF160",
        label: isPod ? popup.tr("sort.defaultPodcast", "By creator (default)") : popup.tr("sort.default", "Default order"),
        active: curMode === "default",
        danger: false,
        action: "set-playlist-sort",
        payload: { provider: p, mode: "default" }
      },
      {
        kind: "action",
        icon: curMode === "name_asc" ? "\u{F012C}" : "\uF160",
        label: popup.tr("sort.nameAsc", "Name (A–Z)"),
        active: curMode === "name_asc",
        danger: false,
        action: "set-playlist-sort",
        payload: { provider: p, mode: "name_asc" }
      },
      {
        kind: "action",
        icon: curMode === "name_desc" ? "\u{F012C}" : "\uF161",
        label: popup.tr("sort.nameDesc", "Name (Z–A)"),
        active: curMode === "name_desc",
        danger: false,
        action: "set-playlist-sort",
        payload: { provider: p, mode: "name_desc" }
      }
    ]
    if (hasCustom) {
      items.push({
        kind: "action",
        icon: curMode === "custom" ? "\u{F012C}" : "\u{F04E2}",
        label: popup.tr("sort.custom", "Custom order"),
        active: curMode === "custom",
        danger: false,
        action: "set-playlist-sort",
        payload: { provider: p, mode: "custom" }
      })
    }
    items.push({ kind: "separator" })
    items.push({ kind: "info", label: isPod ? popup.tr("sort.dragHintPodcast", "Drag podcast icon up or down to reorder") : popup.tr("sort.dragHint", "Drag playlist icon up or down to reorder") })
    if (hasCustom) {
      items.push({
        kind: "action",
        icon: "\u{F0450}",
        label: popup.tr("menu.resetPlaylistOrder", "Reset custom order"),
        danger: false,
        action: "reset-playlist-order",
        payload: { provider: p }
      })
    }
    return items
  }

  function openPlaylistSortMenu(sourceItem, localX, localY, prov) {
    openContextMenu(sourceItem, localX, localY, buildPlaylistSortMenuItems(prov))
  }

  function openPlaylistSortSubmenu(prov) {
    contextMenuItems = buildPlaylistSortMenuItems(prov)
    contextMenuOpen = true
  }

  function openAddToPlaylistPicker(p) {
    var targetProv = String(p.targetProvider || popup.activeTab)
    var list = popup.playlistsByProvider[targetProv] || []
    var items = []
    items.push({ kind: "header", label: popup.tr("menu.addToPlaylistHeader", "Add to playlist") })
    items.push({
      kind: "action",
      icon: "\u{F0415}",
      label: popup.tr("menu.newPlaylist", "New playlist…"),
      danger: false,
      action: "start-create-playlist",
      payload: ({})
    })
    items.push({ kind: "separator" })
    var count = 0
    for (var i = 0; i < list.length; i++) {
      var pl = list[i]
      if (!pl || !pl.writable || !pl.id || !!pl.hidden) continue
      items.push({
        kind: "action",
        icon: "\u{F0CB8}",
        label: String(pl.name || pl.id),
        danger: false,
        action: "add-to-playlist",
        payload: {
          targetProvider: targetProv,
          targetId: String(pl.id),
          targetName: String(pl.name || pl.id),
          sourceKind: String(p.sourceKind || "search"),
          sourceProvider: String(p.sourceProvider || targetProv),
          sourceRef: String(p.sourceRef || ""),
          index: Number(p.index),
          title: String(p.title || "")
        }
      })
      count++
    }
    if (count === 0) {
      items.push({ kind: "info", label: popup.tr("menu.noWritablePlaylists", "No playlists yet — create one above") })
    }
    contextMenuItems = items
    contextMenuOpen = true
  }

  function runContextMenuAction(entry) {
    closeContextMenu()
    if (!entry || entry.kind !== "action") return
    var p = entry.payload || ({})
    switch (entry.action) {
      case "play-queue":
        popup.playQueueIndex(Number(p.index))
        break
      case "play-next-queue":
        popup.playNextQueueIndex(Number(p.index), String(p.title || ""))
        break
      case "remove-queue":
        popup.removeQueueIndex(Number(p.index), String(p.title || ""))
        break
      case "clear-queue":
        popup.clearQueue()
        break
      case "play-drill-track":
        if (p.mode === "album") popup.playAlbumTrack(String(p.provider), String(p.id), Number(p.index))
        else popup.playPlaylistTrack(String(p.provider), String(p.id), Number(p.index))
        break
      case "enqueue-drill-track":
        if (p.mode === "album") popup.enqueueAlbumTrack(String(p.provider), String(p.id), Number(p.index), String(p.title || ""), !!p.next)
        else popup.enqueuePlaylistTrack(String(p.provider), String(p.id), Number(p.index), String(p.title || ""), !!p.next)
        break
      case "play-search-track":
        popup.playSearchTrack(String(p.provider), String(p.query), Number(p.index))
        break
      case "enqueue-search-track":
        popup.enqueueSearchTrack(String(p.provider), String(p.query), Number(p.index), String(p.title || ""), !!p.next)
        break
      case "add-podcast":
        popup.addSavedPodcast(String(p.query), Number(p.index), String(p.title || ""))
        break
      case "remove-podcast":
        popup.removeSavedPodcast(String(p.id), String(p.title || ""))
        break
      case "play-saved-podcast":
        popup.playSavedPodcast(String(p.id))
        break
      case "enqueue-saved-podcast":
        popup.enqueueSavedPodcast(String(p.id), String(p.title || ""), !!p.next)
        break
      case "pick-playlist-for-track":
        popup.openAddToPlaylistPicker(p)
        break
      case "start-create-playlist":
        popup.startCreatePlaylist()
        break
      case "add-to-playlist":
        popup.addTrackToPlaylist(
          String(p.targetProvider),
          String(p.targetId),
          String(p.targetName),
          String(p.sourceKind),
          String(p.sourceProvider),
          String(p.sourceRef),
          Number(p.index),
          String(p.title || "")
        )
        break
      case "remove-from-playlist":
        popup.removeTrackFromPlaylist(String(p.provider), String(p.id), Number(p.index), String(p.title || ""))
        break
      case "hide-track":
        popup.hideTrackInPlaylist(String(p.provider), String(p.id), String(p.key), String(p.title || ""))
        break
      case "unhide-track":
        popup.unhideTrackInPlaylist(String(p.provider), String(p.id), String(p.key), String(p.title || ""))
        break
      case "unhide-all":
        popup.unhideAllInPlaylist(String(p.provider), String(p.id))
        break
      case "toggle-show-hidden":
        popup.showHiddenTracks = !popup.showHiddenTracks
        break
      case "delete-playlist":
        popup.deletePlaylist(String(p.provider), String(p.id), String(p.name || ""))
        break
      case "hide-playlist":
        popup.hidePlaylist(String(p.provider || popup.activeTab), String(p.id), String(p.name || ""))
        break
      case "unhide-playlist":
        popup.unhidePlaylist(String(p.provider || popup.activeTab), String(p.id), String(p.name || ""))
        break
      case "unhide-all-playlists":
        popup.unhideAllPlaylists(String(p.provider || popup.activeTab))
        break
      case "toggle-show-hidden-playlists":
        popup.showHiddenPlaylists = !popup.showHiddenPlaylists
        break
      case "open-playlist-sort-submenu":
        popup.openPlaylistSortSubmenu(String(p.provider || popup.activeTab))
        break
      case "set-playlist-sort":
        popup.setPlaylistSortMode(String(p.provider || popup.activeTab), String(p.mode || "default"))
        break
      case "reset-playlist-order":
        popup.resetPlaylistCustomOrder(String(p.provider || popup.activeTab))
        break
      case "open-video-current":
        popup.openVideoCurrent()
        break
      case "open-source-queue":
        popup.openSourceQueue(Number(p.index), String(p.title || ""))
        break
      case "open-video-playlist":
        popup.openVideoPlaylist(String(p.provider), String(p.id), Number(p.index), String(p.title || ""))
        break
      case "open-video-album":
        popup.openVideoAlbum(String(p.provider), String(p.id), Number(p.index), String(p.title || ""))
        break
      case "open-video-search":
        popup.openVideoSearch(String(p.provider), String(p.query), Number(p.index), String(p.title || ""))
        break
      case "open-video-saved":
        popup.openVideoSaved(String(p.id), String(p.title || ""))
        break
      case "open-source-collection":
        popup.openSourceCollection(String(p.provider), String(p.rowKind), String(p.id), String(p.name || ""))
        break
      case "open-collection":
        if (p.rowKind === "album") popup.openAlbumTracks(String(p.provider), String(p.id), String(p.name), popup.drillMode === "artist")
        else popup.openPlaylistTracks(String(p.provider), String(p.id), String(p.name), !!p.writable, !!p.canRemoveTrack)
        break
      case "play-collection":
        if (p.rowKind === "album") popup.playAlbum(String(p.provider), String(p.id), 0)
        else popup.playPlaylist(String(p.provider), String(p.id), 0)
        break
      case "enqueue-collection":
        if (p.rowKind === "album") popup.enqueueAlbum(String(p.provider), String(p.id), String(p.name || ""))
        else popup.enqueuePlaylist(String(p.provider), String(p.id), String(p.name || ""))
        break
      case "open-artist":
        popup.openArtistAlbums(String(p.provider), String(p.id), String(p.name))
        break
      case "add-source":
        popup.addSource(String(p.id), String(p.label || ""))
        break
      case "remove-source":
        popup.removeSource(String(p.id), String(p.label || ""))
        break
      case "reset-sources":
        popup.resetSources()
        break
      case "open-service-setup":
        popup.openServiceSetup(String(p.service || "accounts"))
        break
      case "open-agent-setup":
        popup.openAgentSetup(String(p.service || "all"))
        break
      case "open-settings":
        popup.openSettings()
        break
    }
  }

  // Service sign-in status, guided setup & Agent-Assisted Setup state
  property var serviceStatus: ({})
  property var installedBrowsers: []
  property var installedAgents: []
  property var agentPrompts: ({})
  property bool cliampInstalled: true
  property bool cliampRunning: false
  property string setupPanelMode: ""
  property string agentPromptTarget: "all"
  property string selectedAgentId: ""
  property bool connectingService: false

  readonly property bool hasDisconnectedService: !isServiceConnected("spotify") || !isServiceConnected("ytmusic")

  readonly property string currentAgentPromptText: {
    var tgt = String(agentPromptTarget || "all")
    if (agentPrompts && agentPrompts[tgt]) return String(agentPrompts[tgt])
    if (tgt === "spotify") {
      return "Help me set up and connect my Spotify account in Cliamp on Omarchy. Show clear click-by-click instructions and automatically open https://developer.spotify.com/dashboard (Redirect URI: http://127.0.0.1:19872/login, Web API), plus https://developer.spotify.com/dashboard/soloist and https://open.spotify.com if using Soloist, then run `cliamp setup spotify` and restart Cliamp."
    }
    if (tgt === "ytmusic") {
      return "Help me set up and connect my YouTube Music account in Cliamp on Omarchy. Open https://music.youtube.com via `xdg-open`, ensure the `ytmusic` plugin is installed, configure `[ytmusic]` browser cookies or OAuth in `~/.config/cliamp/config.toml` (0600 permissions), restart Cliamp, and verify `ytmusic` works."
    }
    if (tgt === "navidrome") {
      return "Help me connect my Navidrome server in Cliamp on Omarchy by testing `/rest/ping.view` and configuring `[navidrome]` in `~/.config/cliamp/config.toml` with 0600 permissions."
    }
    return "Help me set up and connect BOTH my Spotify and YouTube Music accounts in Cliamp on this fresh Omarchy install. Show click-by-click instructions and open https://developer.spotify.com/dashboard (Redirect URI: http://127.0.0.1:19872/login), https://developer.spotify.com/dashboard/soloist (if using Soloist), and https://music.youtube.com via `xdg-open`, then verify both appear in `cliamp remote call provider.list`."
  }

  function isServiceConnectable(tab) {
    var t = String(tab || "")
    return t === "spotify" || t === "ytmusic" || t === "yt" || t === "youtube" || t === "navidrome"
  }

  function canonicalServiceId(tab) {
    var t = String(tab || "")
    if (t === "yt" || t === "youtube") return "ytmusic"
    return t
  }

  function isServiceConnected(tab) {
    var sid = canonicalServiceId(tab)
    if (!serviceStatus || !serviceStatus[sid]) return false
    return !!serviceStatus[sid].connected
  }

  function serviceDetail(sid) {
    if (!serviceStatus || !serviceStatus[sid]) return ""
    return String(serviceStatus[sid].detail || "")
  }

  function openServiceSetup(mode) {
    closeContextMenu()
    clearDrill()
    clearSearch()
    cancelCreatePlaylist()
    errorText = ""
    setupPanelMode = String(mode || "accounts")
    if (setupPanelMode === "navidrome") {
      var navSt = (serviceStatus && serviceStatus.navidrome) ? serviceStatus.navidrome : ({})
      if (navUrlInput && navUrlInput.text === "" && navSt.url) navUrlInput.text = String(navSt.url)
      if (navUserInput && navUserInput.text === "" && navSt.user) navUserInput.text = String(navSt.user)
      if (navPassInput) navPassInput.text = ""
      Qt.callLater(function() { if (popup.open && navUrlInput) navUrlInput.forceActiveFocus() })
    }
  }

  function openAgentSetup(target) {
    closeContextMenu()
    clearDrill()
    clearSearch()
    cancelCreatePlaylist()
    errorText = ""
    var t = String(target || "all")
    if (t !== "all" && t !== "spotify" && t !== "ytmusic" && t !== "navidrome") t = "all"
    agentPromptTarget = t
    if (selectedAgentId === "" && installedAgents && installedAgents.length > 0 && installedAgents[0].id) {
      selectedAgentId = String(installedAgents[0].id)
    }
    setupPanelMode = "agent"
  }

  function openSettings() {
    closeContextMenu()
    clearDrill()
    clearSearch()
    cancelCreatePlaylist()
    errorText = ""
    setupPanelMode = "settings"
  }

  function updateUiPref(key, value) {
    if (owner && typeof owner.setUiPref === "function") {
      owner.setUiPref(key, value)
    } else {
      var wireVal = (typeof value === "boolean") ? (value ? "true" : "false") : String(value)
      runCtl("ui-pref", String(key), ["set-ui-pref", String(key), wireVal])
    }
  }

  function clearPluginCache() {
    errorText = ""
    runCtl("clear-cache", "clear-cache", ["clear-cache"])
  }

  function closeServiceSetup() {
    popup.recordingHotkey = false
    if (setupPanelMode === "shortcuts") {
      setupPanelMode = "settings"
      errorText = ""
      return
    }
    setupPanelMode = ""
    errorText = ""
  }

  function connectYtMusicBrowser(cookiesFrom, label) {
    errorText = ""
    connectingService = true
    pendingToastTitle = String(label || cookiesFrom)
    runCtl("action", "connect-ytmusic", ["connect-ytmusic", String(cookiesFrom)])
  }

  function connectNavidromeAccount(url, user, password) {
    var u = String(url || "").trim()
    var un = String(user || "").trim()
    var pw = String(password || "")
    if (!u || !un || !pw) {
      errorText = popup.tr("setup.navFillAll", "Enter server URL, username, and password")
      return
    }
    errorText = ""
    connectingService = true
    runCtl("action", "connect-navidrome", ["connect-navidrome", u, un], JSON.stringify({ password: pw }) + "\n")
  }

  function launchSetupWizard(target, label) {
    errorText = ""
    pendingToastTitle = String(label || target)
    runCtl("setup-launch", String(target), ["launch-setup", String(target)])
  }

  function openServiceLoginPage(service) {
    errorText = ""
    runCtl("setup-launch", "login:" + String(service), ["open-service-login", String(service)])
  }

  function launchAgentSetup(service, agentId) {
    errorText = ""
    var svc = String(service || agentPromptTarget || "all")
    var aid = String(agentId !== undefined ? agentId : selectedAgentId)
    var args = ["launch-agent-setup", svc]
    if (aid !== "") args.push(aid)
    runCtl("setup-launch", "agent:" + svc, args)
  }

  function copyAgentPrompt(service) {
    errorText = ""
    var svc = String(service || agentPromptTarget || "all")
    runCtl("setup-launch", "copy-prompt:" + svc, ["copy-agent-prompt", svc])
  }

  function refreshServicesAndReload() {
    errorText = ""
    playlistsByProvider = ({})
    navArtists = null
    navAlbums = null
    runCtl("snapshot", "refresh-services", ["snapshot"])
  }

  // Navidrome sub-tab: "artists" | "albums" | "playlists"
  property string navSubTab: "artists"

  // Search state for Spotify, Navidrome, YouTube & Podcast tabs
  property string searchQuery: ""
  property string searchProvider: ""
  property var searchResults: []
  property bool searching: false
  property bool spotifySignedIn: false
  property bool canWatchVideo: false
  property string videoSource: ""
  property bool videoSourceIsVideo: false
  property string podcastSearchFilter: "all"
  property bool creatingPlaylist: false
  property string pendingPlaylistName: ""

  // Cached collections
  property var playlistsByProvider: ({})
  property var playlistSortModeByProvider: ({})
  property var playlistHasCustomByProvider: ({})
  property var hiddenPlaylistsCountByProvider: ({})
  property bool showHiddenPlaylists: false
  property var navArtists: null
  property var navAlbums: null

  // Drill-down state:
  //   mode: "" | "playlist" | "artist" | "album"
  //   For Artist -> Album -> Tracks, we remember artistId/artistName so Back returns to that artist's albums.
  property string drillMode: ""
  property string drillProvider: ""
  property string drillId: ""
  property string drillName: ""
  property bool drillWritable: false
  property bool drillCanDelete: false
  property int drillHiddenCount: 0
  property bool showHiddenTracks: false
  property string drillParentArtistId: ""
  property string drillParentArtistName: ""
  property var drillArtistAlbums: []
  property var drillTracks: []

  property bool loadingSnap: false
  property bool loadingList: false
  property string errorText: ""
  property string toastText: ""
  property string pendingToastTitle: ""

  function showToast(msg) {
    toastText = String(msg || "")
    if (toastText !== "") toastTimer.restart()
    else toastTimer.stop()
  }

  readonly property bool isPlaying: playState === "playing" || (playState === "" && mprisPlaying)
  readonly property string shownTitle: snapTitle !== "" ? snapTitle : mprisTitle
  readonly property string shownArtist: snapArtist !== "" ? snapArtist : mprisArtist
  readonly property string shownAlbum: snapAlbum !== "" ? snapAlbum : mprisAlbum
  readonly property string shownArtUrl: snapArtUrl !== "" ? snapArtUrl : mprisArtUrl
  readonly property bool showProgressBar: trackDuration > 0 && shownTitle !== ""
  readonly property real displayedPosition: {
    var raw = seekingDrag ? seekPreviewPos : trackPosition
    if (trackDuration > 0) return Math.max(0, Math.min(trackDuration, raw))
    return Math.max(0, raw)
  }

  function fmtTime(secs) {
    var total = Math.max(0, Math.floor(Number(secs) || 0))
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    var sStr = s < 10 ? ("0" + s) : String(s)
    if (h > 0) {
      var mStr = m < 10 ? ("0" + m) : String(m)
      return h + ":" + mStr + ":" + sStr
    }
    return m + ":" + sStr
  }

  function seekTo(seconds) {
    if (!trackSeekable || trackDuration <= 0) return
    var target = Math.max(0, Math.min(trackDuration, Number(seconds) || 0))
    trackPosition = target
    errorText = ""
    runCtl("seek", "seek", ["seek", String(Math.round(target * 100) / 100)])
  }
  readonly property string drillAlbumArt: {
    if (drillMode !== "album" || !drillTracks || drillTracks.length === 0) return ""
    for (var i = 0; i < drillTracks.length; i++) {
      if (drillTracks[i] && drillTracks[i].artUrl) return String(drillTracks[i].artUrl)
    }
    return ""
  }
  readonly property string activeSetupService: {
    if (setupPanelMode !== "") return setupPanelMode
    if (!inDrillDown && isServiceConnectable(activeTab) && !isServiceConnected(activeTab)) {
      return canonicalServiceId(activeTab)
    }
    return ""
  }
  readonly property bool showingSetupCard: activeSetupService !== ""
  readonly property bool inDrillDown: activeTab !== "queue" && drillMode !== "" && !showingSetupCard
  readonly property bool showNavSubTabs: activeTab === "navidrome" && !inDrillDown && !showingSetupCard
  readonly property bool isSearchTab: activeTab === "spotify" || activeTab === "ytmusic" || activeTab === "yt" || activeTab === "youtube" || activeTab === "navidrome" || activeTab === "local" || activeTab === "podcast"
  readonly property bool canCreatePlaylist: !showingSetupCard && (activeTab === "spotify" || activeTab === "navidrome" || activeTab === "local" || activeTab === "ytmusic" || activeTab === "yt" || activeTab === "youtube")
  readonly property bool canSortPlaylists: !showingSetupCard && !inDrillDown && !searchActive && ((currentRowKind === "playlist" && activeTab !== "queue") || activeTab === "podcast")
  readonly property bool canHidePlaylists: !showingSetupCard && !inDrillDown && !searchActive && currentRowKind === "playlist" && (activeTab === "spotify" || activeTab === "ytmusic" || activeTab === "yt" || activeTab === "youtube")
  readonly property int currentHiddenPlaylistsCount: canHidePlaylists ? Number((hiddenPlaylistsCountByProvider || {})[activeTab] || 0) : 0
  readonly property string currentPlaylistSortMode: String((playlistSortModeByProvider || {})[activeTab] || "default")
  readonly property bool currentPlaylistHasCustom: !!((playlistHasCustomByProvider || {})[activeTab])
  readonly property bool showSearchBar: isSearchTab && !inDrillDown && !showingSetupCard
  readonly property bool showCreateBar: canCreatePlaylist && creatingPlaylist && !inDrillDown && !showingSetupCard
  readonly property bool searchActive: isSearchTab && searchQuery !== "" && searchProvider === activeTab && !showingSetupCard
  readonly property bool showPodcastFilter: activeTab === "podcast" && !inDrillDown && !showingSetupCard

  onMprisTitleChanged: {
    if (popup.open && mprisTitle !== "" && mprisTitle !== snapTitle && !ctlProc.running) {
      runCtl("snapshot", "snap", ["snapshot"])
    }
  }

  // Row kind currently displayed in ListView: "track" | "playlist" | "artist" | "album"
  readonly property string currentRowKind: {
    if (activeTab === "queue") return "track"
    if (drillMode === "playlist" || drillMode === "album") return "track"
    if (drillMode === "artist") return "album"
    if (searchActive) return "track"
    if (activeTab === "navidrome") {
      if (navSubTab === "artists") return "artist"
      if (navSubTab === "albums") return "album"
    }
    return "playlist"
  }

  readonly property var currentListModel: {
    if (activeTab === "queue") return queueItems || []
    if (drillMode === "playlist") {
      var listP = drillTracks || []
      if (showHiddenTracks) return listP
      var vis = []
      for (var j = 0; j < listP.length; j++) {
        if (listP[j] && !listP[j].hidden) vis.push(listP[j])
      }
      return vis
    }
    if (drillMode === "album") return drillTracks || []
    if (drillMode === "artist") return drillArtistAlbums || []
    if (searchActive) {
      var list = searchResults || []
      if (activeTab === "podcast" && podcastSearchFilter !== "all") {
        var filtered = []
        for (var i = 0; i < list.length; i++) {
          var item = list[i]
          if (item && String(item.source || item.provider || "podcast") === podcastSearchFilter) {
            filtered.push(item)
          }
        }
        return filtered
      }
      return list
    }
    if (activeTab === "navidrome") {
      if (navSubTab === "artists") return navArtists || []
      if (navSubTab === "albums") return navAlbums || []
    }
    var rawPlaylists = playlistsByProvider[activeTab] || []
    if (activeTab === "podcast" && podcastSearchFilter !== "all") {
      var podFiltered = []
      for (var pf = 0; pf < rawPlaylists.length; pf++) {
        var pe = rawPlaylists[pf]
        if (pe && String(pe.source || pe.provider || "podcast") === podcastSearchFilter) {
          podFiltered.push(pe)
        }
      }
      return podFiltered
    }
    if (canHidePlaylists && !showHiddenPlaylists) {
      var visPl = []
      for (var k = 0; k < rawPlaylists.length; k++) {
        if (rawPlaylists[k] && !rawPlaylists[k].hidden) visPl.push(rawPlaylists[k])
      }
      return visPl
    }
    return rawPlaylists
  }

  function tr(key, fallback) {
    return strings ? strings.t(key) : (fallback || key)
  }

  function trn(key, count, fallback) {
    return strings ? strings.tn(key, count) : (fallback || key)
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
    drillWritable = false
    drillCanDelete = false
    drillHiddenCount = 0
    showHiddenTracks = false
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

  function runCtl(kind, tag, args, stdinPayload) {
    var payload = (stdinPayload !== undefined && stdinPayload !== null) ? String(stdinPayload) : ""
    if (ctlProc.running) {
      if (kind === "progress") return
      pendingOp = { kind: kind, tag: tag, args: args, stdinPayload: payload }
      return
    }
    runningKind = kind
    runningTag = tag
    stdoutBuf = ""
    if (kind === "snapshot" || kind === "action") loadingSnap = true
    else if (kind !== "progress" && kind !== "seek") loadingList = true
    ctlProc.stdinPayload = payload
    ctlProc.sendStdin = payload !== ""
    ctlProc.stdinEnabled = ctlProc.sendStdin
    ctlProc.command = ["python3", "-I", ctlScript].concat(args)
    ctlProc.running = true
  }

  function applyProgress(obj) {
    if (obj.state !== undefined) playState = String(obj.state || "stopped")
    if (obj.duration !== undefined && obj.duration !== null) trackDuration = Math.max(0, Number(obj.duration) || 0)
    if (obj.seekable !== undefined) trackSeekable = !!obj.seekable
    if (!seekingDrag && obj.position !== undefined && obj.position !== null) {
      var p = Math.max(0, Number(obj.position) || 0)
      trackPosition = trackDuration > 0 ? Math.min(trackDuration, p) : p
    }
  }

  function applySnapshot(obj) {
    playState = String(obj.state || "stopped")
    snapTitle = String(obj.title || "")
    snapArtist = String(obj.artist || "")
    snapAlbum = String(obj.album || "")
    snapArtUrl = String(obj.artUrl || "")
    currentIndex = (obj.index !== undefined && obj.index !== null) ? Number(obj.index) : -1
    shuffleOn = !!obj.shuffle
    repeatMode = String(obj.repeat || "Off")
    var nextQueue = Array.isArray(obj.queue) ? obj.queue : []
    var queueChanged = nextQueue.length !== queueItems.length
    if (!queueChanged) {
      for (var qi = 0; qi < nextQueue.length; qi++) {
        var a = queueItems[qi]
        var b = nextQueue[qi]
        if (!a || !b || a.index !== b.index || a.title !== b.title || a.artist !== b.artist || a.duration !== b.duration) {
          queueChanged = true
          break
        }
      }
    }
    if (queueChanged) {
      var savedQueueY = (popup.activeTab === "queue" && typeof listView !== "undefined" && listView) ? listView.contentY : 0
      queueItems = nextQueue
      if (popup.activeTab === "queue" && savedQueueY > 0 && typeof listView !== "undefined" && listView) {
        Qt.callLater(function() {
          if (popup.open && popup.activeTab === "queue" && listView) {
            var maxY = Math.max(0, listView.contentHeight - listView.height)
            listView.contentY = Math.min(savedQueueY, maxY)
          }
        })
      }
    }
    applyProgress(obj)
    progressTickCount = 0
    if (obj.playlistArtUpdate && obj.playlistArtUpdate.provider && obj.playlistArtUpdate.id && obj.playlistArtUpdate.artUrl) {
      updatePlaylistArt(String(obj.playlistArtUpdate.provider), String(obj.playlistArtUpdate.id), String(obj.playlistArtUpdate.artUrl))
    }

    if (Array.isArray(obj.availableProviders) && obj.availableProviders.length > 0) {
      availableProviders = obj.availableProviders
    }
    if (Array.isArray(obj.enabledSources)) {
      var list = obj.enabledSources.slice()
      if (list.indexOf("queue") === -1) list.unshift("queue")
      enabledSources = list
    }
    if (obj.spotifySignedIn !== undefined) {
      spotifySignedIn = !!obj.spotifySignedIn
    }
    if (obj.serviceStatus && typeof obj.serviceStatus === "object") {
      serviceStatus = obj.serviceStatus
    }
    if (Array.isArray(obj.installedBrowsers)) {
      installedBrowsers = obj.installedBrowsers
    }
    if (Array.isArray(obj.installedAgents)) {
      installedAgents = obj.installedAgents
      if (selectedAgentId === "" && installedAgents.length > 0 && installedAgents[0].id) {
        selectedAgentId = String(installedAgents[0].id)
      }
    }
    if (obj.agentPrompts && typeof obj.agentPrompts === "object") {
      agentPrompts = obj.agentPrompts
    }
    if (obj.cliampInstalled !== undefined) {
      cliampInstalled = !!obj.cliampInstalled
    }
    if (obj.cliampRunning !== undefined) {
      cliampRunning = !!obj.cliampRunning
    }
    if (obj.canWatchVideo !== undefined) {
      canWatchVideo = !!obj.canWatchVideo
    }
    if (obj.videoSource !== undefined) {
      videoSource = String(obj.videoSource || "")
    }
    if (obj.videoSourceIsVideo !== undefined) {
      videoSourceIsVideo = !!obj.videoSourceIsVideo
    }
    if (owner && typeof owner.syncVisualizerFromPopup === "function") {
      owner.syncVisualizerFromPopup(String(obj.visualizer || ""), obj.visualizers)
    }

    if (activeTab !== "queue" && enabledSources.indexOf(activeTab) === -1) {
      clearDrill()
      activeTab = "queue"
    }

    if (!tabPickedByUser && setupPanelMode === "" && activeTab === "queue" && queueItems.length === 0) {
      var picked = ""
      for (var i = 0; i < enabledSources.length; i++) {
        var cand = String(enabledSources[i] || "")
        if (cand !== "" && cand !== "queue" && (!isServiceConnectable(cand) || isServiceConnected(cand))) {
          picked = cand
          break
        }
      }
      if (picked === "") {
        for (var j = 0; j < enabledSources.length; j++) {
          if (enabledSources[j] !== "queue") {
            picked = String(enabledSources[j])
            break
          }
        }
      }
      if (picked !== "") selectTab(picked, false)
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
    clearSearch()
    errorText = ""
    loadNavSubTab(sub, false)
  }

  function clearSearch() {
    searchDebounceTimer.stop()
    searchQuery = ""
    searchProvider = ""
    searchResults = []
    searching = false
    podcastSearchFilter = "all"
    if (searchInput && searchInput.text !== "") searchInput.text = ""
  }

  function submitSearch(rawQuery) {
    searchDebounceTimer.stop()
    var q = String(rawQuery || "").trim()
    if (q === "") {
      clearSearch()
      return
    }
    if (!isSearchTab) return
    errorText = ""
    searchProvider = activeTab
    searchQuery = q
    searching = true
    runCtl("search", activeTab + "\n" + q, ["search", activeTab, q])
  }

  function playSearchTrack(provider, query, trackIndex) {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "play-single", ["play-search-track", provider, query, String(trackIndex)])
  }

  function enqueueSearchTrack(provider, query, trackIndex, title, playNext) {
    errorText = ""
    pendingToastTitle = String(title || "")
    var args = ["enqueue-search-track", provider, query, String(trackIndex)]
    if (playNext) args.push("--next")
    runCtl("action", playNext ? "enqueue-next" : "enqueue-track", args)
  }

  function isPodcastSaved(podcastId) {
    var pid = String(podcastId || "")
    if (!pid) return false
    var saved = playlistsByProvider["podcast"] || []
    for (var i = 0; i < saved.length; i++) {
      if (saved[i] && String(saved[i].id || "") === pid) return true
    }
    return false
  }

  function addSavedPodcast(query, trackIndex, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("playlists", "podcast-add", ["add-podcast", query, String(trackIndex)])
  }

  function removeSavedPodcast(podcastId, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("playlists", "podcast-remove", ["remove-podcast", podcastId])
  }

  function playSavedPodcast(podcastId) {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "play-single", ["play-saved-podcast", podcastId])
  }

  function enqueueSavedPodcast(podcastId, title, playNext) {
    errorText = ""
    pendingToastTitle = String(title || "")
    var args = ["enqueue-saved-podcast", podcastId]
    if (playNext) args.push("--next")
    runCtl("action", playNext ? "enqueue-next" : "enqueue-track", args)
  }

  function startCreatePlaylist() {
    if (!canCreatePlaylist) return
    if (inDrillDown) clearDrill()
    creatingPlaylist = true
    if (newPlaylistInput) {
      newPlaylistInput.text = ""
      Qt.callLater(function() { if (popup.open && popup.creatingPlaylist) newPlaylistInput.forceActiveFocus() })
    }
  }

  function cancelCreatePlaylist() {
    creatingPlaylist = false
    if (newPlaylistInput && newPlaylistInput.text !== "") newPlaylistInput.text = ""
  }

  function submitCreatePlaylist(rawName) {
    var pname = String(rawName || "").trim()
    if (pname === "" || !canCreatePlaylist) return
    errorText = ""
    pendingToastTitle = pname
    creatingPlaylist = false
    if (newPlaylistInput) newPlaylistInput.text = ""
    runCtl("playlists", "create:" + activeTab, ["create-playlist", activeTab, pname])
  }

  function updatePlaylistArt(prov, pid, artUrl) {
    var url = String(artUrl || "")
    if (!prov || !pid || url === "") return
    var m = ({})
    m[pid] = url
    updatePlaylistArtBatch(prov, m)
  }

  function updatePlaylistArtBatch(prov, artMap) {
    if (!prov || !artMap) return
    var list = playlistsByProvider[prov]
    if (!Array.isArray(list) || list.length === 0) return
    var changed = false
    var updated = list.slice()
    for (var i = 0; i < updated.length; i++) {
      var item = updated[i]
      if (!item || !item.id) continue
      var pid = String(item.id)
      var newUrl = artMap[pid] ? String(artMap[pid]) : ""
      if (newUrl !== "" && String(item.artUrl || "") !== newUrl) {
        updated[i] = Object.assign({}, item, { artUrl: newUrl })
        changed = true
      }
    }
    if (changed) {
      var nextMap = Object.assign({}, playlistsByProvider)
      nextMap[prov] = updated
      playlistsByProvider = nextMap
    }
  }

  property string artHydrateBuf: ""
  property string artHydrateProvider: ""
  property string pendingArtHydrateProvider: ""

  function startPlaylistArtHydrate(prov) {
    var p = String(prov || "")
    if (!p || p === "queue" || p === "podcast" || !popup.open) return
    if (artHydrateProc.running) {
      pendingArtHydrateProvider = p
      return
    }
    artHydrateBuf = ""
    artHydrateProvider = p
    artHydrateProc.command = ["python3", "-I", ctlScript, "hydrate-playlist-art", p, "12"]
    artHydrateProc.running = true
  }

  function deletePlaylist(provider, playlistId, name) {
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("playlists", "delete:" + provider, ["delete-playlist", provider, playlistId])
  }

  function hidePlaylist(provider, playlistId, name) {
    var prov = String(provider || activeTab)
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("playlists", "hidepl:" + prov, ["hide-playlist", prov, playlistId])
  }

  function unhidePlaylist(provider, playlistId, name) {
    var prov = String(provider || activeTab)
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("playlists", "unhidepl:" + prov, ["unhide-playlist", prov, playlistId])
  }

  function unhideAllPlaylists(provider) {
    var prov = String(provider || activeTab)
    errorText = ""
    showHiddenPlaylists = false
    runCtl("playlists", "unhideallpl:" + prov, ["unhide-all-playlists", prov])
  }

  function setPlaylistSortMode(provider, mode) {
    var prov = String(provider || activeTab)
    var m = String(mode || "default")
    errorText = ""
    pendingToastTitle = playlistSortLabel(m)
    runCtl("playlists", "sort:" + prov, ["set-playlist-sort", prov, m])
  }

  function resetPlaylistCustomOrder(provider) {
    var prov = String(provider || activeTab)
    errorText = ""
    runCtl("playlists", "sortreset:" + prov, ["reset-playlist-order", prov])
  }

  function reorderPlaylist(provider, fromIdx, toIdx) {
    var prov = String(provider || activeTab)
    var full = (playlistsByProvider[prov] || []).slice()
    var filteringHidden = (prov === activeTab && canHidePlaylists && !showHiddenPlaylists)
    var vis = []
    var hiddenTail = []
    if (filteringHidden) {
      for (var j = 0; j < full.length; j++) {
        if (full[j] && full[j].hidden) hiddenTail.push(full[j])
        else if (full[j]) vis.push(full[j])
      }
    } else {
      vis = full
    }
    if (fromIdx < 0 || fromIdx >= vis.length || toIdx < 0 || toIdx >= vis.length || fromIdx === toIdx) return
    var moved = vis.splice(fromIdx, 1)[0]
    vis.splice(toIdx, 0, moved)
    var merged = filteringHidden ? vis.concat(hiddenTail) : vis

    var nextMap = Object.assign({}, playlistsByProvider)
    nextMap[prov] = merged
    playlistsByProvider = nextMap

    var nextModes = Object.assign({}, playlistSortModeByProvider)
    nextModes[prov] = "custom"
    playlistSortModeByProvider = nextModes

    var nextHas = Object.assign({}, playlistHasCustomByProvider)
    nextHas[prov] = true
    playlistHasCustomByProvider = nextHas

    var ids = []
    for (var i = 0; i < merged.length; i++) {
      if (merged[i] && merged[i].id) ids.push(String(merged[i].id))
    }
    errorText = ""
    runCtl("playlists", "sortorder:" + prov, ["set-playlist-order", prov, JSON.stringify(ids)])
  }

  function addTrackToPlaylist(targetProvider, targetId, targetName, sourceKind, sourceProvider, sourceRef, trackIndex, trackTitle) {
    errorText = ""
    pendingToastTitle = String(trackTitle || "")
    pendingPlaylistName = String(targetName || "")
    runCtl("playlists", "addtrack:" + targetProvider, [
      "add-to-playlist", targetProvider, targetId, sourceKind, sourceProvider, sourceRef, String(trackIndex)
    ])
  }

  function removeTrackFromPlaylist(provider, playlistId, trackIndex, trackTitle) {
    errorText = ""
    pendingToastTitle = String(trackTitle || "")
    runCtl("playlist-remove-track", playlistId, ["remove-from-playlist", provider, playlistId, String(trackIndex)])
  }

  function hideTrackInPlaylist(provider, playlistId, trackKey, trackTitle) {
    errorText = ""
    pendingToastTitle = String(trackTitle || "")
    runCtl("playlist-hide-track", playlistId, ["hide-track", provider, playlistId, trackKey])
  }

  function unhideTrackInPlaylist(provider, playlistId, trackKey, trackTitle) {
    errorText = ""
    pendingToastTitle = String(trackTitle || "")
    runCtl("playlist-unhide-track", playlistId, ["unhide-track", provider, playlistId, trackKey])
  }

  function unhideAllInPlaylist(provider, playlistId) {
    errorText = ""
    showHiddenTracks = false
    runCtl("playlist-unhide-all", playlistId, ["unhide-all", provider, playlistId])
  }

  function hasExternalSource(prov) {
    var p = String(prov || "").toLowerCase()
    return p === "spotify" || p === "navidrome" || p === "ytmusic" || p === "yt" || p === "youtube"
  }

  function sourceDisplayName(hint) {
    var s = String(hint || "").toLowerCase()
    if (s === "spotify" || s.indexOf("spotify") === 0) return "Spotify"
    if (s === "navidrome") return "Navidrome"
    if (s === "ytmusic" || s === "yt music") return "YT Music"
    if (s === "youtube" || s === "yt" || s === "podcast" || s.indexOf("yt-") === 0 || s.indexOf("http") === 0) return "YouTube"
    return ""
  }

  function sourceIcon(hint) {
    var s = String(hint || "").toLowerCase()
    if (s === "spotify" || s.indexOf("spotify") === 0) return "\u{F04C7}"
    if (s === "ytmusic" || s === "yt music" || s === "youtube" || s === "yt" || s.indexOf("yt-") === 0) return "\u{F05C3}"
    if (s === "navidrome") return "\u{F05EE}"
    if (s === "rss") return "\u{F046B}"
    if (s === "podcast") return "\u{F036C}"
    if (s === "local") return "\u{F1359}"
    if (s === "cliamp") return "\u{F043B}"
    if (s === "radio") return "\u{F0439}"
    if (s === "queue") return "\u{F0411}"
    return ""
  }

  function sourceBrandColor(hint) {
    var s = String(hint || "").toLowerCase()
    if (s === "spotify" || s.indexOf("spotify") === 0) return "#1DB954"
    if (s === "ytmusic" || s === "yt music" || s === "youtube" || s === "yt" || s.indexOf("yt-") === 0) return "#FF3B30"
    if (s === "navidrome") return "#38BDF8"
    if (s === "rss") return "#F59E0B"
    if (s === "podcast") return "#C084FC"
    if (s === "cliamp") return "#2DD4BF"
    if (s === "radio") return "#FB7185"
    return ""
  }

  function sourceOpenIcon(hint, isVideo) {
    var name = sourceDisplayName(hint)
    var ic = sourceIcon(name !== "" ? name : hint)
    if (ic !== "") return ic
    return isVideo ? "\u{F0567}" : "\u{F03CC}"
  }

  function sourceOpenIconColor(hint) {
    var name = sourceDisplayName(hint)
    return sourceBrandColor(name !== "" ? name : hint)
  }

  function sourceOpenLabel(hint, isVideo) {
    var name = sourceDisplayName(hint)
    if (isVideo) {
      return name !== "" ? popup.tr("menu.watchOn", "Watch on %1").arg(name) : popup.tr("menu.watchVideo", "Watch video")
    }
    return name !== "" ? popup.tr("menu.listenOn", "Listen on %1").arg(name) : popup.tr("menu.openSource", "Open source")
  }

  function openVideoCurrent() {
    errorText = ""
    pendingToastTitle = popup.shownTitle
    runCtl("action", "open-video", ["open-video", "current"])
  }

  function openSourceQueue(idx, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "open-video", ["open-video", "queue", String(idx)])
  }

  function openVideoPlaylist(provider, playlistId, trackIndex, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "open-video", ["open-video", "playlist", provider, playlistId, String(trackIndex)])
  }

  function openVideoAlbum(provider, albumId, trackIndex, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "open-video", ["open-video", "album", provider, albumId, String(trackIndex)])
  }

  function openVideoSearch(provider, query, trackIndex, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "open-video", ["open-video", "search", provider, query, String(trackIndex)])
  }

  function openVideoSaved(podcastId, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "open-video", ["open-video", "saved", podcastId])
  }

  function openSourceCollection(provider, rowKind, itemId, name) {
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("action", "open-video", ["open-video", "collection", provider, rowKind, itemId])
  }

  function selectTab(tab, userInitiated) {
    closeContextMenu()
    if (typeof listContainer !== "undefined" && listContainer) listContainer.endDrag(false)
    if (userInitiated) tabPickedByUser = true
    activeTab = tab
    setupPanelMode = ""
    showHiddenPlaylists = false
    clearDrill()
    clearSearch()
    cancelCreatePlaylist()
    errorText = ""
    if (tab === "queue") {
      if (queueItems.length === 0) runCtl("snapshot", "snap", ["snapshot"])
    } else if (isServiceConnectable(tab) && !isServiceConnected(tab)) {
      if (tab === "navidrome") {
        var navSt = (serviceStatus && serviceStatus.navidrome) ? serviceStatus.navidrome : ({})
        if (navUrlInput && navUrlInput.text === "" && navSt.url) navUrlInput.text = String(navSt.url)
        if (navUserInput && navUserInput.text === "" && navSt.user) navUserInput.text = String(navSt.user)
      }
      return
    } else if (tab === "navidrome") {
      loadNavSubTab(navSubTab, false)
    } else {
      if (!playlistsByProvider[tab]) {
        runCtl("playlists", tab, ["playlists", tab])
      }
    }
    if (popup.open && typeof card !== "undefined" && card) card.forceActiveFocus()
  }

  function openPlaylistTracks(provider, pid, pname, isWritable, canDelete) {
    clearDrill()
    drillMode = "playlist"
    drillProvider = provider
    drillId = pid
    drillName = pname
    drillWritable = !!isWritable
    drillCanDelete = !!canDelete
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

  function playPlaylistTrack(provider, pid, trackIndex) {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "play-single", ["play-playlist-track", provider, pid, String(trackIndex)])
  }

  function playAlbumTrack(provider, albumId, trackIndex) {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "play-single", ["play-album-track", provider, albumId, String(trackIndex)])
  }

  function playQueueIndex(idx) {
    errorText = ""
    runCtl("action", "play-queue", ["play-queue", String(idx)])
  }

  function playNextQueueIndex(idx, title) {
    errorText = ""
    pendingToastTitle = String(title || "")
    runCtl("action", "play-next-queue", ["play-next-queue", String(idx)])
  }

  function removeQueueIndex(idx, title) {
    errorText = ""
    tabPickedByUser = true
    pendingToastTitle = String(title || "")
    runCtl("action", "remove-queue", ["remove-queue", String(idx)])
  }

  function clearQueue() {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "clear-queue", ["clear-queue"])
  }

  function enqueuePlaylistTrack(provider, pid, trackIndex, title, playNext) {
    errorText = ""
    pendingToastTitle = String(title || "")
    var args = ["enqueue-playlist-track", provider, pid, String(trackIndex)]
    if (playNext) args.push("--next")
    runCtl("action", playNext ? "enqueue-next" : "enqueue-track", args)
  }

  function enqueueAlbumTrack(provider, albumId, trackIndex, title, playNext) {
    errorText = ""
    pendingToastTitle = String(title || "")
    var args = ["enqueue-album-track", provider, albumId, String(trackIndex)]
    if (playNext) args.push("--next")
    runCtl("action", playNext ? "enqueue-next" : "enqueue-track", args)
  }

  function enqueuePlaylist(provider, pid, name) {
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("action", "enqueue-collection", ["enqueue-playlist", provider, pid])
  }

  function enqueueAlbum(provider, albumId, name) {
    errorText = ""
    pendingToastTitle = String(name || "")
    runCtl("action", "enqueue-collection", ["enqueue-album", provider, albumId])
  }

  function addSource(providerId, label) {
    errorText = ""
    tabPickedByUser = true
    pendingToastTitle = String(label || providerId)
    runCtl("action", "add-source", ["add-source", providerId])
  }

  function removeSource(providerId, label) {
    errorText = ""
    tabPickedByUser = true
    pendingToastTitle = String(label || providerId)
    runCtl("action", "remove-source", ["remove-source", providerId])
  }

  function resetSources() {
    errorText = ""
    tabPickedByUser = true
    runCtl("action", "reset-sources", ["reset-sources"])
  }

  function reorderSources(fromIdx, toIdx) {
    var cur = (enabledSources || []).slice()
    if (cur.indexOf("queue") === -1) cur.unshift("queue")
    if (fromIdx < 0 || fromIdx >= cur.length || toIdx < 0 || toIdx >= cur.length || fromIdx === toIdx) return
    var moved = cur.splice(fromIdx, 1)[0]
    cur.splice(toIdx, 0, moved)
    enabledSources = cur
    tabPickedByUser = true
    errorText = ""
    runCtl("action", "set-sources", ["set-sources"].concat(cur))
  }

  function refreshCurrent() {
    errorText = ""
    manualRefreshPending = true
    if (activeTab === "queue") {
      runCtl("snapshot", "snap", ["snapshot"])
    } else if (drillMode === "playlist") {
      runCtl("tracks", drillId, ["tracks", drillProvider, drillId])
    } else if (drillMode === "artist") {
      runCtl("artist-albums", drillId, ["artist-albums", drillProvider, drillId])
    } else if (drillMode === "album") {
      runCtl("album-tracks", drillId, ["album-tracks", drillProvider, drillId])
    } else if (searchActive) {
      submitSearch(searchQuery)
    } else if (activeTab === "navidrome") {
      loadNavSubTab(navSubTab, true)
    } else {
      runCtl("playlists", activeTab, ["playlists", activeTab, "--refresh"])
    }
  }

  onOpenChanged: {
    if (!open) {
      closeContextMenu()
      hideTip(null)
      seekingDrag = false
      recordingHotkey = false
      setupPanelMode = ""
      connectingService = false
      if (typeof listContainer !== "undefined" && listContainer) listContainer.endDrag(false)
      searchDebounceTimer.stop()
      cancelCreatePlaylist()
    }
    if (open) {
      tabPickedByUser = false
      progressTickCount = 0
      errorText = ""
      runCtl("snapshot", "snap", ["snapshot"])
      Qt.callLater(popup.requestPopupVisPaint)
    }
  }

  // Dynamic popup scaling based on desktop logical resolution, display DPR, and optional user preset
  readonly property real screenDpr: {
    var d = Number(popup.devicePixelRatio) || 0
    if (d <= 0 && popup.anchorWindow) d = Number(popup.anchorWindow.devicePixelRatio) || 1.0
    return Math.max(1.0, d || 1.0)
  }
  readonly property real popupScaleFactor: {
    var preset = String(popup.popupScale || "auto").toLowerCase()
    if (preset === "compact") return 0.85
    if (preset === "normal") return 1.0
    if (preset === "large") return 1.18
    var w = popup.screenW > 0 ? popup.screenW : 1920
    var h = popup.screenH > 0 ? popup.screenH : 1080
    var resRatio = Math.min(w / 1920.0, h / 1080.0)
    var curve = resRatio < 1.0
      ? (0.80 + (resRatio - 0.65) * 0.57)
      : (1.0 + (resRatio - 1.0) * 0.42)
    var dprAdj = popup.screenDpr >= 1.75 ? 0.94 : (popup.screenDpr >= 1.35 ? 0.97 : 1.0)
    return Math.max(0.78, Math.min(1.26, curve * dprAdj))
  }
  function sc(px) {
    return Math.max(1, Math.round(Commons.Style.space(px) * popup.popupScaleFactor))
  }
  readonly property bool compactPopup: String(popup.popupScale || "auto").toLowerCase() === "compact" || popup.popupScaleFactor <= 0.87

  // Sizing: wide pill-capsule panel adapting smoothly to screen resolution, scaling preset, and list length
  readonly property int maxPopupHeight: {
    var availH = popup.availableCardHeight > 0 ? popup.availableCardHeight : popup.sc(720)
    var frac = (popup.screenH > 0 && popup.screenH <= 820) ? 0.82 : 0.74
    var desiredCap = Math.min(availH - Commons.Style.space(8), Math.round(availH * frac))
    var scaledCeiling = popup.sc(((showNavSubTabs || showPodcastFilter || showCreateBar) && showSearchBar ? 580 : 554) + (showProgressBar ? 22 : 0))
    return Math.max(popup.sc(240), Math.min(desiredCap, scaledCeiling))
  }
  readonly property int targetWidth: {
    var desiredW = Math.max(Commons.Style.space(376), Math.min(Commons.Style.space(720), popup.sc(536)))
    var capW = popup.availableCardWidth > 0 ? Math.floor(popup.availableCardWidth * 0.92) : 0
    return popup.fittedContentWidth(desiredW, capW)
  }
  readonly property int headerHeight: {
    var npH = popup.isTuiTheme
      ? (Commons.Style.space(26) + popup.sc(showProgressBar ? 128 : 114) + Commons.Style.space(18))
      : popup.sc(showProgressBar ? 116 : 94)
    var h = npH + popup.sc(34) + popup.sc(10)
    if (inDrillDown) h += Commons.Style.space(34) + popup.sc(10)
    if (showNavSubTabs) h += Commons.Style.space(30) + popup.sc(10)
    if (showSearchBar) h += Commons.Style.space(32) + popup.sc(10)
    if (showCreateBar) h += Commons.Style.space(30) + popup.sc(10)
    if (showPodcastFilter) h += Commons.Style.space(26) + popup.sc(10)
    return h
  }
  readonly property int maxListBudget: Math.max(popup.sc(110), popup.maxPopupHeight - popup.headerHeight - popup.sc(28))
  readonly property int listDesiredHeight: {
    var rawH = 0
    if (showingSetupCard) {
      rawH = (activeSetupService === "agent" || activeSetupService === "settings" || activeSetupService === "shortcuts") ? popup.sc(344) : popup.sc(292)
    } else {
      var n = currentListModel ? currentListModel.length : 0
      if (n === 0) {
        rawH = (loadingList || loadingSnap || searching) ? popup.sc(240) : popup.sc(76)
      } else {
        var rowH = popup.isTuiTheme ? Commons.Style.space(30) : Commons.Style.space(50)
        rawH = Math.min(popup.sc(340), n * rowH + Commons.Style.space(4))
      }
    }
    return Math.min(popup.maxListBudget, rawH)
  }
  readonly property int targetHeight: popup.cappedContentHeight(
    Math.min(popup.maxPopupHeight, popup.headerHeight + popup.listDesiredHeight + popup.sc(28))
  )

  padding: 0
  contentWidth: targetWidth
  contentHeight: targetHeight
  focusTarget: showingSetupCard
    ? (activeSetupService === "navidrome" ? navUrlInput : card)
    : (showCreateBar ? newPlaylistInput : card)
  borderSpec: Commons.Border.flat(
    popup.tCustom
      ? popup.tBorder
      : ((popup.isPlaying || popup.showPopupVisualizer)
          ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, popup.showPopupVisualizer ? 0.52 : 0.42)
          : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)),
    popup.tBorderWidth
  )

  // Inner card surface + timers/process + keyboard escape handler
  Item {
    id: card
    anchors.fill: parent
    focus: true

    Rectangle {
      visible: popup.tCustom
      anchors.fill: parent
      radius: popup.tRadius
      color: popup.tBg
    }

    // Live desktop-themed visualizer backdrop inside the popup (works with Default and TUI)
    Item {
      id: popupVisBackdrop
      visible: popup.showPopupVisualizer
      anchors.fill: parent
      clip: true

      Canvas {
        id: popupVisCanvas
        anchors.fill: parent
        opacity: popup.isTuiTheme ? 0.32 : 0.38
        antialiasing: true

        Connections {
          target: Commons.Color
          function onAccentChanged() { popup.requestPopupVisPaint() }
        }

        onWidthChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()
        onHeightChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()

        onPaint: {
          if (!popup.showPopupVisualizer || width <= 0 || height <= 0) return
          Visualizers.paint(
            popup.effectiveVisPreset,
            getContext("2d"),
            width,
            height,
            34,
            22,
            popup.visBars,
            popup.visEnergy,
            popup.visFrame,
            popup.tText,
            popup.tAccent,
            popup.popupVisState
          )
        }
      }

      // Soft vertical readability scrim preserving the active background
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0.0; color: Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.12) }
          GradientStop { position: 0.45; color: Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.34) }
          GradientStop { position: 1.0; color: Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.52) }
        }
      }
    }

    Timer {
      id: tipDelayTimer
      interval: 320
      repeat: false
      onTriggered: {
        if (popup.tipTarget && popup.tipText !== "" && !popup.contextMenuOpen && !tabStrip.dragActive && !listContainer.dragActive) {
          popup.tipVisible = true
        }
      }
    }

    Timer {
      id: searchDebounceTimer
      interval: 450
      repeat: false
      onTriggered: {
        if (popup.showSearchBar) {
          var q = String(searchInput.text || "").trim()
          if (q.length >= 2) popup.submitSearch(q)
        }
      }
    }

    Timer {
      id: toastTimer
      interval: 1800
      repeat: false
      onTriggered: popup.toastText = ""
    }

    Timer {
      id: progressTickTimer
      interval: 1000
      repeat: true
      running: popup.open && popup.isPlaying && !popup.seekingDrag
      onTriggered: {
        if (popup.trackDuration > 0) {
          popup.trackPosition = Math.min(popup.trackDuration, popup.trackPosition + 1)
        }
        popup.progressTickCount += 1
        var syncEvery = (popup.trackDuration <= 0 || !popup.trackSeekable) ? 2 : 5
        if (popup.progressTickCount >= syncEvery || (popup.trackDuration > 0 && popup.trackPosition >= popup.trackDuration)) {
          popup.progressTickCount = 0
          if (!ctlProc.running) popup.runCtl("progress", "prog", ["progress"])
        }
      }
    }

    // Background playlist artwork hydrator (never blocks user interactions or spins refresh)
    Process {
      id: artHydrateProc
      running: false
      stdout: SplitParser {
        splitMarker: "\n"
        onRead: function(line) { popup.artHydrateBuf += line }
      }
      onExited: {
        var raw = popup.artHydrateBuf.trim()
        var prov = popup.artHydrateProvider
        popup.artHydrateBuf = ""
        popup.artHydrateProvider = ""
        var keepGoing = false
        if (raw !== "") {
          try {
            var obj = JSON.parse(raw)
            if (obj && obj.ok && obj.artMap) {
              popup.updatePlaylistArtBatch(prov, obj.artMap)
              if (Number(obj.remaining || 0) > 0 && popup.open && popup.activeTab === prov) {
                keepGoing = true
              }
            }
          } catch (e) {}
        }
        if (popup.pendingArtHydrateProvider !== "") {
          var nextP = popup.pendingArtHydrateProvider
          popup.pendingArtHydrateProvider = ""
          if (popup.open) popup.startPlaylistArtHydrate(nextP)
        } else if (keepGoing) {
          popup.startPlaylistArtHydrate(prov)
        }
      }
    }

    Timer {
      id: artFetchDebounce
      interval: 40
      repeat: false
      onTriggered: popup.flushArtFetchQueue()
    }

    Process {
      id: artFetchProc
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
        onRead: function(line) { popup.artFetchStdoutBuf += line }
      }
      onExited: {
        payload = ""
        stdinEnabled = false
        var raw = popup.artFetchStdoutBuf.trim()
        popup.artFetchStdoutBuf = ""
        if (raw !== "") {
          try {
            var obj = JSON.parse(raw)
            if (obj && obj.ok && obj.art && typeof obj.art === "object") {
              var merged = Object.assign({}, popup.resolvedArtMap)
              var keys = Object.keys(obj.art)
              for (var i = 0; i < keys.length; i++) {
                merged[keys[i]] = String(obj.art[keys[i]] || "")
              }
              popup.resolvedArtMap = merged
            }
          } catch (e) {}
        }
        if (popup.visible && popup.artPendingList.length > 0) {
          artFetchDebounce.restart()
        }
      }
    }

    Process {
      id: ctlProc
      property string stdinPayload: ""
      property bool sendStdin: false
      running: false
      onStarted: {
        if (sendStdin) {
          write(stdinPayload)
          stdinPayload = ""
          sendStdin = false
          stdinEnabled = false
        }
      }
      stdout: SplitParser {
        splitMarker: "\n"
        onRead: function(line) { popup.stdoutBuf += line }
      }
      onExited: {
        stdinPayload = ""
        sendStdin = false
        stdinEnabled = false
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
              popup.manualRefreshPending = false
              popup.connectingService = false
              if (kind === "search") popup.searching = false
              popup.errorText = String(obj.error || "Cliamp unavailable")
            } else {
              popup.errorText = ""
              if (kind === "clear-cache") {
                popup.playlistsByProvider = ({})
                popup.navArtists = null
                popup.navAlbums = null
                popup.resolvedArtMap = ({})
                popup.artRequestedMap = ({})
                popup.artPendingList = []
                if (popup.owner && typeof popup.owner.clearBarArtCache === "function") {
                  popup.owner.clearBarArtCache()
                }
                popup.showToast(popup.tr("toast.cacheCleared", "Playlist & artwork cache cleared"))
              } else if (kind === "ui-pref") {
                // Saved via owner or fallback
              } else if (kind === "setup-launch") {
                popup.connectingService = false
                if (tag.indexOf("login:") === 0) {
                  popup.showToast(popup.tr("toast.loginOpened", "Opened sign-in page in browser"))
                } else if (tag.indexOf("copy-prompt:") === 0) {
                  popup.showToast(popup.tr("toast.promptCopied", "Setup prompt copied to clipboard"))
                } else if (tag.indexOf("agent:") === 0) {
                  if (obj.copiedOnly) {
                    popup.showToast(popup.tr("toast.agentPromptCopiedOnly", "Prompt copied — paste into any AI agent"))
                  } else {
                    var agLabel = String(obj.agentLabel || "AI agent")
                    popup.showToast(popup.tr("toast.agentLaunched", "Launched %1 (prompt also copied)").arg(agLabel))
                  }
                } else {
                  var wizName = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    wizName !== ""
                      ? popup.tr("toast.setupLaunchedNamed", "Opened %1 setup…").arg(wizName)
                      : popup.tr("toast.setupLaunched", "Opened setup wizard…")
                  )
                }
              } else if (kind === "progress" || kind === "seek") {
                popup.applyProgress(obj)
                if (kind === "progress" && obj.title && String(obj.title) !== "" && String(obj.title) !== popup.snapTitle) {
                  popup.runCtl("snapshot", "snap", ["snapshot"])
                }
              } else if (kind === "snapshot" || kind === "action") {
                popup.connectingService = false
                popup.applySnapshot(obj)
                if (tag === "connect-ytmusic" || tag === "connect-navidrome") {
                  popup.setupPanelMode = ""
                  if (navPassInput) navPassInput.text = ""
                  var connSvc = String(obj.connectedService || (tag === "connect-ytmusic" ? "ytmusic" : "navidrome"))
                  popup.showToast(
                    popup.tr("toast.serviceConnected", "Connected %1!").arg(popup.providerLabel(connSvc, connSvc))
                  )
                  popup.selectTab(connSvc, true)
                } else if (tag === "refresh-services") {
                  popup.showToast(popup.tr("toast.servicesRefreshed", "Account status refreshed"))
                  if (popup.activeTab !== "queue" && (!popup.isServiceConnectable(popup.activeTab) || popup.isServiceConnected(popup.activeTab))) {
                    popup.setupPanelMode = ""
                    if (popup.activeTab === "navidrome") popup.loadNavSubTab(popup.navSubTab, true)
                    else popup.runCtl("playlists", popup.activeTab, ["playlists", popup.activeTab, "--refresh"])
                  }
                } else if (tag === "remove-queue") {
                  var removedTitle = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    removedTitle !== ""
                      ? popup.tr("toast.removedNamed", "Removed \"%1\" from queue").arg(removedTitle)
                      : popup.tr("toast.removedFromQueue", "Removed from queue")
                  )
                } else if (tag === "clear-queue") {
                  popup.showToast(popup.tr("toast.queueCleared", "Queue cleared"))
                } else if (tag === "play-next-queue" || tag === "enqueue-next") {
                  var nextTitle = String(obj.addedTitle || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    nextTitle !== ""
                      ? popup.tr("toast.playNextNamed", "Playing \"%1\" next").arg(nextTitle)
                      : popup.tr("toast.playNext", "Added to play next")
                  )
                } else if (tag === "enqueue-track") {
                  var addedTitle = String(obj.addedTitle || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    addedTitle !== ""
                      ? popup.tr("toast.addedNamed", "Added \"%1\" to queue").arg(addedTitle)
                      : popup.tr("toast.addedToQueue", "Added to queue")
                  )
                } else if (tag === "enqueue-collection") {
                  var cnt = Number(obj.addedCount || 0)
                  popup.pendingToastTitle = ""
                  if (cnt > 0) {
                    popup.showToast(
                      popup.trn("toast.addedCount", cnt, "Added %1 tracks to queue").arg(Commons.I18n.formatNumber(cnt))
                    )
                  } else {
                    popup.showToast(popup.tr("toast.addedToQueue", "Added to queue"))
                  }
                } else if (tag === "add-source") {
                  var addedSrcName = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  if (obj.sourceId) popup.selectTab(String(obj.sourceId), true)
                  popup.showToast(
                    addedSrcName !== ""
                      ? popup.tr("toast.sourceAdded", "Added %1").arg(addedSrcName)
                      : popup.tr("toast.sourceUpdated", "Sources updated")
                  )
                } else if (tag === "remove-source") {
                  var removedSrcName = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    removedSrcName !== ""
                      ? popup.tr("toast.sourceRemoved", "Removed %1").arg(removedSrcName)
                      : popup.tr("toast.sourceUpdated", "Sources updated")
                  )
                } else if (tag === "reset-sources") {
                  popup.showToast(popup.tr("toast.sourcesReset", "Sources reset to defaults"))
                } else if (tag === "set-sources") {
                  popup.showToast(popup.tr("toast.sourcesReordered", "Source order saved"))
                } else if (tag === "open-video") {
                  popup.pendingToastTitle = ""
                  popup.showToast(popup.tr("toast.openingSource", "Opening source…"))
                }
              } else if (kind === "playlists") {
                var nextMap = Object.assign({}, popup.playlistsByProvider)
                var provKey = tag
                if (tag === "podcast-add" || tag === "podcast-remove") provKey = "podcast"
                else if (tag.indexOf("create:") === 0) provKey = tag.slice(7)
                else if (tag.indexOf("delete:") === 0) provKey = tag.slice(7)
                else if (tag.indexOf("addtrack:") === 0) provKey = tag.slice(9)
                else if (tag.indexOf("sort:") === 0) provKey = tag.slice(5)
                else if (tag.indexOf("sortorder:") === 0) provKey = tag.slice(10)
                else if (tag.indexOf("sortreset:") === 0) provKey = tag.slice(10)
                else if (tag.indexOf("hidepl:") === 0) provKey = tag.slice(7)
                else if (tag.indexOf("unhidepl:") === 0) provKey = tag.slice(9)
                else if (tag.indexOf("unhideallpl:") === 0) provKey = tag.slice(12)
                nextMap[provKey] = Array.isArray(obj.playlists) ? obj.playlists : []
                popup.playlistsByProvider = nextMap
                if (obj.sortMode !== undefined) {
                  var nextModes = Object.assign({}, popup.playlistSortModeByProvider)
                  nextModes[provKey] = String(obj.sortMode || "default")
                  popup.playlistSortModeByProvider = nextModes
                }
                if (obj.hasCustomOrder !== undefined) {
                  var nextHas = Object.assign({}, popup.playlistHasCustomByProvider)
                  nextHas[provKey] = !!obj.hasCustomOrder
                  popup.playlistHasCustomByProvider = nextHas
                }
                if (obj.hiddenCount !== undefined) {
                  var nextHiddenCnt = Object.assign({}, popup.hiddenPlaylistsCountByProvider)
                  nextHiddenCnt[provKey] = Number(obj.hiddenCount || 0)
                  popup.hiddenPlaylistsCountByProvider = nextHiddenCnt
                  if (provKey === popup.activeTab && Number(obj.hiddenCount || 0) === 0) {
                    popup.showHiddenPlaylists = false
                  }
                }
                if (obj.needsArtHydrate && popup.open) {
                  popup.startPlaylistArtHydrate(provKey)
                }
                if (tag === "podcast-add") {
                  var addedPod = String(obj.addedTitle || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    addedPod !== ""
                      ? popup.tr("toast.podcastAddedNamed", "Saved \"%1\"").arg(addedPod)
                      : popup.tr("toast.podcastAdded", "Saved to Podcasts")
                  )
                } else if (tag === "podcast-remove") {
                  var removedPod = String(obj.removedTitle || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    removedPod !== ""
                      ? popup.tr("toast.podcastRemovedNamed", "Removed \"%1\"").arg(removedPod)
                      : popup.tr("toast.podcastRemoved", "Removed from Podcasts")
                  )
                } else if (tag.indexOf("create:") === 0) {
                  var createdName = String(obj.createdName || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    createdName !== ""
                      ? popup.tr("toast.playlistCreatedNamed", "Created \"%1\"").arg(createdName)
                      : popup.tr("toast.playlistCreated", "Playlist created")
                  )
                } else if (tag.indexOf("delete:") === 0) {
                  var delName = String(obj.deletedName || popup.pendingToastTitle || "")
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    delName !== ""
                      ? popup.tr("toast.playlistDeletedNamed", "Deleted \"%1\"").arg(delName)
                      : popup.tr("toast.playlistDeleted", "Playlist deleted")
                  )
                } else if (tag.indexOf("addtrack:") === 0) {
                  var trName = String(obj.addedTitle || popup.pendingToastTitle || "")
                  var plName = String(obj.playlistName || popup.pendingPlaylistName || "")
                  popup.pendingToastTitle = ""
                  popup.pendingPlaylistName = ""
                  popup.showToast(
                    (trName !== "" && plName !== "")
                      ? popup.tr("toast.addedToPlaylistNamed", "Added \"%1\" to \"%2\"").arg(trName).arg(plName)
                      : popup.tr("toast.addedToPlaylist", "Added to playlist")
                  )
                } else if (tag.indexOf("sort:") === 0) {
                  var sortLabel = popup.pendingToastTitle || popup.playlistSortLabel(obj.sortMode)
                  popup.pendingToastTitle = ""
                  popup.showToast(popup.tr("toast.playlistsSorted", "Sorted: %1").arg(sortLabel))
                } else if (tag.indexOf("sortorder:") === 0) {
                  popup.showToast(provKey === "podcast" ? popup.tr("toast.podcastOrderSaved", "Podcast order saved") : popup.tr("toast.playlistOrderSaved", "Playlist order saved"))
                } else if (tag.indexOf("sortreset:") === 0) {
                  popup.showToast(provKey === "podcast" ? popup.tr("toast.podcastOrderReset", "Podcast order reset") : popup.tr("toast.playlistOrderReset", "Playlist order reset"))
                } else if (tag.indexOf("hidepl:") === 0) {
                  var hPlName = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    hPlName !== ""
                      ? popup.tr("toast.playlistHiddenNamed", "Hidden \"%1\"").arg(hPlName)
                      : popup.tr("toast.playlistHidden", "Playlist hidden")
                  )
                } else if (tag.indexOf("unhidepl:") === 0) {
                  var uPlName = popup.pendingToastTitle
                  popup.pendingToastTitle = ""
                  popup.showToast(
                    uPlName !== ""
                      ? popup.tr("toast.playlistUnhiddenNamed", "Restored \"%1\"").arg(uPlName)
                      : popup.tr("toast.playlistUnhidden", "Playlist restored")
                  )
                } else if (tag.indexOf("unhideallpl:") === 0) {
                  popup.showToast(popup.tr("toast.allPlaylistsUnhidden", "Restored all hidden playlists"))
                }
              } else if (kind === "playlist-remove-track") {
                if (tag === popup.drillId) {
                  popup.drillTracks = Array.isArray(obj.tracks) ? obj.tracks : []
                }
                if (Array.isArray(obj.playlists) && obj.provider) {
                  var updMap = Object.assign({}, popup.playlistsByProvider)
                  updMap[String(obj.provider)] = obj.playlists
                  popup.playlistsByProvider = updMap
                }
                var rmTrack = popup.pendingToastTitle
                popup.pendingToastTitle = ""
                popup.showToast(
                  rmTrack !== ""
                    ? popup.tr("toast.removedFromPlaylistNamed", "Removed \"%1\"").arg(rmTrack)
                    : popup.tr("toast.removedFromPlaylist", "Removed from playlist")
                )
              } else if (kind === "artists") {
                popup.navArtists = Array.isArray(obj.artists) ? obj.artists : []
              } else if (kind === "albums") {
                popup.navAlbums = Array.isArray(obj.albums) ? obj.albums : []
              } else if (kind === "artist-albums") {
                if (tag === popup.drillId && popup.drillMode === "artist") {
                  popup.drillArtistAlbums = Array.isArray(obj.albums) ? obj.albums : []
                }
              } else if (kind === "playlist-hide-track" || kind === "playlist-unhide-track" || kind === "playlist-unhide-all") {
                if (tag === popup.drillId) {
                  popup.drillTracks = Array.isArray(obj.tracks) ? obj.tracks : []
                  popup.drillHiddenCount = Number(obj.hiddenCount || 0)
                  if (popup.drillHiddenCount === 0) popup.showHiddenTracks = false
                }
                var hTitle = popup.pendingToastTitle
                popup.pendingToastTitle = ""
                if (kind === "playlist-hide-track") {
                  popup.showToast(
                    hTitle !== ""
                      ? popup.tr("toast.trackHiddenNamed", "Hidden \"%1\"").arg(hTitle)
                      : popup.tr("toast.trackHidden", "Track hidden")
                  )
                } else if (kind === "playlist-unhide-track") {
                  popup.showToast(
                    hTitle !== ""
                      ? popup.tr("toast.trackUnhiddenNamed", "Restored \"%1\"").arg(hTitle)
                      : popup.tr("toast.trackUnhidden", "Track restored")
                  )
                } else {
                  popup.showToast(popup.tr("toast.allUnhidden", "Restored all hidden tracks"))
                }
              } else if (kind === "tracks" || kind === "album-tracks") {
                if (tag === popup.drillId) {
                  popup.drillTracks = Array.isArray(obj.tracks) ? obj.tracks : []
                  popup.drillHiddenCount = Number(obj.hiddenCount || 0)
                  if (popup.drillHiddenCount === 0) popup.showHiddenTracks = false
                }
                if (kind === "tracks" && obj.topArtUrl && obj.provider && obj.playlist) {
                  popup.updatePlaylistArt(String(obj.provider), String(obj.playlist), String(obj.topArtUrl))
                }
              } else if (kind === "search") {
                popup.searching = false
                if (tag === popup.searchProvider + "\n" + popup.searchQuery) {
                  popup.searchResults = Array.isArray(obj.items) ? obj.items : []
                }
              }
              if (popup.manualRefreshPending) {
                popup.manualRefreshPending = false
                popup.showToast(popup.tr("toast.refreshed", "Refreshed"))
              }
            }
          } catch (e) {
            if (kind === "search") popup.searching = false
            popup.errorText = "Couldn't read Cliamp response"
          }
        } else if (kind === "search") {
          popup.searching = false
        }

        if (popup.pendingOp) {
          var next = popup.pendingOp
          popup.pendingOp = null
          popup.runCtl(next.kind, next.tag, next.args, next.stdinPayload || "")
        }
      }
    }

    Keys.onEscapePressed: function(event) {
      event.accepted = true
      if (popup.recordingHotkey) popup.recordingHotkey = false
      else if (popup.contextMenuOpen) popup.closeContextMenu()
      else if (popup.setupPanelMode !== "") popup.closeServiceSetup()
      else if (popup.creatingPlaylist) popup.cancelCreatePlaylist()
      else if (popup.inDrillDown) popup.stepBack()
      else if (popup.searchActive || searchInput.text !== "") popup.clearSearch()
      else popup.close()
    }

    Keys.onPressed: function(event) {
      if (event.accepted) return
      if (popup.recordingHotkey) {
        popup.captureHotkeyEvent(event)
        return
      }
      if (popup.contextMenuOpen) return
      if (searchInput.activeFocus || newPlaylistInput.activeFocus || navUrlInput.activeFocus || navUserInput.activeFocus || navPassInput.activeFocus) return

      var k = event.key
      if (k === Qt.Key_Down || k === Qt.Key_J) {
        if (!popup.showingSetupCard) {
          popup.moveKbCursor(1)
          event.accepted = true
        }
      } else if (k === Qt.Key_Up || k === Qt.Key_K) {
        if (!popup.showingSetupCard) {
          popup.moveKbCursor(-1)
          event.accepted = true
        }
      } else if (k === Qt.Key_Home || (k === Qt.Key_G && !(event.modifiers & Qt.ShiftModifier))) {
        if (!popup.showingSetupCard && popup.currentListModel && popup.currentListModel.length > 0) {
          popup.kbPlayAllFocused = false
          popup.kbIndex = 0
          listView.positionViewAtIndex(0, ListView.Beginning)
          event.accepted = true
        }
      } else if (k === Qt.Key_End || (k === Qt.Key_G && (event.modifiers & Qt.ShiftModifier))) {
        if (!popup.showingSetupCard && popup.currentListModel && popup.currentListModel.length > 0) {
          popup.kbPlayAllFocused = false
          popup.kbIndex = popup.currentListModel.length - 1
          listView.positionViewAtIndex(popup.kbIndex, ListView.End)
          event.accepted = true
        }
      } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
        if (event.isAutoRepeat) { event.accepted = true; return }
        if (!popup.showingSetupCard) {
          if (event.modifiers & Qt.ShiftModifier) {
            if (popup.playAllActive()) event.accepted = true
          } else {
            popup.activateKbRow()
            event.accepted = true
          }
        }
      } else if (k === Qt.Key_Space) {
        if (event.isAutoRepeat) { event.accepted = true; return }
        popup.playState = popup.isPlaying ? "paused" : "playing"
        popup.runCtl("action", "toggle", ["toggle"])
        event.accepted = true
      } else if (k === Qt.Key_Tab || k === Qt.Key_L) {
        popup.stepTab(1)
        event.accepted = true
      } else if (k === Qt.Key_Backtab || k === Qt.Key_H) {
        popup.stepTab(-1)
        event.accepted = true
      } else if (k === Qt.Key_Right) {
        if (popup.trackSeekable && popup.trackDuration > 0) {
          var stepR = popup.trackDuration >= 900 ? 15 : 5
          popup.seekTo(popup.trackPosition + stepR)
          event.accepted = true
        }
      } else if (k === Qt.Key_Left) {
        if (popup.trackSeekable && popup.trackDuration > 0) {
          var stepL = popup.trackDuration >= 900 ? 15 : 5
          popup.seekTo(popup.trackPosition - stepL)
          event.accepted = true
        }
      } else if (k === Qt.Key_Backspace) {
        if (popup.setupPanelMode !== "") {
          popup.closeServiceSetup()
          event.accepted = true
        } else if (popup.inDrillDown) {
          popup.stepBack()
          event.accepted = true
        }
      } else if (k === Qt.Key_N) {
        popup.runCtl("action", "next", ["next"])
        event.accepted = true
      } else if (k === Qt.Key_P) {
        popup.runCtl("action", "prev", ["prev"])
        event.accepted = true
      } else if (k === Qt.Key_S) {
        popup.runCtl("action", "shuffle", ["shuffle"])
        event.accepted = true
      } else if (k === Qt.Key_R) {
        popup.runCtl("action", "repeat", ["repeat"])
        event.accepted = true
      } else if (k === Qt.Key_V) {
        if (popup.owner && typeof popup.owner.stepVisualizer === "function") {
          popup.owner.stepVisualizer(1)
          event.accepted = true
        }
      } else if (k === Qt.Key_F) {
        if (popup.showPodcastFilter) {
          if (!event.isAutoRepeat) popup.cyclePodcastFilter()
          event.accepted = true
        }
      } else if (k === Qt.Key_Slash) {
        if (popup.showSearchBar) {
          searchInput.forceActiveFocus()
          event.accepted = true
        }
      } else if (k === Qt.Key_Comma) {
        if (popup.setupPanelMode === "settings") popup.closeServiceSetup()
        else popup.openSettings()
        event.accepted = true
      } else if (k >= Qt.Key_1 && k <= Qt.Key_9) {
        var tabIdx = k - Qt.Key_1
        var tabs = popup.tabModel || []
        if (tabIdx >= 0 && tabIdx < tabs.length) {
          popup.selectTab(tabs[tabIdx].id, true)
          event.accepted = true
        }
      }
    }

    Column {
      id: mainCol
      anchors.fill: parent
      anchors.margins: popup.isTuiTheme ? popup.sc(10) : popup.sc(14)
      spacing: popup.isTuiTheme ? popup.sc(6) : popup.sc(10)

      // 0. Terminal-native CLIAMP title bar (TUI theme only)
      Column {
        id: tuiTopChrome
        visible: popup.isTuiTheme
        width: parent.width
        spacing: Commons.Style.space(4)

        // ┌─ cliamp ────────────────────────── [PLAYING] ─┐
        Item {
          width: parent.width
          height: Commons.Style.space(18)

          Text {
            id: tuiTitleLeft
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "─ cliamp "
            color: popup.tAccent
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: true
          }

          Rectangle {
            anchors.left: tuiTitleLeft.right
            anchors.right: tuiTitleRight.left
            anchors.verticalCenter: parent.verticalCenter
            height: 1
            color: popup.tBorder
          }

          Text {
            id: tuiTitleRight
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: " " + (popup.isPlaying ? "[PLAYING]" : (popup.shownTitle !== "" ? "[PAUSED]" : "[IDLE]")) + " ─"
            color: popup.isPlaying ? popup.tAccent : popup.tTextMuted
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: popup.isPlaying
          }
        }
      }

      // 1. Now-Playing Header (+ Interactive Seek / Progress Bar beside large artwork, or terminal-native CLI-AMP deck)
      Rectangle {
        id: nowPlayingHeader
        width: parent.width
        height: popup.isTuiTheme
          ? popup.sc(popup.showProgressBar ? 124 : 108)
          : (popup.showProgressBar ? popup.sc(116) : popup.sc(94))
        radius: popup.tCustom ? 0 : (Commons.Style.cornerRadius + 2)
        clip: popup.showPopupVisualizer || popup.isTuiTheme
        color: popup.isTuiTheme
          ? "transparent"
          : (popup.showPopupVisualizer
              ? Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.52)
              : popup.tSurface)
        border.width: popup.isTuiTheme ? 0 : popup.tBorderWidth
        border.color: popup.showPopupVisualizer
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.36)
          : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.11)

        // Terminal-native CLIAMP Now-Playing Deck (TUI theme only)
        Column {
          id: tuiDeckCol
          visible: popup.isTuiTheme
          anchors.fill: parent
          anchors.bottomMargin: Commons.Style.space(6)
          spacing: Commons.Style.space(4)

          // Full-width live FFT visualizer strip: ▁▂▄▇█▅▃▂▁▃▆█▇▄▂▁
          Item {
            id: tuiDeckVisBox
            width: parent.width
            height: popup.sc(26)

            Canvas {
              id: tuiDeckVisCanvas
              anchors.fill: parent
              antialiasing: true

              Connections {
                target: Commons.Color
                function onAccentChanged() { popup.requestPopupVisPaint() }
              }

              onWidthChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()
              onHeightChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()

              onPaint: {
                if (!popup.isTuiTheme || width <= 0 || height <= 0) return
                Visualizers.paint(
                  popup.effectiveVisPreset,
                  getContext("2d"),
                  width,
                  height,
                  32,
                  8,
                  popup.visBars,
                  popup.visEnergy,
                  popup.visFrame,
                  Commons.Color.popups.text,
                  Commons.Color.accent,
                  popup.headerVisState
                )
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(tuiDeckVisBox, popup.tr("tooltip.visualizerBar", "Visualizer: %1 · Click or scroll to cycle").arg(popup.effectiveVisPreset))
              onExited: popup.hideTip(tuiDeckVisBox)
              onClicked: if (popup.owner && typeof popup.owner.stepVisualizer === "function") popup.owner.stepVisualizer(1)
              onWheel: function(wheel) {
                if (wheel.angleDelta.y === 0) return
                if (popup.owner && typeof popup.owner.stepVisualizer === "function") {
                  popup.owner.stepVisualizer(wheel.angleDelta.y > 0 ? -1 : 1)
                }
                wheel.accepted = true
              }
            }
          }

          // > Midnight City
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: "> " + (popup.shownTitle !== "" ? popup.shownTitle : popup.tr("status.ready", "Nothing playing"))
            color: popup.tText
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.body
            font.bold: true
          }

          //   M83 · Hurry Up, We're Dreaming
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: "  " + (
              (popup.shownArtist !== "" && popup.shownAlbum !== "" && popup.shownAlbum !== popup.shownArtist)
                ? (popup.shownArtist + " · " + popup.shownAlbum)
                : (popup.shownArtist !== "" ? popup.shownArtist : (popup.shownAlbum !== "" ? popup.shownAlbum : popup.tr("status.pickPrompt", "Pick a playlist or album")))
            )
            color: popup.tTextMuted
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.caption
          }

          //   [◀◀]   [ ▶ / ❚❚ ]   [▶▶]     01:42/04:03
          Item {
            width: parent.width
            height: Commons.Style.space(22)

            Row {
              anchors.left: parent.left
              anchors.leftMargin: Commons.Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Commons.Style.space(12)
              LayoutMirroring.enabled: false
              LayoutMirroring.childrenInherit: true

              Text {
                id: tuiPrevTxt
                textFormat: Text.PlainText
                text: "[◀◀]"
                color: tuiPrevArea.containsMouse ? popup.tAccent : popup.tText
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: tuiPrevArea.containsMouse
                MouseArea {
                  id: tuiPrevArea
                  anchors.fill: parent
                  anchors.margins: -Commons.Style.space(3)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(tuiPrevTxt, popup.tr("tooltip.prev", "Previous track"))
                  onExited: popup.hideTip(tuiPrevTxt)
                  onClicked: { popup.hideTip(tuiPrevTxt); popup.runCtl("action", "prev", ["prev"]) }
                }
              }

              Text {
                id: tuiPlayTxt
                textFormat: Text.PlainText
                text: popup.isPlaying ? "[ ❚❚ ]" : "[ ▶ ]"
                color: tuiPlayArea.containsMouse ? Qt.lighter(popup.tAccent, 1.15) : popup.tAccent
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: true
                MouseArea {
                  id: tuiPlayArea
                  anchors.fill: parent
                  anchors.margins: -Commons.Style.space(3)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(tuiPlayTxt, popup.isPlaying ? popup.tr("tooltip.pause", "Pause") : popup.tr("tooltip.play", "Play"))
                  onExited: popup.hideTip(tuiPlayTxt)
                  onClicked: { popup.hideTip(tuiPlayTxt); popup.runCtl("action", "toggle", ["toggle"]) }
                }
              }

              Text {
                id: tuiNextTxt
                textFormat: Text.PlainText
                text: "[▶▶]"
                color: tuiNextArea.containsMouse ? popup.tAccent : popup.tText
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: tuiNextArea.containsMouse
                MouseArea {
                  id: tuiNextArea
                  anchors.fill: parent
                  anchors.margins: -Commons.Style.space(3)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(tuiNextTxt, popup.tr("tooltip.next", "Next track"))
                  onExited: popup.hideTip(tuiNextTxt)
                  onClicked: { popup.hideTip(tuiNextTxt); popup.runCtl("action", "next", ["next"]) }
                }
              }

              Text {
                id: tuiOpenTxt
                textFormat: Text.PlainText
                text: "[TUI]"
                color: tuiOpenArea.containsMouse ? popup.tAccent : popup.tTextMuted
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption
                MouseArea {
                  id: tuiOpenArea
                  anchors.fill: parent
                  anchors.margins: -Commons.Style.space(3)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(tuiOpenTxt, popup.tr("tooltip.openTui", "Open Cliamp window"))
                  onExited: popup.hideTip(tuiOpenTxt)
                  onClicked: { popup.hideTip(tuiOpenTxt); popup.openFullTui() }
                }
              }
            }

            Text {
              visible: popup.showProgressBar
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: popup.fmtTime(popup.displayedPosition) + "/" + popup.fmtTime(popup.trackDuration)
              color: popup.seekingDrag ? popup.tAccent : popup.tTextMuted
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.caption
              font.bold: popup.seekingDrag
            }
          }

          // Slim terminal seek rail (interactive click/drag/scroll)
          Item {
            id: tuiSeekArea
            visible: popup.showProgressBar
            width: parent.width
            height: visible ? Commons.Style.space(10) : 0
            readonly property real ratio: popup.trackDuration > 0
              ? Math.max(0, Math.min(1, popup.displayedPosition / popup.trackDuration))
              : 0
            readonly property int wheelStep: popup.trackDuration >= 900 ? 15 : 5

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              height: (tuiSeekMouse.containsMouse || popup.seekingDrag) ? 4 : 3
              color: popup.tBorder

              Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(0, Math.min(parent.width, parent.width * tuiSeekArea.ratio))
                color: popup.tAccent
              }
            }

            MouseArea {
              id: tuiSeekMouse
              anchors.fill: parent
              hoverEnabled: true
              preventStealing: true
              cursorShape: popup.trackSeekable ? Qt.PointingHandCursor : Qt.ArrowCursor
              function posForX(mx) {
                if (popup.trackDuration <= 0 || width <= 0) return 0
                return Math.max(0, Math.min(popup.trackDuration, (mx / width) * popup.trackDuration))
              }
              onPressed: function(mouse) {
                if (!popup.trackSeekable || mouse.button !== Qt.LeftButton) return
                popup.seekingDrag = true
                popup.seekPreviewPos = posForX(mouse.x)
              }
              onPositionChanged: function(mouse) {
                if (!popup.seekingDrag) return
                popup.seekPreviewPos = posForX(mouse.x)
              }
              onReleased: function(mouse) {
                if (mouse.button !== Qt.LeftButton || !popup.seekingDrag) return
                var target = posForX(mouse.x)
                popup.seekingDrag = false
                popup.seekTo(target)
              }
              onCanceled: popup.seekingDrag = false
              onWheel: function(wheel) {
                if (!popup.trackSeekable || popup.trackDuration <= 0) return
                var delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
                if (delta === 0) return
                popup.seekTo(popup.trackPosition + (delta > 0 ? tuiSeekArea.wheelStep : -tuiSeekArea.wheelStep))
                wheel.accepted = true
              }
            }
          }
        }

        // Bottom ├─────────────────────────────────────────────┤ separator in TUI mode
        Rectangle {
          visible: popup.isTuiTheme
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: popup.tBorder
        }

        // Live header visualizer layer (Default theme when popup visualizer toggle is on)
        Canvas {
          id: headerVisCanvas
          visible: popup.showPopupVisualizer && !popup.isTuiTheme
          anchors.fill: parent
          anchors.margins: 1
          opacity: 0.36
          antialiasing: true

          onWidthChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()
          onHeightChanged: if (width > 0 && height > 0) popup.requestPopupVisPaint()

          onPaint: {
            if (!popup.showPopupVisualizer || popup.isTuiTheme || width <= 0 || height <= 0) return
            Visualizers.paint(
              popup.effectiveVisPreset,
              getContext("2d"),
              width,
              height,
              30,
              9,
              popup.visBars,
              popup.visEnergy,
              popup.visFrame,
              popup.tText,
              popup.tAccent,
              popup.headerVisState
            )
          }
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.RightButton
          onClicked: function(mouse) {
            if (!popup.canWatchVideo) return
            popup.openContextMenu(nowPlayingHeader, mouse.x, mouse.y, [{
              kind: "action",
              icon: popup.sourceOpenIcon(popup.videoSource, popup.videoSourceIsVideo),
              iconColor: popup.sourceOpenIconColor(popup.videoSource),
              label: popup.sourceOpenLabel(popup.videoSource, popup.videoSourceIsVideo),
              danger: false,
              action: "open-video-current",
              payload: ({})
            }])
          }
        }

        Row {
          id: headerTopRow
          visible: !popup.isTuiTheme
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(12)
          anchors.rightMargin: Commons.Style.space(12)
          spacing: Commons.Style.space(14)

          AlbumArt {
            id: headerArt
            width: Math.max(Commons.Style.space(58), Math.min(Commons.Style.space(96), popup.sc(78)))
            height: width
            anchors.verticalCenter: parent.verticalCenter
            artUrl: popup.resolveArtUrl(popup.shownArtUrl)
            activeLoad: popup.visible && !popup.isTuiTheme
            cornerRadius: Math.min(Commons.Style.cornerRadius + 2, Commons.Style.space(10))
            fallbackBackground: popup.isPlaying
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)
            fallbackIcon: popup.isPlaying ? "\u{F075A}" : "\u{F0387}"
            fallbackIconColor: popup.isPlaying ? popup.tAccent : popup.tText
            fallbackIconSize: Commons.Style.font.subtitle + 8
            borderWidth: 1
            borderColor: popup.isPlaying
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
              : popup.tBorder
            cacheImage: false
          }

          Column {
            width: Math.max(Commons.Style.space(120), parent.width - headerArt.width - parent.spacing)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(3)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: popup.shownTitle !== "" ? popup.shownTitle : popup.tr("status.ready", "Nothing playing")
              color: popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.body + 1
              font.bold: true
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: {
                if (popup.shownArtist !== "" && popup.shownAlbum !== "" && popup.shownAlbum !== popup.shownArtist) {
                  return popup.shownArtist + " · " + popup.shownAlbum
                }
                if (popup.shownArtist !== "") return popup.shownArtist
                if (popup.shownAlbum !== "") return popup.shownAlbum
                return popup.shownTitle !== "" ? popup.tr("app.name", "Cliamp") : popup.tr("status.pickPrompt", "Pick a playlist or album")
              }
              color: popup.tTextMuted
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.caption
            }

            Row {
              id: headerControls
              spacing: Commons.Style.space(8)
              topPadding: Commons.Style.space(2)
              LayoutMirroring.enabled: false
              LayoutMirroring.childrenInherit: true

              Rectangle {
                id: prevBtn
                width: Commons.Style.space(26); height: Commons.Style.space(26)
                radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                anchors.verticalCenter: parent.verticalCenter
                color: prevBtnArea.containsMouse
                  ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                  : "transparent"
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u{F04AE}"
                  color: prevBtnArea.containsMouse
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.body
                }
                MouseArea {
                  id: prevBtnArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(prevBtn, popup.tr("tooltip.prev", "Previous track"))
                  onExited: popup.hideTip(prevBtn)
                  onClicked: {
                    popup.hideTip(prevBtn)
                    popup.runCtl("action", "prev", ["prev"])
                  }
                }
              }

              // Glowing theme-accent circular Play / Pause button
              Item {
                id: playBtnWrap
                width: Commons.Style.space(32)
                height: Commons.Style.space(32)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                  anchors.centerIn: parent
                  width: parent.width
                  height: parent.height
                  radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                  color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, playBtnArea.containsMouse ? 0.34 : 0.22)
                }

                Rectangle {
                  id: playBtn
                  anchors.centerIn: parent
                  width: Commons.Style.space(26); height: Commons.Style.space(26)
                  radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                  color: playBtnArea.containsMouse
                    ? Qt.lighter(popup.tAccent, 1.12)
                    : popup.tAccent
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: popup.isPlaying ? "\u{F03E4}" : "\u{F040A}"
                    color: popup.tOnAccent
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.body
                  }
                  MouseArea {
                    id: playBtnArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: popup.showTip(playBtn, popup.isPlaying ? popup.tr("tooltip.pause", "Pause") : popup.tr("tooltip.play", "Play"))
                    onExited: popup.hideTip(playBtn)
                    onClicked: {
                      popup.hideTip(playBtn)
                      popup.runCtl("action", "toggle", ["toggle"])
                    }
                  }
                }
              }

              Rectangle {
                id: nextBtn
                width: Commons.Style.space(26); height: Commons.Style.space(26)
                radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                anchors.verticalCenter: parent.verticalCenter
                color: nextBtnArea.containsMouse
                  ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                  : "transparent"
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u{F04AD}"
                  color: nextBtnArea.containsMouse
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.body
                }
                MouseArea {
                  id: nextBtnArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(nextBtn, popup.tr("tooltip.next", "Next track"))
                  onExited: popup.hideTip(nextBtn)
                  onClicked: {
                    popup.hideTip(nextBtn)
                    popup.runCtl("action", "next", ["next"])
                  }
                }
              }

              Rectangle {
                width: 1
                height: Commons.Style.space(14)
                anchors.verticalCenter: parent.verticalCenter
                color: popup.tBorder
              }

              Rectangle {
                id: tuiBtn
                width: Commons.Style.space(26); height: Commons.Style.space(26)
                radius: popup.tCustom ? popup.tRadius : Commons.Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                color: tuiBtnArea.containsMouse
                  ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                  : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06))
                border.width: popup.tBorderWidth
                border.color: tuiBtnArea.containsMouse
                  ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                  : popup.tBorder
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u{F018D}"
                  color: tuiBtnArea.containsMouse
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.78)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.bodySmall
                }
                MouseArea {
                  id: tuiBtnArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: popup.showTip(tuiBtn, popup.tr("tooltip.openTui", "Open Cliamp window"))
                  onExited: popup.hideTip(tuiBtn)
                  onClicked: {
                    popup.hideTip(tuiBtn)
                    popup.openFullTui()
                  }
                }
              }
            }

            // Interactive Seek / Progress Bar right beneath controls, beside large artwork (matching preview-podcasts_v2)
            Item {
              id: progressBarRow
              visible: popup.showProgressBar
              width: parent.width
              height: visible ? Commons.Style.space(28) : 0

              readonly property real ratio: popup.trackDuration > 0
                ? Math.max(0, Math.min(1, popup.displayedPosition / popup.trackDuration))
                : 0
              readonly property int wheelStep: popup.trackDuration >= 900 ? 15 : 5

              Item {
                id: seekTrackArea
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: Commons.Style.space(2)
                height: Commons.Style.space(14)

                readonly property bool activeHover: (seekMouse.containsMouse || popup.seekingDrag) && popup.trackSeekable

                Rectangle {
                  id: seekRail
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  height: seekTrackArea.activeHover ? Commons.Style.space(5) : Commons.Style.space(4)
                  radius: (popup.tCustom && popup.tRadius === 0) ? 0 : (height / 2)
                  color: popup.tCustom
                    ? popup.tBorder
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                  Behavior on height { NumberAnimation { duration: Commons.Style.duration(90) } }

                  Rectangle {
                    id: seekFill
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(0, Math.min(parent.width, parent.width * progressBarRow.ratio))
                    radius: parent.radius
                    color: popup.tAccent
                  }
                }

                Rectangle {
                  id: seekThumbHalo
                  visible: popup.trackSeekable
                  width: seekTrackArea.activeHover ? Commons.Style.space(16) : Commons.Style.space(12)
                  height: width
                  radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                  x: Math.max(-2, Math.min(seekTrackArea.width - width + 2, seekRail.width * progressBarRow.ratio - width / 2))
                  anchors.verticalCenter: parent.verticalCenter
                  color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, seekTrackArea.activeHover ? 0.34 : 0.20)

                  Rectangle {
                    id: seekThumb
                    anchors.centerIn: parent
                    width: seekTrackArea.activeHover ? Commons.Style.space(10) : Commons.Style.space(8)
                    height: width
                    radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                    color: popup.tAccent
                    border.width: 1
                    border.color: popup.tBg

                    Behavior on width { NumberAnimation { duration: Commons.Style.duration(90) } }
                  }

                  Behavior on width { NumberAnimation { duration: Commons.Style.duration(90) } }
                }

                MouseArea {
                  id: seekMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  preventStealing: true
                  cursorShape: popup.trackSeekable ? Qt.PointingHandCursor : Qt.ArrowCursor

                  function posForX(mx) {
                    if (popup.trackDuration <= 0 || width <= 0) return 0
                    return Math.max(0, Math.min(popup.trackDuration, (mx / width) * popup.trackDuration))
                  }

                  onEntered: {
                    if (popup.trackSeekable && !popup.seekingDrag) {
                      popup.showTip(
                        seekTrackArea,
                        popup.tr("tooltip.seekBar", "Click or drag to seek · Scroll ±%1s").arg(progressBarRow.wheelStep)
                      )
                    }
                  }
                  onExited: popup.hideTip(seekTrackArea)

                  onPressed: function(mouse) {
                    if (!popup.trackSeekable || mouse.button !== Qt.LeftButton) return
                    popup.hideTip(seekTrackArea)
                    popup.seekingDrag = true
                    popup.seekPreviewPos = posForX(mouse.x)
                  }

                  onPositionChanged: function(mouse) {
                    if (!popup.seekingDrag) return
                    popup.seekPreviewPos = posForX(mouse.x)
                  }

                  onReleased: function(mouse) {
                    if (mouse.button !== Qt.LeftButton || !popup.seekingDrag) return
                    var target = posForX(mouse.x)
                    popup.seekingDrag = false
                    popup.seekTo(target)
                  }

                  onCanceled: {
                    popup.seekingDrag = false
                  }

                  onWheel: function(wheel) {
                    if (!popup.trackSeekable || popup.trackDuration <= 0) return
                    var delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
                    if (delta === 0) return
                    var step = delta > 0 ? progressBarRow.wheelStep : -progressBarRow.wheelStep
                    popup.seekTo(popup.trackPosition + step)
                    wheel.accepted = true
                  }
                }
              }

              Text {
                id: posLabel
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                textFormat: Text.PlainText
                text: popup.fmtTime(popup.displayedPosition)
                color: popup.seekingDrag ? popup.tAccent : popup.tTextMuted
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption - 1
                font.bold: popup.seekingDrag
              }

              Text {
                id: durLabel
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                textFormat: Text.PlainText
                text: popup.fmtTime(popup.trackDuration)
                color: popup.tTextMuted
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption - 1
              }
            }
          }
        }
      }

      // QUEUE / PROVIDERS section header (TUI theme only)
      Text {
        visible: popup.isTuiTheme
        width: parent.width
        height: visible ? Commons.Style.space(14) : 0
        textFormat: Text.PlainText
        text: "QUEUE / PROVIDERS"
        color: popup.tTextMuted
        font.family: popup.tFont
        font.pixelSize: Commons.Style.font.caption - 1
        font.bold: true
      }

      // 2. Scrollable Top Provider Icon Tabs + Shuffle / Repeat / Accounts / Refresh pills
      Item {
        width: parent.width
        height: popup.sc(34)

        Item {
          id: tabStrip
          anchors.left: parent.left
          anchors.right: tabDivider.left
          anchors.rightMargin: Commons.Style.space(8)
          anchors.top: parent.top
          anchors.bottom: parent.bottom

          readonly property bool overflows: tabRow.implicitWidth > tabStrip.width

          // Click-and-drag reorder state for all tabs (including Queue)
          property bool dragActive: false
          property int dragSourceIdx: -1
          property int dragTargetIdx: -1
          property string dragLabel: ""
          property real dragWidth: 0
          property bool dragSelected: false
          property real dragGhostX: 0
          property real dragPointerStripX: 0

          function updateDragTarget(stripX) {
            if (!dragActive) return
            dragPointerStripX = stripX
            var minX = tabFlick.x
            var maxX = Math.max(minX, tabFlick.x + tabFlick.width - dragWidth)
            dragGhostX = Math.max(minX, Math.min(maxX, stripX - dragWidth * 0.5))

            // Pointer X inside tabRow coordinate space (unshifted item.x values stay stable)
            var rowCenterX = (stripX - tabFlick.x) + tabFlick.contentX
            var target = 0
            for (var i = 0; i < tabRepeater.count; i++) {
              if (i === dragSourceIdx) continue
              var it = tabRepeater.itemAt(i)
              if (!it) continue
              if (rowCenterX > it.x + it.width * 0.5) target++
            }
            var maxTarget = Math.max(0, tabRepeater.count - 1)
            dragTargetIdx = Math.max(0, Math.min(maxTarget, target))
          }

          function endDrag(commit) {
            if (!dragActive) return
            var fromIdx = dragSourceIdx
            var toIdx = dragTargetIdx
            dragActive = false
            dragSourceIdx = -1
            dragTargetIdx = -1
            dragLabel = ""
            dragWidth = 0
            dragSelected = false
            if (commit && fromIdx !== toIdx && fromIdx >= 0 && toIdx >= 0) {
              popup.reorderSources(fromIdx, toIdx)
            }
          }

          Timer {
            id: dragEdgeScrollTimer
            interval: 16
            repeat: true
            running: tabStrip.dragActive && tabFlick.maxScrollX > 0
            onTriggered: {
              var edgeZone = Commons.Style.space(26)
              var localX = tabStrip.dragPointerStripX - tabFlick.x
              if (localX < edgeZone && tabFlick.canScrollLeft) {
                tabFlick.contentX = Math.max(0, tabFlick.contentX - 4)
                tabStrip.updateDragTarget(tabStrip.dragPointerStripX)
              } else if (localX > tabFlick.width - edgeZone && tabFlick.canScrollRight) {
                tabFlick.contentX = Math.min(tabFlick.maxScrollX, tabFlick.contentX + 4)
                tabStrip.updateDragTarget(tabStrip.dragPointerStripX)
              }
            }
          }

          // Right-click empty space in the source bar to add/reset sources
          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: function(mouse) {
              popup.openSourceContextMenu(tabStrip, mouse.x, mouse.y, null)
            }
          }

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
            width: visible ? popup.sc(22) : 0
            height: popup.sc(30)
            radius: popup.tRadius
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: (tabFlick.canScrollLeft && leftScrollArea.containsMouse)
              ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"
              color: Qt.rgba(
                popup.tText.r,
                popup.tText.g,
                popup.tText.b,
                tabFlick.canScrollLeft ? 0.85 : 0.25
              )
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.body
            }

            MouseArea {
              id: leftScrollArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: tabFlick.canScrollLeft ? Qt.PointingHandCursor : Qt.ArrowCursor
              onEntered: if (tabFlick.canScrollLeft) popup.showTip(tabScrollLeftBtn, popup.tr("tooltip.scrollLeft", "Scroll sources left"))
              onExited: popup.hideTip(tabScrollLeftBtn)
              onClicked: {
                popup.hideTip(tabScrollLeftBtn)
                if (tabFlick.canScrollLeft) tabFlick.scrollBy(-Commons.Style.space(120))
              }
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
            interactive: contentWidth > width && !tabStrip.dragActive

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
              spacing: popup.sc(6)

              Repeater {
                id: tabRepeater
                model: popup.tabModel

                delegate: Rectangle {
                  id: tabPill
                  required property var modelData
                  required property int index
                  readonly property bool selected: popup.activeTab === modelData.id
                  readonly property bool draggable: true
                  readonly property int sourceIdx: index
                  readonly property bool isBeingDragged: tabStrip.dragActive && tabStrip.dragSourceIdx === sourceIdx
                  readonly property real dragShiftX: {
                    if (!tabStrip.dragActive || isBeingDragged) return 0
                    var pitch = tabStrip.dragWidth + tabRow.spacing
                    if (tabStrip.dragSourceIdx < tabStrip.dragTargetIdx) {
                      if (sourceIdx > tabStrip.dragSourceIdx && sourceIdx <= tabStrip.dragTargetIdx) return -pitch
                    } else if (tabStrip.dragSourceIdx > tabStrip.dragTargetIdx) {
                      if (sourceIdx >= tabStrip.dragTargetIdx && sourceIdx < tabStrip.dragSourceIdx) return pitch
                    }
                    return 0
                  }

                  readonly property string tabIcon: popup.sourceIcon(modelData.id)
                  readonly property string tabBrandColor: popup.sourceBrandColor(modelData.id)
                  readonly property bool iconOnly: !popup.isTuiTheme && (popup.tabStyle !== "labels") && tabIcon !== ""

                  width: popup.isTuiTheme
                    ? (tabContentRow.implicitWidth + popup.sc(8))
                    : (iconOnly
                        ? Math.max(popup.sc(36), tabContentRow.implicitWidth + popup.sc(16))
                        : (tabContentRow.implicitWidth + popup.sc(18)))
                  height: popup.isTuiTheme ? popup.sc(24) : popup.sc(30)
                  radius: popup.tRadius
                  opacity: isBeingDragged ? 0.25 : 1.0
                  color: popup.isTuiTheme
                    ? "transparent"
                    : (selected
                        ? popup.tAccent
                        : (tabHover.containsMouse
                            ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)))
                  border.width: 0
                  border.color: selected ? popup.tAccent : popup.tBorder

                  transform: Translate {
                    x: tabPill.dragShiftX
                    Behavior on x {
                      enabled: tabStrip.dragActive
                      NumberAnimation {
                        duration: Commons.Style.duration(140)
                        easing.type: Easing.OutCubic
                      }
                    }
                  }

                  onSelectedChanged: if (selected && !tabStrip.dragActive) tabFlick.ensureItemVisible(tabPill)

                  Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }

                  Row {
                    id: tabContentRow
                    anchors.centerIn: parent
                    spacing: popup.sc(4)

                    Text {
                      visible: !popup.isTuiTheme && tabPill.tabIcon !== ""
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: tabPill.tabIcon
                      color: tabPill.selected
                        ? popup.tOnAccent
                        : (tabPill.tabBrandColor !== ""
                            ? tabPill.tabBrandColor
                            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.78))
                      font.family: popup.tFont
                      font.pixelSize: Math.max(11, Math.round((Commons.Style.font.body + 2) * popup.popupScaleFactor))
                    }

                    Text {
                      id: tabLabel
                      visible: popup.isTuiTheme || !tabPill.iconOnly || (modelData.id === "queue" && popup.queueItems.length > 0)
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: {
                        if (popup.isTuiTheme) {
                          var lbl = modelData.label
                          return selected ? ("[" + lbl + "]") : lbl
                        }
                        if (tabPill.iconOnly) return Commons.I18n.formatNumber(popup.queueItems.length)
                        return (modelData.id === "queue" && popup.queueItems.length > 0)
                          ? modelData.label + " (" + Commons.I18n.formatNumber(popup.queueItems.length) + ")"
                          : modelData.label
                      }
                      color: popup.isTuiTheme
                        ? (selected ? popup.tAccent : (tabHover.containsMouse ? popup.tText : popup.tTextMuted))
                        : (selected ? popup.tOnAccent : popup.tText)
                      font.family: popup.tFont
                      font.pixelSize: Math.max(9, Math.round(Commons.Style.font.caption * popup.popupScaleFactor))
                      font.bold: selected
                    }
                  }

                  MouseArea {
                    id: tabHover
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: tabPill.isBeingDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                    property real pressStripX: 0
                    property bool leftPressed: false
                    property bool movedIntoDrag: false

                    onEntered: {
                      if (tabStrip.dragActive) return
                      var baseTip = modelData.id === "queue"
                        ? popup.tr("tooltip.queueTab", "Current queue · Drag to reorder · Right-click to clear or manage sources")
                        : popup.tr("tooltip.sourceTab", "Drag to reorder · Right-click for options")
                      popup.showTip(
                        tabPill,
                        tabPill.iconOnly
                          ? (modelData.label + (modelData.id === "queue" && popup.queueItems.length > 0 ? " (" + Commons.I18n.formatNumber(popup.queueItems.length) + ")" : "") + " · " + baseTip)
                          : baseTip
                      )
                    }
                    onExited: popup.hideTip(tabPill)

                    onPressed: function(mouse) {
                      popup.hideTip(tabPill)
                      if (mouse.button === Qt.RightButton) {
                        leftPressed = false
                        movedIntoDrag = false
                        popup.openSourceContextMenu(tabPill, mouse.x, mouse.y, modelData)
                        return
                      }
                      if (mouse.button === Qt.LeftButton) {
                        leftPressed = true
                        movedIntoDrag = false
                        pressStripX = tabPill.mapToItem(tabStrip, mouse.x, 0).x
                      }
                    }

                    onPositionChanged: function(mouse) {
                      if (!leftPressed) return
                      var curStripX = tabPill.mapToItem(tabStrip, mouse.x, 0).x
                      if (!movedIntoDrag && Math.abs(curStripX - pressStripX) >= Commons.Style.space(6)) {
                        movedIntoDrag = true
                        popup.closeContextMenu()
                        popup.hideTip(null)
                        tabScrollAnim.stop()
                        tabStrip.dragSourceIdx = tabPill.sourceIdx
                        tabStrip.dragTargetIdx = tabPill.sourceIdx
                        tabStrip.dragLabel = tabPill.iconOnly
                          ? (tabPill.tabIcon + (tabLabel.visible ? " " + tabLabel.text : ""))
                          : ((tabPill.tabIcon !== "" ? tabPill.tabIcon + " " : "") + tabLabel.text)
                        tabStrip.dragWidth = tabPill.width
                        tabStrip.dragSelected = tabPill.selected
                        tabStrip.dragActive = true
                      }
                      if (movedIntoDrag) {
                        tabStrip.updateDragTarget(curStripX)
                      }
                    }

                    onReleased: function(mouse) {
                      if (mouse.button !== Qt.LeftButton) return
                      var wasDrag = movedIntoDrag
                      leftPressed = false
                      movedIntoDrag = false
                      if (wasDrag) {
                        tabStrip.endDrag(true)
                      } else if (containsMouse) {
                        popup.selectTab(modelData.id, true)
                        tabFlick.ensureItemVisible(tabPill)
                      }
                    }

                    onCanceled: {
                      var wasDrag = movedIntoDrag
                      leftPressed = false
                      movedIntoDrag = false
                      if (wasDrag) tabStrip.endDrag(false)
                    }
                  }
                }
              }
            }
          }

          // Floating drag ghost pill shown while reordering sources
          Rectangle {
            id: dragGhost
            visible: tabStrip.dragActive
            z: 30
            x: tabStrip.dragGhostX
            anchors.verticalCenter: parent.verticalCenter
            width: tabStrip.dragWidth
            height: popup.sc(30)
            radius: popup.tRadius
            scale: 1.04
            color: tabStrip.dragSelected
              ? popup.tAccent
              : Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.96)
            border.width: 1
            border.color: popup.tAccent

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: tabStrip.dragLabel
              color: tabStrip.dragSelected ? popup.tOnAccent : popup.tAccent
              font.family: popup.tFont
              font.pixelSize: Math.max(11, Math.round((Commons.Style.font.body + 1) * popup.popupScaleFactor))
              font.bold: true
            }
          }

          Rectangle {
            id: tabScrollRightBtn
            visible: tabStrip.overflows
            width: visible ? popup.sc(22) : 0
            height: popup.sc(30)
            radius: popup.tRadius
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            color: (tabFlick.canScrollRight && rightScrollArea.containsMouse)
              ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
              color: Qt.rgba(
                popup.tText.r,
                popup.tText.g,
                popup.tText.b,
                tabFlick.canScrollRight ? 0.85 : 0.25
              )
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.body
            }

            MouseArea {
              id: rightScrollArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: tabFlick.canScrollRight ? Qt.PointingHandCursor : Qt.ArrowCursor
              onEntered: if (tabFlick.canScrollRight) popup.showTip(tabScrollRightBtn, popup.tr("tooltip.scrollRight", "Scroll sources right"))
              onExited: popup.hideTip(tabScrollRightBtn)
              onClicked: {
                popup.hideTip(tabScrollRightBtn)
                if (tabFlick.canScrollRight) tabFlick.scrollBy(Commons.Style.space(120))
              }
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
          color: popup.tBorder
        }

        Row {
          id: actionButtonsRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: popup.sc(5)

          Rectangle {
            id: shuffleBtn
            width: popup.sc(28); height: popup.sc(28)
            radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
            color: popup.shuffleOn
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
              : (shufHover.containsMouse ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12) : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F049D}"
              color: popup.shuffleOn ? popup.tAccent : popup.tTextMuted
              font.family: popup.tFont
              font.pixelSize: Math.max(10, Math.round(Commons.Style.font.bodySmall * popup.popupScaleFactor))
            }
            MouseArea {
              id: shufHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(shuffleBtn, popup.shuffleOn ? popup.tr("tooltip.shuffleOn", "Shuffle: On") : popup.tr("tooltip.shuffleOff", "Shuffle: Off"))
              onExited: popup.hideTip(shuffleBtn)
              onClicked: {
                popup.hideTip(shuffleBtn)
                popup.runCtl("action", "shuffle", ["shuffle"])
              }
            }
          }

          Rectangle {
            id: repeatBtn
            width: popup.sc(28); height: popup.sc(28)
            radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
            readonly property bool repeatOn: popup.repeatMode.toLowerCase() !== "off"
            color: repeatOn
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
              : (repHover.containsMouse ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12) : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: popup.repeatMode.toLowerCase() === "one" ? "\u{F0458}" : "\u{F0456}"
              color: parent.repeatOn ? popup.tAccent : popup.tTextMuted
              font.family: popup.tFont
              font.pixelSize: Math.max(10, Math.round(Commons.Style.font.bodySmall * popup.popupScaleFactor))
            }
            MouseArea {
              id: repHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(repeatBtn, popup.tr("tooltip.repeat", "Cycle repeat (%1)").arg(popup.repeatMode))
              onExited: popup.hideTip(repeatBtn)
              onClicked: {
                popup.hideTip(repeatBtn)
                popup.runCtl("action", "repeat", ["repeat"])
              }
            }
          }

          Rectangle {
            id: accountsBtn
            width: popup.sc(28); height: popup.sc(28)
            radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
            readonly property bool panelActive: popup.setupPanelMode === "accounts" || popup.setupPanelMode === "agent"
            color: panelActive
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
              : (acctsBtnHover.containsMouse
                  ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                  : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0004}"
              color: (accountsBtn.panelActive || popup.hasDisconnectedService)
                ? popup.tAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
              font.family: popup.tFont
              font.pixelSize: Math.max(10, Math.round(Commons.Style.font.bodySmall * popup.popupScaleFactor))
            }
            Rectangle {
              visible: popup.hasDisconnectedService && !accountsBtn.panelActive
              width: Commons.Style.space(6)
              height: Commons.Style.space(6)
              radius: width / 2
              anchors.top: parent.top
              anchors.right: parent.right
              anchors.topMargin: Commons.Style.space(4)
              anchors.rightMargin: Commons.Style.space(4)
              color: popup.tAccent
            }
            MouseArea {
              id: acctsBtnHover
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(
                accountsBtn,
                popup.tr("tooltip.accountsBtn", "Accounts & Setup · Right-click for Agent-Assisted Setup")
              )
              onExited: popup.hideTip(accountsBtn)
              onClicked: function(mouse) {
                popup.hideTip(accountsBtn)
                if (mouse.button === Qt.RightButton) {
                  popup.openAgentSetup(popup.isServiceConnectable(popup.activeTab) ? popup.canonicalServiceId(popup.activeTab) : "all")
                } else if (popup.setupPanelMode === "accounts" || popup.setupPanelMode === "agent") {
                  popup.closeServiceSetup()
                } else {
                  popup.openServiceSetup("accounts")
                }
              }
            }
          }

          Rectangle {
            id: settingsBtn
            width: popup.sc(28); height: popup.sc(28)
            radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
            readonly property bool panelActive: popup.setupPanelMode === "settings"
            color: panelActive
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
              : (settingsBtnHover.containsMouse
                  ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                  : "transparent")
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0493}"
              color: settingsBtn.panelActive
                ? popup.tAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
              font.family: popup.tFont
              font.pixelSize: Math.max(10, Math.round(Commons.Style.font.bodySmall * popup.popupScaleFactor))
            }
            MouseArea {
              id: settingsBtnHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(settingsBtn, popup.tr("tooltip.settingsBtn", "Settings & Themes"))
              onExited: popup.hideTip(settingsBtn)
              onClicked: {
                popup.hideTip(settingsBtn)
                if (popup.setupPanelMode === "settings") popup.closeServiceSetup()
                else popup.openSettings()
              }
            }
          }

          Rectangle {
            id: refreshBtn
            width: popup.sc(28); height: popup.sc(28)
            radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
            color: refHover.containsMouse
              ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
              : "transparent"
            Text {
              id: refreshIcon
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: (popup.loadingSnap || popup.loadingList)
                ? popup.tAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
              font.family: popup.tFont
              font.pixelSize: Math.max(10, Math.round(Commons.Style.font.bodySmall * popup.popupScaleFactor))

              RotationAnimation on rotation {
                running: (popup.loadingSnap || popup.loadingList) && !Commons.Style.reduceMotion
                from: 0
                to: 360
                duration: Commons.Style.duration(750)
                loops: Animation.Infinite
                onRunningChanged: if (!running) refreshIcon.rotation = 0
              }
            }
            MouseArea {
              id: refHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(refreshBtn, popup.tr("tooltip.refresh", "Refresh current list"))
              onExited: popup.hideTip(refreshBtn)
              onClicked: {
                popup.hideTip(refreshBtn)
                popup.refreshCurrent()
              }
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
              width: popup.isTuiTheme ? (subRow.implicitWidth + Commons.Style.space(8)) : (subRow.implicitWidth + Commons.Style.space(20))
              height: popup.isTuiTheme ? Commons.Style.space(22) : Commons.Style.space(28)
              radius: popup.tRadius
              color: popup.isTuiTheme
                ? "transparent"
                : (selected
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
                    : (subHover.containsMouse
                        ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.10)
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.04)))
              border.width: (!popup.isTuiTheme && selected) ? 1 : 0
              border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.50)

              Row {
                id: subRow
                anchors.centerIn: parent
                spacing: Commons.Style.space(5)
                Text {
                  visible: !popup.isTuiTheme
                  textFormat: Text.PlainText
                  text: modelData.icon
                  color: selected ? popup.tAccent : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.65)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  textFormat: Text.PlainText
                  text: {
                    var base = modelData.label
                    if (modelData.id === "artists" && popup.navArtists && popup.navArtists.length > 0)
                      base = base + " (" + Commons.I18n.formatNumber(popup.navArtists.length) + ")"
                    else if (modelData.id === "albums" && popup.navAlbums && popup.navAlbums.length > 0)
                      base = base + " (" + Commons.I18n.formatNumber(popup.navAlbums.length) + ")"
                    return popup.isTuiTheme ? (selected ? ("[" + base + "]") : base) : base
                  }
                  color: selected ? popup.tAccent : (popup.isTuiTheme ? (subHover.containsMouse ? popup.tText : popup.tTextMuted) : popup.tText)
                  font.family: popup.tFont
                  font.pixelSize: popup.isTuiTheme ? Commons.Style.font.caption : Commons.Style.font.bodySmall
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

      // 3b. Drill-Down Header (Back pill + Title + Play All pill + subtle divider)
      Item {
        visible: popup.inDrillDown
        width: parent.width
        height: visible ? Commons.Style.space(34) : 0

        Row {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: Commons.Style.space(28)
          spacing: Commons.Style.space(10)

          Rectangle {
            id: backBtn
            width: backRow.implicitWidth + Commons.Style.space(18)
            height: Commons.Style.space(28)
            radius: popup.tRadius
            anchors.verticalCenter: parent.verticalCenter
            color: backArea.containsMouse
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.18)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)
            border.width: 1
            border.color: backArea.containsMouse
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)

            Row {
              id: backRow
              anchors.centerIn: parent
              spacing: Commons.Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.rightToLeft ? "\u{F0054}" : "\u{F004D}"
                color: popup.tText
                font.family: popup.tFont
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
                color: popup.tText
                font.family: popup.tFont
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

          AlbumArt {
            id: drillArt
            visible: !popup.isTuiTheme && popup.drillMode === "album" && popup.drillAlbumArt !== ""
            width: visible ? Commons.Style.space(30) : 0
            height: Commons.Style.space(30)
            anchors.verticalCenter: parent.verticalCenter
            artUrl: popup.resolveArtUrl(popup.drillAlbumArt)
            activeLoad: popup.visible && visible
            cornerRadius: Commons.Style.space(6)
            fallbackIcon: "\u{F0025}"
            fallbackIconColor: popup.tAccent
            fallbackIconSize: Commons.Style.font.bodySmall
            borderWidth: 1
            borderColor: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
          }

          Text {
            width: Math.max(
              Commons.Style.space(40),
              parent.width - backBtn.width
                - (drillArt.visible ? drillArt.width + Commons.Style.space(8) : 0)
                - (hiddenToggleBtn.visible ? hiddenToggleBtn.width + Commons.Style.space(8) : 0)
                - (playAllBtn.visible ? playAllBtn.width + Commons.Style.space(16) : Commons.Style.space(8))
            )
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: popup.drillName
            color: popup.tText
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.body
            font.bold: true
          }

          Rectangle {
            id: hiddenToggleBtn
            visible: popup.drillMode === "playlist" && popup.drillHiddenCount > 0
            width: visible ? hiddenToggleRow.implicitWidth + Commons.Style.space(14) : 0
            height: Commons.Style.space(26)
            radius: popup.tRadius
            anchors.verticalCenter: parent.verticalCenter
            color: popup.showHiddenTracks
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.24)
              : (hiddenToggleArea.containsMouse
                  ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                  : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08))
            border.width: popup.showHiddenTracks ? 1 : 0
            border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)

            Row {
              id: hiddenToggleRow
              anchors.centerIn: parent
              spacing: Commons.Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: popup.showHiddenTracks ? "\u{F0208}" : "\u{F0209}"
                color: popup.showHiddenTracks ? popup.tAccent : popup.tText
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(popup.drillHiddenCount)
                color: popup.showHiddenTracks ? popup.tAccent : popup.tText
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption
                font.bold: popup.showHiddenTracks
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              id: hiddenToggleArea
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: popup.showTip(
                hiddenToggleBtn,
                popup.showHiddenTracks
                  ? popup.tr("tooltip.hideHidden", "Hide hidden tracks · Right-click to restore all")
                  : popup.tr("tooltip.showHidden", "Show %1 hidden · Right-click to restore all").arg(Commons.I18n.formatNumber(popup.drillHiddenCount))
              )
              onExited: popup.hideTip(hiddenToggleBtn)
              onClicked: function(mouse) {
                popup.hideTip(hiddenToggleBtn)
                if (mouse.button === Qt.RightButton) {
                  popup.openContextMenu(hiddenToggleBtn, mouse.x, mouse.y, [
                    {
                      kind: "action",
                      icon: popup.showHiddenTracks ? "\u{F0209}" : "\u{F0208}",
                      label: popup.showHiddenTracks
                        ? popup.tr("menu.hideHiddenTracks", "Hide hidden tracks")
                        : popup.tr("menu.showHiddenTracks", "Show hidden tracks"),
                      danger: false,
                      action: "toggle-show-hidden",
                      payload: ({})
                    },
                    {
                      kind: "action",
                      icon: "\u{F0208}",
                      label: popup.tr("menu.unhideAll", "Unhide all (%1)").arg(Commons.I18n.formatNumber(popup.drillHiddenCount)),
                      danger: false,
                      action: "unhide-all",
                      payload: { provider: popup.drillProvider, id: popup.drillId }
                    }
                  ])
                } else {
                  popup.showHiddenTracks = !popup.showHiddenTracks
                }
              }
            }
          }

          Rectangle {
            id: playAllBtn
            visible: popup.drillMode === "playlist" || popup.drillMode === "album"
            readonly property bool kbFocused: popup.kbPlayAllFocused && visible
            width: visible ? playAllRow.implicitWidth + Commons.Style.space(18) : 0
            height: Commons.Style.space(28)
            radius: popup.tRadius
            anchors.verticalCenter: parent.verticalCenter
            color: (playAllArea.containsMouse || kbFocused) ? Qt.lighter(popup.tAccent, 1.15) : popup.tAccent
            border.width: kbFocused ? 2 : 0
            border.color: popup.tText

            Row {
              id: playAllRow
              anchors.centerIn: parent
              spacing: Commons.Style.space(4)
              Text {
                textFormat: Text.PlainText
                text: playAllBtn.kbFocused ? ">" : "\u{F040A}"
                color: popup.tOnAccent
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
                font.bold: playAllBtn.kbFocused
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: popup.tr("action.playAll", "Play all")
                color: popup.tOnAccent
                font.family: popup.tFont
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

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.11)
        }
      }

      // 3c. Search Bar (+ Hidden, Sort & New Playlist buttons, theme-matched)
      Item {
        id: searchBarRow
        visible: popup.showSearchBar
        width: parent.width
        height: visible ? Commons.Style.space(32) : 0

        Rectangle {
          id: searchBar
          anchors.left: parent.left
          anchors.right: hiddenPlaylistsToggleBtn.visible
            ? hiddenPlaylistsToggleBtn.left
            : (sortPlaylistsBtn.visible
                ? sortPlaylistsBtn.left
                : (newPlaylistBtn.visible ? newPlaylistBtn.left : parent.right))
          anchors.rightMargin: (hiddenPlaylistsToggleBtn.visible || sortPlaylistsBtn.visible || newPlaylistBtn.visible) ? Commons.Style.space(6) : 0
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          radius: popup.tRadius
          color: popup.tCustom
            ? popup.tSurface
            : (searchInput.activeFocus
                ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05))
          border.width: popup.tBorderWidth
          border.color: searchInput.activeFocus
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.75)
            : popup.tBorder

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.IBeamCursor
            onClicked: searchInput.forceActiveFocus()
          }

          Row {
            anchors.fill: parent
            anchors.leftMargin: Commons.Style.space(10)
            anchors.rightMargin: Commons.Style.space(6)
            spacing: Commons.Style.space(8)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: (searchInput.activeFocus || popup.searchActive || popup.searching)
                ? popup.tAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.55)
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.bodySmall
            }

            Item {
              width: Math.max(
                Commons.Style.space(60),
                parent.width - Commons.Style.space(22)
                  - (clearSearchBtn.visible ? clearSearchBtn.width + Commons.Style.space(6) : 0)
                  - (goSearchBtn.visible ? goSearchBtn.width + Commons.Style.space(6) : 0)
              )
              height: parent.height
              clip: true

              Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                visible: searchInput.text === ""
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: popup.activeTab === "podcast"
                  ? (popup.spotifySignedIn
                      ? popup.tr("search.placeholderPodcastAll", "Search Podcasts (Spotify, YouTube, RSS)…")
                      : popup.tr("search.placeholderPodcastYt", "Search Podcasts (YouTube & RSS)…"))
                  : popup.tr("search.placeholder", "Search %1…").arg(popup.providerLabel(popup.activeTab, popup.activeTab))
                color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.42)
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
              }

              TextInput {
                id: searchInput
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                color: popup.tText
                selectionColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.35)
                selectedTextColor: popup.tText
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.bodySmall
                selectByMouse: true
                maximumLength: 120
                onTextEdited: {
                  var q = String(text || "").trim()
                  if (q === "") {
                    popup.clearSearch()
                  } else if (q.length >= 2) {
                    searchDebounceTimer.restart()
                  } else {
                    searchDebounceTimer.stop()
                  }
                }
                onAccepted: {
                  popup.submitSearch(text)
                  card.forceActiveFocus()
                }
                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_F && (event.modifiers & Qt.AltModifier) && popup.showPodcastFilter) {
                    popup.cyclePodcastFilter()
                    event.accepted = true
                  }
                }
                Keys.onDownPressed: function(event) {
                  event.accepted = true
                  card.forceActiveFocus()
                  popup.kbIndex = 0
                  popup.clampKbIndex()
                }
                Keys.onEscapePressed: function(event) {
                  event.accepted = true
                  if (popup.contextMenuOpen) popup.closeContextMenu()
                  else if (popup.creatingPlaylist) popup.cancelCreatePlaylist()
                  else if (text !== "" || popup.searchActive) {
                    popup.clearSearch()
                    card.forceActiveFocus()
                  } else {
                    card.forceActiveFocus()
                  }
                }
              }
            }

            Rectangle {
              id: clearSearchBtn
              visible: searchInput.text !== "" || popup.searchActive
              width: visible ? Commons.Style.space(20) : 0
              height: Commons.Style.space(20)
              radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: clearSearchArea.containsMouse
                ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)
                : "transparent"

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F0156}"
                color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption
              }

              MouseArea {
                id: clearSearchArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: popup.showTip(clearSearchBtn, popup.tr("tooltip.clearSearch", "Clear search"))
                onExited: popup.hideTip(clearSearchBtn)
                onClicked: {
                  popup.hideTip(clearSearchBtn)
                  popup.clearSearch()
                  searchInput.forceActiveFocus()
                }
              }
            }

            Rectangle {
              id: goSearchBtn
              visible: searchInput.text.trim() !== ""
              width: visible ? Commons.Style.space(22) : 0
              height: Commons.Style.space(22)
              radius: (popup.tCustom ? popup.tRadius : Math.max(4, popup.tRadius - 2))
              anchors.verticalCenter: parent.verticalCenter
              color: goSearchArea.containsMouse
                ? Qt.lighter(popup.tAccent, 1.1)
                : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\u{F0349}"
                color: goSearchArea.containsMouse ? popup.tOnAccent : popup.tAccent
                font.family: popup.tFont
                font.pixelSize: Commons.Style.font.caption
              }

              MouseArea {
                id: goSearchArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: popup.showTip(goSearchBtn, popup.tr("tooltip.search", "Search"))
                onExited: popup.hideTip(goSearchBtn)
                onClicked: {
                  popup.hideTip(goSearchBtn)
                  popup.submitSearch(searchInput.text)
                }
              }
            }
          }
        }

        Rectangle {
          id: hiddenPlaylistsToggleBtn
          visible: popup.canHidePlaylists && popup.currentHiddenPlaylistsCount > 0
          anchors.right: sortPlaylistsBtn.visible
            ? sortPlaylistsBtn.left
            : (newPlaylistBtn.visible ? newPlaylistBtn.left : parent.right)
          anchors.rightMargin: (sortPlaylistsBtn.visible || newPlaylistBtn.visible) ? Commons.Style.space(6) : 0
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: visible ? Math.max(Commons.Style.space(52), hiddenPlToggleRow.implicitWidth + Commons.Style.space(22)) : 0
          radius: popup.tRadius
          color: popup.showHiddenPlaylists
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.24)
            : (hiddenPlToggleArea.containsMouse
                ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.16)
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06))
          border.width: 1
          border.color: (popup.showHiddenPlaylists || hiddenPlToggleArea.containsMouse)
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

          Row {
            id: hiddenPlToggleRow
            anchors.centerIn: parent
            spacing: Commons.Style.space(6)
            Text {
              textFormat: Text.PlainText
              text: popup.showHiddenPlaylists ? "\u{F0208}" : "\u{F0209}"
              color: popup.showHiddenPlaylists ? popup.tAccent : popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(popup.currentHiddenPlaylistsCount)
              color: popup.showHiddenPlaylists ? popup.tAccent : popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.caption
              font.bold: popup.showHiddenPlaylists
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          MouseArea {
            id: hiddenPlToggleArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: popup.showTip(
              hiddenPlaylistsToggleBtn,
              popup.showHiddenPlaylists
                ? popup.tr("tooltip.hideHiddenPlaylists", "Hide hidden playlists · Right-click to restore all")
                : popup.tr("tooltip.showHiddenPlaylists", "Show %1 hidden playlists · Right-click to restore all").arg(Commons.I18n.formatNumber(popup.currentHiddenPlaylistsCount))
            )
            onExited: popup.hideTip(hiddenPlaylistsToggleBtn)
            onClicked: function(mouse) {
              popup.hideTip(hiddenPlaylistsToggleBtn)
              if (mouse.button === Qt.RightButton) {
                popup.openContextMenu(hiddenPlaylistsToggleBtn, mouse.x, mouse.y, [
                  {
                    kind: "action",
                    icon: popup.showHiddenPlaylists ? "\u{F0209}" : "\u{F0208}",
                    label: popup.showHiddenPlaylists
                      ? popup.tr("menu.hideHiddenPlaylists", "Hide hidden playlists")
                      : popup.tr("menu.showHiddenPlaylists", "Show hidden playlists"),
                    danger: false,
                    action: "toggle-show-hidden-playlists",
                    payload: ({})
                  },
                  {
                    kind: "action",
                    icon: "\u{F0208}",
                    label: popup.tr("menu.unhideAll", "Unhide all (%1)").arg(Commons.I18n.formatNumber(popup.currentHiddenPlaylistsCount)),
                    danger: false,
                    action: "unhide-all-playlists",
                    payload: { provider: popup.activeTab }
                  }
                ])
              } else {
                popup.showHiddenPlaylists = !popup.showHiddenPlaylists
              }
            }
          }
        }

        Rectangle {
          id: sortPlaylistsBtn
          visible: popup.canSortPlaylists
          readonly property bool sortActive: popup.currentPlaylistSortMode !== "default"
          readonly property bool showSortLabel: !newPlaylistBtn.visible
          anchors.right: newPlaylistBtn.visible ? newPlaylistBtn.left : parent.right
          anchors.rightMargin: newPlaylistBtn.visible ? Commons.Style.space(6) : 0
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: visible ? (showSortLabel ? Math.max(Commons.Style.space(82), sortBtnRow.implicitWidth + Commons.Style.space(26)) : Commons.Style.space(48)) : 0
          radius: popup.tRadius
          color: sortActive
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
            : (sortPlArea.containsMouse
                ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.16)
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06))
          border.width: 1
          border.color: (sortActive || sortPlArea.containsMouse)
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

          Row {
            id: sortBtnRow
            anchors.centerIn: parent
            spacing: Commons.Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: popup.playlistSortIcon(popup.currentPlaylistSortMode)
              color: (sortPlaylistsBtn.sortActive || sortPlArea.containsMouse)
                ? popup.tAccent
                : popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.body
            }

            Text {
              visible: sortPlaylistsBtn.showSortLabel
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: popup.tr("action.sort", "Sort")
              color: (sortPlaylistsBtn.sortActive || sortPlArea.containsMouse)
                ? popup.tAccent
                : popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.bodySmall
              font.bold: sortPlaylistsBtn.sortActive
            }
          }

          MouseArea {
            id: sortPlArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: popup.showTip(
              sortPlaylistsBtn,
              (popup.activeTab === "podcast"
                ? popup.tr("tooltip.sortPodcasts", "Sort podcasts: %1 · Drag left icon to reorder")
                : popup.tr("tooltip.sortPlaylists", "Sort playlists: %1 · Drag left icon to reorder"))
                .arg(popup.playlistSortLabel(popup.currentPlaylistSortMode))
            )
            onExited: popup.hideTip(sortPlaylistsBtn)
            onClicked: {
              popup.hideTip(sortPlaylistsBtn)
              popup.openPlaylistSortMenu(sortPlaylistsBtn, 0, sortPlaylistsBtn.height + Commons.Style.space(4), popup.activeTab)
            }
          }
        }

        Rectangle {
          id: newPlaylistBtn
          visible: popup.canCreatePlaylist
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: visible ? Commons.Style.space(32) : 0
          radius: popup.tRadius
          color: popup.creatingPlaylist
            ? popup.tAccent
            : (newPlArea.containsMouse
                ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06))
          border.width: 1
          border.color: (popup.creatingPlaylist || newPlArea.containsMouse)
            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: popup.creatingPlaylist ? "\u{F0156}" : "\u{F0415}"
            color: popup.creatingPlaylist
              ? popup.tOnAccent
              : (newPlArea.containsMouse ? popup.tAccent : popup.tText)
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.bodySmall
          }

          MouseArea {
            id: newPlArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: popup.showTip(newPlaylistBtn, popup.creatingPlaylist ? popup.tr("tooltip.cancel", "Cancel") : popup.tr("tooltip.newPlaylist", "New playlist"))
            onExited: popup.hideTip(newPlaylistBtn)
            onClicked: {
              popup.hideTip(newPlaylistBtn)
              if (popup.creatingPlaylist) popup.cancelCreatePlaylist()
              else popup.startCreatePlaylist()
            }
          }
        }
      }

      // 3c-2. Inline Create Playlist Bar (Spotify & YouTube tabs)
      Rectangle {
        id: createPlaylistBar
        visible: popup.showCreateBar
        width: parent.width
        height: visible ? Commons.Style.space(30) : 0
        radius: popup.tRadius
        color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.08)
        border.width: 1
        border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.52)

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.IBeamCursor
          onClicked: newPlaylistInput.forceActiveFocus()
        }

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(10)
          anchors.rightMargin: Commons.Style.space(6)
          spacing: Commons.Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0CB8}"
            color: popup.tAccent
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.bodySmall
          }

          Item {
            width: Math.max(Commons.Style.space(60), parent.width - Commons.Style.space(22) - createPlSubmitBtn.width - Commons.Style.space(8))
            height: parent.height
            clip: true

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              visible: newPlaylistInput.text === ""
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: popup.tr("playlist.createPlaceholder", "New %1 playlist name…").arg(popup.providerLabel(popup.activeTab, popup.activeTab))
              color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.48)
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.bodySmall
            }

            TextInput {
              id: newPlaylistInput
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              color: popup.tText
              selectionColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.35)
              selectedTextColor: popup.tText
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.bodySmall
              selectByMouse: true
              maximumLength: 80
              onAccepted: popup.submitCreatePlaylist(text)
              Keys.onEscapePressed: function(event) {
                event.accepted = true
                popup.cancelCreatePlaylist()
              }
            }
          }

          Rectangle {
            id: createPlSubmitBtn
            readonly property bool canSubmit: newPlaylistInput.text.trim() !== ""
            width: createPlSubmitLabel.implicitWidth + Commons.Style.space(14)
            height: Commons.Style.space(22)
            radius: (popup.tCustom ? popup.tRadius : Math.max(4, popup.tRadius - 2))
            anchors.verticalCenter: parent.verticalCenter
            color: canSubmit
              ? (createPlSubmitArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent)
              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)

            Text {
              id: createPlSubmitLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: popup.tr("action.create", "Create")
              color: createPlSubmitBtn.canSubmit
                ? popup.tOnAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.42)
              font.family: popup.tFont
              font.pixelSize: Commons.Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: createPlSubmitArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: createPlSubmitBtn.canSubmit ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: if (createPlSubmitBtn.canSubmit) popup.submitCreatePlaylist(newPlaylistInput.text)
            }
          }
        }
      }

      // 3d. Podcast Search Source Filter Pills (when signed into Spotify on cliamp)
      Item {
        visible: popup.showPodcastFilter
        width: parent.width
        height: visible ? Commons.Style.space(26) : 0

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Commons.Style.space(6)

          Repeater {
            model: popup.spotifySignedIn
              ? [
                  { id: "all", label: popup.tr("filter.all", "All") },
                  { id: "spotify", label: popup.tr("tab.spotify", "Spotify") },
                  { id: "youtube", label: popup.tr("filter.youtube", "YouTube") },
                  { id: "podcast", label: popup.tr("filter.rss", "RSS") }
                ]
              : [
                  { id: "all", label: popup.tr("filter.all", "All") },
                  { id: "youtube", label: popup.tr("filter.youtube", "YouTube") },
                  { id: "podcast", label: popup.tr("filter.rss", "RSS") }
                ]

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: popup.podcastSearchFilter === modelData.id
              readonly property string pfIcon: modelData.id === "podcast"
                ? popup.sourceIcon("rss")
                : (modelData.id !== "all" ? popup.sourceIcon(modelData.id) : "")
              readonly property string pfColor: modelData.id === "podcast"
                ? popup.sourceBrandColor("rss")
                : (modelData.id !== "all" ? popup.sourceBrandColor(modelData.id) : "")
              width: popup.isTuiTheme ? (pfRow.implicitWidth + Commons.Style.space(8)) : (pfRow.implicitWidth + Commons.Style.space(18))
              height: popup.isTuiTheme ? Commons.Style.space(22) : Commons.Style.space(26)
              radius: popup.isTuiTheme ? 0 : (height / 2)
              color: popup.isTuiTheme
                ? "transparent"
                : (selected
                    ? popup.tAccent
                    : (pfHover.containsMouse
                        ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)))
              border.width: popup.isTuiTheme ? 0 : 1
              border.color: selected
                ? popup.tAccent
                : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

              Row {
                id: pfRow
                anchors.centerIn: parent
                spacing: Commons.Style.space(5)

                Text {
                  visible: !popup.isTuiTheme && pfIcon !== ""
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: pfIcon
                  color: selected
                    ? popup.tOnAccent
                    : (pfColor !== "" ? pfColor : popup.tText)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption + 2
                }

                Text {
                  id: pfLabel
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: popup.isTuiTheme
                    ? (selected ? ("[" + modelData.label + "]") : modelData.label)
                    : modelData.label
                  color: popup.isTuiTheme
                    ? (selected ? popup.tAccent : (pfHover.containsMouse ? popup.tText : popup.tTextMuted))
                    : (selected ? popup.tOnAccent : popup.tText)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                  font.bold: selected
                }
              }

              MouseArea {
                id: pfHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  popup.podcastSearchFilter = modelData.id
                  card.forceActiveFocus()
                }
              }
            }
          }
        }
      }

      // 4. Scrollable Song / Playlist / Artist / Album List
      Item {
        id: listContainer
        width: parent.width
        height: Math.max(popup.sc(68), Math.min(popup.listDesiredHeight, Math.max(popup.sc(68), mainCol.height - listContainer.y)))
        clip: false

        property bool dragActive: false
        property bool dragSettling: false
        property bool dragLifted: false
        property int dragSourceIdx: -1
        property int dragTargetIdx: -1
        property real dragPointerY: 0
        property real dragOffsetY: Commons.Style.space(23)
        property real dragDropY: 0
        property int pendingCommitFrom: -1
        property int pendingCommitTo: -1
        property string pendingCommitProvider: ""
        property string dragTitle: ""
        property string dragMeta: ""
        property string dragArtUrl: ""
        readonly property real rowPitch: popup.isTuiTheme ? Commons.Style.space(30) : Commons.Style.space(50)

        function updateDragTarget(pointerY) {
          if (dragSettling) return
          var clampedY = Math.max(0, Math.min(height, pointerY))
          dragPointerY = clampedY
          var count = listView.count
          if (count <= 0) return
          var ghostCenterContentY = listView.contentY + (clampedY - dragOffsetY) + Commons.Style.space(23)
          var idx = Math.floor(ghostCenterContentY / rowPitch)
          dragTargetIdx = Math.max(0, Math.min(count - 1, idx))
        }

        function endDrag(commit) {
          dragAutoScrollTimer.stop()
          if (!commit || !dragActive) {
            dropSettleTimer.stop()
            dragActive = false
            dragSettling = false
            dragLifted = false
            dragSourceIdx = -1
            dragTargetIdx = -1
            pendingCommitFrom = -1
            pendingCommitTo = -1
            pendingCommitProvider = ""
            return
          }
          var from = dragSourceIdx
          var to = dragTargetIdx
          dragDropY = Math.max(0, Math.min(height - Commons.Style.space(46), to * rowPitch - listView.contentY))
          pendingCommitFrom = from
          pendingCommitTo = to
          pendingCommitProvider = popup.activeTab
          dragSettling = true
          dragLifted = false
          dropSettleTimer.restart()
        }

        Timer {
          id: dropSettleTimer
          interval: Commons.Style.duration(160)
          repeat: false
          onTriggered: {
            var prov = listContainer.pendingCommitProvider
            var from = listContainer.pendingCommitFrom
            var to = listContainer.pendingCommitTo
            listContainer.dragActive = false
            listContainer.dragSettling = false
            listContainer.dragLifted = false
            listContainer.dragSourceIdx = -1
            listContainer.dragTargetIdx = -1
            listContainer.pendingCommitFrom = -1
            listContainer.pendingCommitTo = -1
            listContainer.pendingCommitProvider = ""
            if (from >= 0 && to >= 0 && from !== to && prov !== "") {
              popup.reorderPlaylist(prov, from, to)
            }
          }
        }

        Timer {
          id: dragAutoScrollTimer
          interval: 16
          repeat: true
          running: listContainer.dragActive && !listContainer.dragSettling
          onTriggered: {
            if (!listContainer.dragActive || listContainer.dragSettling) return
            var maxY = Math.max(0, listView.contentHeight - listView.height)
            if (maxY <= 0) return
            var edge = Commons.Style.space(36)
            var step = 0
            if (listContainer.dragPointerY < edge && listView.contentY > 0) {
              var ratioUp = (edge - listContainer.dragPointerY) / edge
              step = -(Commons.Style.space(4) + ratioUp * Commons.Style.space(10))
            } else if (listContainer.dragPointerY > listContainer.height - edge && listView.contentY < maxY) {
              var ratioDn = (listContainer.dragPointerY - (listContainer.height - edge)) / edge
              step = Commons.Style.space(4) + ratioDn * Commons.Style.space(10)
            }
            if (step !== 0) {
              listView.contentY = Math.max(0, Math.min(maxY, listView.contentY + step))
              listContainer.updateDragTarget(listContainer.dragPointerY)
            }
          }
        }

        Text {
          anchors.centerIn: parent
          width: parent.width - Commons.Style.space(24)
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          visible: !popup.showingSetupCard && listView.count === 0
          text: {
            if (popup.errorText !== "") return popup.errorText
            if (popup.searching) return popup.tr("status.searching", "Searching…")
            if (popup.loadingSnap || popup.loadingList) return popup.tr("status.loading", "Loading…")
            if (popup.searchActive && !popup.inDrillDown) return popup.tr("status.noResults", "No results for \"%1\"").arg(popup.searchQuery)
            if (popup.activeTab === "queue") return popup.tr("status.emptyQueue", "Queue is empty")
            if (popup.activeTab === "podcast" && !popup.inDrillDown) return popup.tr("status.emptyPodcasts", "No podcasts saved — search above to find and add shows or episodes")
            if (popup.currentRowKind === "artist") return popup.tr("status.emptyArtists", "No artists found")
            if (popup.currentRowKind === "album") return popup.tr("status.emptyAlbums", "No albums found")
            if (popup.currentRowKind === "track") return popup.tr("status.emptyTracks", "No tracks found")
            return popup.tr("status.emptyPlaylists", "No playlists found")
          }
          color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.6)
          font.family: popup.tFont
          font.pixelSize: Commons.Style.font.body
        }

        // Seamless Onboarding / Sign-In & Accounts Setup Panel
        Rectangle {
          id: setupCardPanel
          visible: popup.showingSetupCard
          anchors.fill: parent
          radius: popup.tCustom ? popup.tRadius : (Commons.Style.cornerRadius + 2)
          color: popup.tCustom
            ? popup.tSurface
            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.045)
          border.width: popup.tBorderWidth
          border.color: popup.tCustom
            ? popup.tBorder
            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
          clip: true

          Flickable {
            anchors.fill: parent
            anchors.margins: Commons.Style.space(14)
            contentWidth: width
            contentHeight: setupCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
              id: setupCol
              width: parent.width
              spacing: Commons.Style.space(10)

              // Header: Service brand badge + Title + Back pill (when manually opened)
              Row {
                width: parent.width
                spacing: Commons.Style.space(10)

                Rectangle {
                  width: Commons.Style.space(34)
                  height: Commons.Style.space(34)
                  radius: Commons.Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)
                  border.width: 1
                  border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: popup.activeSetupService === "settings"
                      ? "\u{F0493}"
                      : (popup.activeSetupService === "shortcuts"
                          ? "\u{F030C}"
                          : (popup.activeSetupService === "agent"
                              ? "\u{F06A9}"
                              : (popup.activeSetupService === "accounts"
                                  ? "\u{F0004}"
                                  : (popup.sourceIcon(popup.activeSetupService) || "\u{F0004}"))))
                    color: (popup.activeSetupService === "settings" || popup.activeSetupService === "shortcuts" || popup.activeSetupService === "accounts" || popup.activeSetupService === "agent")
                      ? popup.tAccent
                      : (popup.sourceBrandColor(popup.activeSetupService) || popup.tAccent)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.subtitle + 2
                  }
                }

                Column {
                  width: Math.max(
                    Commons.Style.space(100),
                    parent.width - Commons.Style.space(44) - (setupBackBtn.visible ? setupBackBtn.width + Commons.Style.space(10) : 0)
                  )
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Commons.Style.space(2)

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: {
                      if (popup.activeSetupService === "settings") return popup.tr("settings.title", "Cliamp Settings")
                      if (popup.activeSetupService === "shortcuts") return popup.tr("shortcuts.title", "Keyboard Controls")
                      if (popup.activeSetupService === "agent") return popup.tr("setup.agentTitle", "Agent-Assisted Setup")
                      if (popup.activeSetupService === "accounts") return popup.tr("setup.accountsTitle", "Accounts & Services")
                      if (popup.activeSetupService === "spotify") return popup.tr("setup.spotifyTitle", "Connect Spotify")
                      if (popup.activeSetupService === "ytmusic") return popup.tr("setup.ytmusicTitle", "Connect YouTube Music")
                      if (popup.activeSetupService === "navidrome") return popup.tr("setup.navidromeTitle", "Connect Navidrome")
                      return popup.tr("setup.accountsTitle", "Accounts & Services")
                    }
                    color: popup.tText
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.body + 1
                    font.bold: true
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    text: {
                      if (popup.activeSetupService === "settings") return popup.tr("settings.sub", "Customize the quickbar and popup for this machine (saved automatically).")
                      if (popup.activeSetupService === "shortcuts") return popup.tr("shortcuts.sub", "Navigate and control Cliamp right from the keyboard.")
                      if (popup.activeSetupService === "agent") return popup.tr("setup.agentSub", "Let your AI coding agent guide you through connecting Spotify & YouTube Music on a fresh install.")
                      if (popup.activeSetupService === "accounts") return popup.tr("setup.accountsSub", "Sign into your music services to browse playlists, search, and play.")
                      if (popup.activeSetupService === "spotify") return popup.tr("setup.spotifySub", "Sign in with Spotify to browse playlists, search artists & podcasts, and play.")
                      if (popup.activeSetupService === "ytmusic") return popup.tr("setup.ytmusicSub", "Use your browser's YouTube Music login — no API keys needed.")
                      if (popup.activeSetupService === "navidrome") return popup.tr("setup.navidromeSub", "Enter your Navidrome / Subsonic server details to connect.")
                      return ""
                    }
                    color: popup.tTextMuted
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.caption
                  }
                }

                Rectangle {
                  id: setupBackBtn
                  visible: popup.setupPanelMode !== ""
                  width: visible ? setupBackRow.implicitWidth + Commons.Style.space(16) : 0
                  height: Commons.Style.space(26)
                  radius: popup.tRadius
                  anchors.verticalCenter: parent.verticalCenter
                  color: setupBackArea.containsMouse
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.18)
                    : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06))
                  border.width: popup.tBorderWidth
                  border.color: setupBackArea.containsMouse
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                    : popup.tBorder

                  Row {
                    id: setupBackRow
                    anchors.centerIn: parent
                    spacing: Commons.Style.space(4)
                    Text {
                      textFormat: Text.PlainText
                      text: "\u{F004D}"
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                      textFormat: Text.PlainText
                      text: popup.tr("action.back", "Back")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  MouseArea {
                    id: setupBackArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: popup.closeServiceSetup()
                  }
                }
              }

              // Inline error banner (e.g. invalid Navidrome URL or password)
              Rectangle {
                visible: popup.errorText !== ""
                width: parent.width
                height: visible ? setupErrLabel.implicitHeight + Commons.Style.space(10) : 0
                radius: popup.tRadius
                color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
                border.width: 1
                border.color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.45)

                Text {
                  id: setupErrLabel
                  anchors.fill: parent
                  anchors.margins: Commons.Style.space(5)
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: popup.errorText
                  color: Commons.Color.urgent
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                }
              }

              // --- VIEW 1: Unified Accounts Overview ---
              Column {
                visible: popup.activeSetupService === "accounts"
                width: parent.width
                spacing: Commons.Style.space(6)

                Repeater {
                  model: [
                    { id: "spotify", label: popup.tr("tab.spotify", "Spotify") },
                    { id: "ytmusic", label: popup.tr("tab.ytmusic", "YT Music") },
                    { id: "navidrome", label: popup.tr("tab.navidrome", "Navidrome") }
                  ]

                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool isConn: popup.isServiceConnected(modelData.id)
                    width: parent.width
                    height: Commons.Style.space(44)
                    radius: popup.tRadius
                    color: acctRowArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.04)
                    border.width: 1
                    border.color: acctRowArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.45)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.10)

                    MouseArea {
                      id: acctRowArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openServiceSetup(modelData.id)
                    }

                    Row {
                      anchors.fill: parent
                      anchors.leftMargin: Commons.Style.space(12)
                      anchors.rightMargin: Commons.Style.space(10)
                      spacing: Commons.Style.space(10)

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: popup.sourceIcon(modelData.id)
                        color: popup.sourceBrandColor(modelData.id) || popup.tAccent
                        font.family: popup.tFont
                        font.pixelSize: Commons.Style.font.subtitle + 1
                      }

                      Column {
                        width: Math.max(Commons.Style.space(80), parent.width - Commons.Style.space(120))
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0

                        Text {
                          width: parent.width
                          textFormat: Text.PlainText
                          elide: Text.ElideRight
                          text: modelData.label
                          color: popup.tText
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.body
                          font.bold: true
                        }
                        Text {
                          width: parent.width
                          textFormat: Text.PlainText
                          elide: Text.ElideRight
                          text: popup.serviceDetail(modelData.id) || (isConn ? popup.tr("setup.connected", "Connected") : popup.tr("setup.notConnected", "Not connected"))
                          color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.56)
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption
                        }
                      }

                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: acctStatusLabel.implicitWidth + Commons.Style.space(18)
                        height: Commons.Style.space(24)
                        radius: height / 2
                        color: isConn
                          ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.18)
                          : popup.tAccent
                        border.width: isConn ? 1 : 0
                        border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.50)

                        Text {
                          id: acctStatusLabel
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: isConn ? popup.tr("setup.configure", "Manage") : popup.tr("setup.connectBtn", "Connect")
                          color: isConn ? popup.tAccent : popup.tOnAccent
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption
                          font.bold: true
                        }
                      }
                    }
                  }
                }

                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)
                  topPadding: Commons.Style.space(4)

                  Rectangle {
                    width: acctAgentLbl.implicitWidth + Commons.Style.space(22)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: acctAgentArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent

                    Text {
                      id: acctAgentLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tOnAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      font.bold: true
                    }
                    MouseArea {
                      id: acctAgentArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openAgentSetup("all")
                    }
                  }

                  Rectangle {
                    width: fullSetupLbl.implicitWidth + Commons.Style.space(20)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: fullSetupArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07)
                    border.width: 1
                    border.color: fullSetupArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                    Text {
                      id: fullSetupLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018D}  " + popup.tr("setup.cliampSetup", "Full Cliamp Setup")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: fullSetupArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("setup", "Cliamp")
                    }
                  }

                  Rectangle {
                    width: refAcctsLbl.implicitWidth + Commons.Style.space(20)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: refAcctsArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07)
                    border.width: 1
                    border.color: refAcctsArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                    Text {
                      id: refAcctsLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0450}  " + popup.tr("setup.refreshStatus", "Refresh status")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: refAcctsArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.refreshServicesAndReload()
                    }
                  }
                }
              }

              // --- VIEW 2: Spotify Guided Sign-In ---
              Column {
                visible: popup.activeSetupService === "spotify"
                width: parent.width
                spacing: Commons.Style.space(10)

                Text {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: popup.isServiceConnected("spotify")
                    ? popup.tr("setup.spotifyConnectedInfo", "Connected (%1). Re-run setup or reset credentials to switch Spotify accounts.").arg(popup.serviceDetail("spotify"))
                    : popup.tr("setup.spotifySteps", "Click below to launch Cliamp's guided Spotify login in a terminal window. Once signed in, click \"I'm Done — Refresh\".")
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.bodySmall
                }

                Row {
                  spacing: Commons.Style.space(8)

                  Rectangle {
                    width: spSignLbl.implicitWidth + Commons.Style.space(24)
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: spSignArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent

                    Text {
                      id: spSignLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F04C7}  " + popup.tr("setup.signInSpotify", "Sign in with Spotify")
                      color: popup.tOnAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      font.bold: true
                    }
                    MouseArea {
                      id: spSignArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("spotify", "Spotify")
                    }
                  }

                  Rectangle {
                    width: spDoneLbl.implicitWidth + Commons.Style.space(20)
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: spDoneArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07)
                    border.width: 1
                    border.color: spDoneArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)

                    Text {
                      id: spDoneLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0450}  " + popup.tr("setup.doneRefresh", "I'm Done — Refresh")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                    }
                    MouseArea {
                      id: spDoneArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.refreshServicesAndReload()
                    }
                  }
                }

                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)

                  Rectangle {
                    width: spAgentLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: spAgentArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.26)
                      : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.15)
                    border.width: 1
                    border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)

                    Text {
                      id: spAgentLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      font.bold: true
                    }
                    MouseArea {
                      id: spAgentArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openAgentSetup("spotify")
                    }
                  }

                  Rectangle {
                    width: spCopyLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: spCopyArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: spCopyLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018F}  " + popup.tr("setup.copyPrompt", "Copy Prompt")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: spCopyArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.copyAgentPrompt("spotify")
                    }
                  }

                  Rectangle {
                    width: spPairLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: spPairArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: spPairLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: popup.tr("setup.spotifyPair", "Pair via Spotify Connect")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: spPairArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("spotify-pair", "Spotify Connect")
                    }
                  }

                  Rectangle {
                    width: spResetLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: spResetArea.containsMouse
                      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: spResetArea.containsMouse
                      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: spResetLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: popup.tr("setup.spotifyReset", "Reset Login")
                      color: spResetArea.containsMouse ? Commons.Color.urgent : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.80)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: spResetArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("spotify-reset", "Spotify Reset")
                    }
                  }
                }
              }

              // --- VIEW 3: YouTube Music 1-Click Browser Connect ---
              Column {
                visible: popup.activeSetupService === "ytmusic"
                width: parent.width
                spacing: Commons.Style.space(9)

                Row {
                  spacing: Commons.Style.space(8)

                  Rectangle {
                    width: ytOpenLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(30)
                    radius: popup.tRadius
                    color: ytOpenArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)
                    border.width: 1
                    border.color: ytOpenArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                    Text {
                      id: ytOpenLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F05C3}  " + popup.tr("setup.openYtMusicWeb", "1. Open music.youtube.com")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: ytOpenArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openServiceLoginPage("ytmusic")
                    }
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: popup.tr("setup.ytSignInHint", "(sign in if needed)")
                    color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.50)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.caption
                  }
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: popup.tr("setup.ytPickBrowser", "2. Connect using your browser's session:")
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.72)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                }

                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)

                  Repeater {
                    model: popup.installedBrowsers && popup.installedBrowsers.length > 0
                      ? popup.installedBrowsers
                      : [
                          { id: "chromium", label: "Chromium", cookiesFrom: "chromium+gnomekeyring", isDefault: true },
                          { id: "brave", label: "Brave", cookiesFrom: "brave+gnomekeyring", isDefault: false },
                          { id: "firefox", label: "Firefox", cookiesFrom: "firefox", isDefault: false }
                        ]

                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool primary: !!modelData.isDefault
                      width: brLbl.implicitWidth + Commons.Style.space(22)
                      height: Commons.Style.space(32)
                      radius: popup.tRadius
                      opacity: popup.connectingService ? 0.6 : 1.0
                      color: primary
                        ? (brArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent)
                        : (brArea.containsMouse
                            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
                            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07))
                      border.width: primary ? 0 : 1
                      border.color: brArea.containsMouse
                        ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.60)
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)

                      Text {
                        id: brLbl
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: primary
                          ? popup.tr("setup.useBrowserDefault", "Use %1").arg(modelData.label)
                          : modelData.label
                        color: primary ? popup.tOnAccent : popup.tText
                        font.family: popup.tFont
                        font.pixelSize: Commons.Style.font.bodySmall
                        font.bold: primary
                      }
                      MouseArea {
                        id: brArea
                        anchors.fill: parent
                        enabled: !popup.connectingService
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popup.connectYtMusicBrowser(modelData.cookiesFrom, modelData.label)
                      }
                    }
                  }
                }

                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)
                  topPadding: Commons.Style.space(2)

                  Rectangle {
                    width: ytAgentLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: ytAgentArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.26)
                      : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.15)
                    border.width: 1
                    border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)

                    Text {
                      id: ytAgentLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      font.bold: true
                    }
                    MouseArea {
                      id: ytAgentArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openAgentSetup("ytmusic")
                    }
                  }

                  Rectangle {
                    width: ytCopyLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: ytCopyArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: ytCopyLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018F}  " + popup.tr("setup.copyPrompt", "Copy Prompt")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: ytCopyArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.copyAgentPrompt("ytmusic")
                    }
                  }

                  Rectangle {
                    width: ytCliLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: ytCliArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: ytCliLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018D}  " + popup.tr("setup.cliWizard", "CLI Setup Wizard")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: ytCliArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("ytmusic", "YouTube Music")
                    }
                  }

                  Rectangle {
                    width: ytRefLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: ytRefArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: ytRefLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0450}  " + popup.tr("setup.refreshStatus", "Refresh status")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: ytRefArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.refreshServicesAndReload()
                    }
                  }
                }
              }

              // --- VIEW 4: Navidrome Inline Login Form ---
              Column {
                visible: popup.activeSetupService === "navidrome"
                width: parent.width
                spacing: Commons.Style.space(8)

                Rectangle {
                  width: parent.width
                  height: Commons.Style.space(32)
                  radius: popup.tRadius
                  color: navUrlInput.activeFocus
                    ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                  border.width: 1
                  border.color: navUrlInput.activeFocus
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Commons.Style.space(10)
                    visible: navUrlInput.text === ""
                    textFormat: Text.PlainText
                    text: popup.tr("setup.navUrlPlaceholder", "Server URL (e.g. http://192.168.1.10:4533)")
                    color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.42)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                  }
                  TextInput {
                    id: navUrlInput
                    anchors.fill: parent
                    anchors.leftMargin: Commons.Style.space(10)
                    anchors.rightMargin: Commons.Style.space(10)
                    verticalAlignment: TextInput.AlignVCenter
                    color: popup.tText
                    selectionColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.35)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                    selectByMouse: true
                    maximumLength: 200
                    onAccepted: navUserInput.forceActiveFocus()
                    Keys.onTabPressed: navUserInput.forceActiveFocus()
                  }
                }

                Row {
                  width: parent.width
                  spacing: Commons.Style.space(8)

                  Rectangle {
                    width: (parent.width - Commons.Style.space(8)) / 2
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: navUserInput.activeFocus
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: navUserInput.activeFocus
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.left: parent.left
                      anchors.leftMargin: Commons.Style.space(10)
                      visible: navUserInput.text === ""
                      textFormat: Text.PlainText
                      text: popup.tr("setup.navUserPlaceholder", "Username")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.42)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                    }
                    TextInput {
                      id: navUserInput
                      anchors.fill: parent
                      anchors.leftMargin: Commons.Style.space(10)
                      anchors.rightMargin: Commons.Style.space(10)
                      verticalAlignment: TextInput.AlignVCenter
                      color: popup.tText
                      selectionColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.35)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      selectByMouse: true
                      maximumLength: 80
                      onAccepted: navPassInput.forceActiveFocus()
                      Keys.onTabPressed: navPassInput.forceActiveFocus()
                    }
                  }

                  Rectangle {
                    width: (parent.width - Commons.Style.space(8)) / 2
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: navPassInput.activeFocus
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: navPassInput.activeFocus
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.left: parent.left
                      anchors.leftMargin: Commons.Style.space(10)
                      visible: navPassInput.text === ""
                      textFormat: Text.PlainText
                      text: popup.tr("setup.navPassPlaceholder", "Password")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.42)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                    }
                    TextInput {
                      id: navPassInput
                      anchors.fill: parent
                      anchors.leftMargin: Commons.Style.space(10)
                      anchors.rightMargin: Commons.Style.space(10)
                      verticalAlignment: TextInput.AlignVCenter
                      echoMode: TextInput.Password
                      color: popup.tText
                      selectionColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.35)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      selectByMouse: true
                      maximumLength: 160
                      onAccepted: popup.connectNavidromeAccount(navUrlInput.text, navUserInput.text, navPassInput.text)
                    }
                  }
                }

                Row {
                  spacing: Commons.Style.space(8)
                  topPadding: Commons.Style.space(2)

                  Rectangle {
                    width: navConnLbl.implicitWidth + Commons.Style.space(24)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    opacity: popup.connectingService ? 0.6 : 1.0
                    color: navConnArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent

                    Text {
                      id: navConnLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: popup.connectingService
                        ? popup.tr("setup.connecting", "Connecting…")
                        : popup.tr("setup.testConnect", "Test & Connect")
                      color: popup.tOnAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      font.bold: true
                    }
                    MouseArea {
                      id: navConnArea
                      anchors.fill: parent
                      enabled: !popup.connectingService
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.connectNavidromeAccount(navUrlInput.text, navUserInput.text, navPassInput.text)
                    }
                  }

                  Rectangle {
                    width: navAgentLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: navAgentArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.26)
                      : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.15)
                    border.width: 1
                    border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)

                    Text {
                      id: navAgentLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      font.bold: true
                    }
                    MouseArea {
                      id: navAgentArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openAgentSetup("navidrome")
                    }
                  }

                  Rectangle {
                    width: navCliLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(32)
                    radius: popup.tRadius
                    color: navCliArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: navCliLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018D}  " + popup.tr("setup.cliWizard", "CLI Setup Wizard")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: navCliArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchSetupWizard("navidrome", "Navidrome")
                    }
                  }
                }
              }

              // --- VIEW 5: Agent-Assisted Setup (Spotify & YouTube Music Prompts + Launcher) ---
              Column {
                visible: popup.activeSetupService === "agent"
                width: parent.width
                spacing: Commons.Style.space(8)

                // Service prompt selector pills
                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(6)

                  Repeater {
                    model: [
                      { id: "all", label: popup.tr("setup.promptAll", "Spotify + YouTube"), icon: "\u{F06A9}", color: "" },
                      { id: "spotify", label: popup.tr("tab.spotify", "Spotify"), icon: popup.sourceIcon("spotify"), color: popup.sourceBrandColor("spotify") },
                      { id: "ytmusic", label: popup.tr("tab.ytmusic", "YT Music"), icon: popup.sourceIcon("ytmusic"), color: popup.sourceBrandColor("ytmusic") },
                      { id: "navidrome", label: popup.tr("tab.navidrome", "Navidrome"), icon: popup.sourceIcon("navidrome"), color: popup.sourceBrandColor("navidrome") }
                    ]

                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool selected: popup.agentPromptTarget === modelData.id
                      width: agSvcRow.implicitWidth + Commons.Style.space(16)
                      height: Commons.Style.space(26)
                      radius: height / 2
                      color: selected
                        ? popup.tAccent
                        : (agSvcArea.containsMouse
                            ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                            : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05))
                      border.width: 1
                      border.color: selected
                        ? popup.tAccent
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.15)

                      Row {
                        id: agSvcRow
                        anchors.centerIn: parent
                        spacing: Commons.Style.space(5)
                        Text {
                          visible: modelData.icon !== ""
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: modelData.icon
                          color: selected ? popup.tOnAccent : (modelData.color !== "" ? modelData.color : popup.tAccent)
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption + 1
                        }
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: modelData.label
                          color: selected ? popup.tOnAccent : popup.tText
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption
                          font.bold: selected
                        }
                      }

                      MouseArea {
                        id: agSvcArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popup.agentPromptTarget = modelData.id
                      }
                    }
                  }
                }

                // Detected AI coding agents selector
                Row {
                  visible: popup.installedAgents && popup.installedAgents.length > 0
                  width: parent.width
                  spacing: Commons.Style.space(6)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: popup.tr("setup.agentLabel", "Agent:")
                    color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.58)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.caption
                  }

                  Flow {
                    width: Math.max(Commons.Style.space(100), parent.width - Commons.Style.space(48))
                    spacing: Commons.Style.space(6)

                    Repeater {
                      model: popup.installedAgents || []
                      delegate: Rectangle {
                        required property var modelData
                        readonly property bool chosen: popup.selectedAgentId === String(modelData.id)
                        width: agPickLbl.implicitWidth + Commons.Style.space(14)
                        height: Commons.Style.space(22)
                        radius: popup.tRadius
                        color: chosen
                          ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.24)
                          : (agPickArea.containsMouse
                              ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12)
                              : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05))
                        border.width: 1
                        border.color: chosen
                          ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                          : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                        Text {
                          id: agPickLbl
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: String(modelData.label || modelData.id)
                          color: chosen ? popup.tAccent : popup.tText
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption - 1
                          font.bold: chosen
                        }
                        MouseArea {
                          id: agPickArea
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: popup.selectedAgentId = String(modelData.id)
                        }
                      }
                    }
                  }
                }

                // Scrollable prompt preview box
                Rectangle {
                  width: parent.width
                  height: Commons.Style.space(126)
                  radius: popup.tRadius
                  color: Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.55)
                  border.width: 1
                  border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                  clip: true

                  Flickable {
                    anchors.fill: parent
                    anchors.margins: Commons.Style.space(8)
                    contentWidth: width
                    contentHeight: promptPreviewText.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    Text {
                      id: promptPreviewText
                      width: parent.width
                      wrapMode: Text.WordWrap
                      textFormat: Text.PlainText
                      text: popup.currentAgentPromptText
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.78)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption - 1
                    }
                  }
                }

                // Launch / Copy / Refresh action row
                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)

                  Rectangle {
                    width: agRunLbl.implicitWidth + Commons.Style.space(22)
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: agRunArea.containsMouse ? Qt.lighter(popup.tAccent, 1.1) : popup.tAccent

                    Text {
                      id: agRunLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tOnAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      font.bold: true
                    }
                    MouseArea {
                      id: agRunArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.launchAgentSetup(popup.agentPromptTarget, popup.selectedAgentId)
                    }
                  }

                  Rectangle {
                    width: agCopyLbl.implicitWidth + Commons.Style.space(18)
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: agCopyArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.20)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07)
                    border.width: 1
                    border.color: agCopyArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.16)

                    Text {
                      id: agCopyLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F018F}  " + popup.tr("setup.copyPrompt", "Copy Prompt")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                    }
                    MouseArea {
                      id: agCopyArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.copyAgentPrompt(popup.agentPromptTarget)
                    }
                  }

                  Rectangle {
                    width: agRefLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: agRefArea.containsMouse
                      ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: agRefLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0450}  " + popup.tr("setup.refreshStatus", "Refresh status")
                      color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.85)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: agRefArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.refreshServicesAndReload()
                    }
                  }
                }
              }

              // --- VIEW 6: Lightweight Per-Machine Settings ---
              Column {
                visible: popup.activeSetupService === "settings"
                width: parent.width
                spacing: Commons.Style.space(8)

                // Theme switcher (always visible at the top of Settings)
                Column {
                  width: parent.width
                  spacing: Commons.Style.space(4)

                  Text {
                    textFormat: Text.PlainText
                    text: popup.tr("settings.theme", "Theme")
                    color: popup.tTextMuted
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.caption
                  }

                  Flow {
                    width: parent.width
                    spacing: Commons.Style.space(6)

                    Repeater {
                      model: [
                        { id: "default", label: popup.tr("theme.default", "Default") },
                        { id: "tui", label: popup.tr("theme.tui", "TUI") }
                      ]

                      delegate: Rectangle {
                        required property var modelData
                        readonly property bool chosen: popup.resolvedThemeId === modelData.id
                        width: themeOptLbl.implicitWidth + Commons.Style.space(18)
                        height: Commons.Style.space(26)
                        radius: popup.tRadius
                        color: chosen
                          ? popup.tAccent
                          : (themeOptArea.containsMouse
                              ? (popup.tCustom ? Qt.lighter(popup.tBg, 1.28) : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12))
                              : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)))
                        border.width: popup.tBorderWidth
                        border.color: chosen ? popup.tAccent : popup.tBorder

                        Text {
                          id: themeOptLbl
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: modelData.label
                          color: chosen ? popup.tOnAccent : popup.tText
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption
                          font.bold: chosen
                        }

                        MouseArea {
                          id: themeOptArea
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: popup.updateUiPref("theme", modelData.id)
                        }
                      }
                    }
                  }
                }

                // Quickbar & popup toggles
                Repeater {
                  model: [
                    { key: "showBarArt", label: popup.tr("settings.showBarArt", "Album art in quickbar"), checked: popup.showBarArtPref },
                    { key: "showBarVisualizer", label: popup.tr("settings.showBarVisualizer", "Audio visualizer in quickbar"), checked: popup.showBarVisualizerPref },
                    { key: "showPopupVisualizer", label: popup.tr("settings.showPopupVisualizer", "Visualizer effect in popup"), checked: popup.showPopupVisualizerPref },
                    { key: "scrollBarTitle", label: popup.tr("settings.scrollBarTitle", "Scroll long track titles"), checked: popup.scrollBarTitlePref },
                    { key: "hotkeyEnabled", label: popup.tr("settings.hotkeyToggle", "Global keyboard shortcut"), checked: popup.hotkeyEnabledPref }
                  ]

                  delegate: Rectangle {
                    required property var modelData
                    width: parent.width
                    height: Commons.Style.space(34)
                    radius: popup.tRadius
                    color: togRowArea.containsMouse
                      ? (popup.tCustom ? Qt.lighter(popup.tBg, 1.25) : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08))
                      : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.035))
                    border.width: popup.tBorderWidth
                    border.color: popup.tBorder

                    MouseArea {
                      id: togRowArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.updateUiPref(modelData.key, !modelData.checked)
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.left: parent.left
                      anchors.leftMargin: Commons.Style.space(10)
                      anchors.right: togSwitch.left
                      anchors.rightMargin: Commons.Style.space(8)
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: modelData.label
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                    }

                    Rectangle {
                      id: togSwitch
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.right: parent.right
                      anchors.rightMargin: Commons.Style.space(10)
                      width: Commons.Style.space(34)
                      height: Commons.Style.space(18)
                      radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (height / 2)
                      color: modelData.checked
                        ? popup.tAccent
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.22)
                      Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }

                      Rectangle {
                        width: parent.height - Commons.Style.space(4)
                        height: width
                        radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        x: modelData.checked ? (parent.width - width - Commons.Style.space(2)) : Commons.Style.space(2)
                        color: modelData.checked ? popup.tOnAccent : popup.tText
                        Behavior on x { NumberAnimation { duration: Commons.Style.duration(120); easing.type: Easing.OutCubic } }
                      }
                    }
                  }
                }

                // Customizable global shortcut recorder row
                Rectangle {
                  width: parent.width
                  height: Commons.Style.space(34)
                  radius: popup.tRadius
                  opacity: (popup.hotkeyEnabledPref || popup.recordingHotkey) ? 1.0 : 0.62
                  color: popup.recordingHotkey
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.14)
                    : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.035))
                  border.width: popup.tBorderWidth
                  border.color: popup.recordingHotkey ? popup.tAccent : popup.tBorder

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: Commons.Style.space(10)
                    anchors.right: hotkeyActionRow.left
                    anchors.rightMargin: Commons.Style.space(8)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: popup.tr("settings.hotkeyLabel", "Open popup shortcut")
                    color: popup.tText
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                  }

                  Row {
                    id: hotkeyActionRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: Commons.Style.space(8)
                    spacing: Commons.Style.space(6)

                    Rectangle {
                      id: hotkeyBindBtn
                      width: hotkeyBindLbl.implicitWidth + Commons.Style.space(14)
                      height: Commons.Style.space(22)
                      radius: popup.tCustom ? 0 : Math.max(3, popup.tRadius - 3)
                      color: popup.recordingHotkey
                        ? popup.tAccent
                        : (hotkeyBindArea.containsMouse
                            ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.24)
                            : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.14))
                      border.width: 1
                      border.color: popup.recordingHotkey
                        ? popup.tAccent
                        : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.45)

                      Text {
                        id: hotkeyBindLbl
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: popup.recordingHotkey
                          ? popup.tr("settings.hotkeyRecord", "Press shortcut… (Esc cancels)")
                          : popup.hotkeyComboPref
                        color: popup.recordingHotkey ? popup.tOnAccent : popup.tAccent
                        font.family: popup.tFont
                        font.pixelSize: Commons.Style.font.caption - 1
                        font.bold: true
                      }

                      MouseArea {
                        id: hotkeyBindArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          popup.recordingHotkey = !popup.recordingHotkey
                          if (popup.recordingHotkey) card.forceActiveFocus()
                        }
                      }
                    }

                    Rectangle {
                      visible: !popup.recordingHotkey && popup.hotkeyComboPref !== "SUPER + SHIFT + M"
                      width: visible ? (hotkeyResetLbl.implicitWidth + Commons.Style.space(10)) : 0
                      height: Commons.Style.space(22)
                      radius: popup.tCustom ? 0 : Math.max(3, popup.tRadius - 3)
                      color: hotkeyResetArea.containsMouse
                        ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)
                      border.width: 1
                      border.color: popup.tBorder

                      Text {
                        id: hotkeyResetLbl
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: popup.tr("settings.hotkeyReset", "Reset")
                        color: popup.tTextMuted
                        font.family: popup.tFont
                        font.pixelSize: Commons.Style.font.caption - 1
                      }

                      MouseArea {
                        id: hotkeyResetArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popup.updateUiPref("hotkey", "SUPER + SHIFT + M")
                      }
                    }
                  }
                }

                // Segmented pickers: Bar track width, Popup scale, Player tab style
                Repeater {
                  model: [
                    {
                      key: "barWidthPreset",
                      label: popup.tr("settings.barWidth", "Bar track width"),
                      current: popup.barWidthPresetPref,
                      options: [
                        { id: "auto", label: popup.tr("scale.auto", "Auto") },
                        { id: "compact", label: popup.tr("scale.compact", "Compact") },
                        { id: "medium", label: popup.tr("settings.widthMedium", "Medium") },
                        { id: "wide", label: popup.tr("settings.widthWide", "Wide") }
                      ]
                    },
                    {
                      key: "popupScale",
                      label: popup.tr("menu.popupScaleHeader", "Popup window scale"),
                      current: String(popup.popupScale || "auto").toLowerCase(),
                      options: [
                        { id: "auto", label: popup.tr("scale.auto", "Auto") },
                        { id: "compact", label: popup.tr("scale.compact", "Compact") },
                        { id: "normal", label: popup.tr("scale.normal", "Normal") },
                        { id: "large", label: popup.tr("scale.large", "Large") }
                      ]
                    },
                    {
                      key: "tabStyle",
                      label: popup.tr("settings.tabStyle", "Player tab style"),
                      current: popup.tabStyle,
                      options: [
                        { id: "icons", label: popup.tr("settings.tabsIcons", "Icons") },
                        { id: "labels", label: popup.tr("settings.tabsLabels", "Icons + Names") }
                      ]
                    }
                  ]

                  delegate: Column {
                    id: segGroup
                    required property var modelData
                    width: parent.width
                    spacing: Commons.Style.space(4)

                    Text {
                      textFormat: Text.PlainText
                      text: segGroup.modelData.label
                      color: popup.tTextMuted
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }

                    Flow {
                      width: parent.width
                      spacing: Commons.Style.space(6)

                      Repeater {
                        model: segGroup.modelData.options
                        delegate: Rectangle {
                          required property var modelData
                          readonly property bool chosen: segGroup.modelData.current === modelData.id
                          width: optLbl.implicitWidth + Commons.Style.space(18)
                          height: Commons.Style.space(26)
                          radius: popup.tRadius
                          color: chosen
                            ? popup.tAccent
                            : (optArea.containsMouse
                                ? (popup.tCustom ? Qt.lighter(popup.tBg, 1.28) : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.12))
                                : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)))
                          border.width: popup.tBorderWidth
                          border.color: chosen ? popup.tAccent : popup.tBorder

                          Text {
                            id: optLbl
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: modelData.label
                            color: chosen ? popup.tOnAccent : popup.tText
                            font.family: popup.tFont
                            font.pixelSize: Commons.Style.font.caption
                            font.bold: chosen
                          }

                          MouseArea {
                            id: optArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: popup.updateUiPref(segGroup.modelData.key, modelData.id)
                          }
                        }
                      }
                    }
                  }
                }

                // Footer actions: Keyboard Controls, Accounts, Agent Setup & Clear Cache
                Flow {
                  width: parent.width
                  spacing: Commons.Style.space(8)
                  topPadding: Commons.Style.space(4)

                  Rectangle {
                    width: setKeysLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: setKeysArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)
                    border.width: 1
                    border.color: setKeysArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: setKeysLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F030C}  " + popup.tr("settings.shortcuts", "Keyboard Controls")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: setKeysArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openServiceSetup("shortcuts")
                    }
                  }

                  Rectangle {
                    width: setAcctsLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: setAcctsArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.06)
                    border.width: 1
                    border.color: setAcctsArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: setAcctsLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0004}  " + popup.tr("setup.accountsTitle", "Accounts & Services")
                      color: popup.tText
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: setAcctsArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openServiceSetup("accounts")
                    }
                  }

                  Rectangle {
                    width: setAgentLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: setAgentArea.containsMouse
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.26)
                      : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.14)
                    border.width: 1
                    border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)

                    Text {
                      id: setAgentLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F06A9}  " + popup.tr("setup.agentAssistedBtn", "Agent-Assisted Setup")
                      color: popup.tAccent
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                      font.bold: true
                    }
                    MouseArea {
                      id: setAgentArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.openAgentSetup("all")
                    }
                  }

                  Rectangle {
                    width: clearCacheLbl.implicitWidth + Commons.Style.space(16)
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: clearCacheArea.containsMouse
                      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.05)
                    border.width: 1
                    border.color: clearCacheArea.containsMouse
                      ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.55)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)

                    Text {
                      id: clearCacheLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: "\u{F0A79}  " + popup.tr("settings.clearCache", "Clear cache")
                      color: clearCacheArea.containsMouse ? Commons.Color.urgent : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.80)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.caption
                    }
                    MouseArea {
                      id: clearCacheArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: popup.clearPluginCache()
                    }
                  }
                }
              }

              // --- VIEW 7: Keyboard Controls Reference ---
              Column {
                visible: popup.activeSetupService === "shortcuts"
                width: parent.width
                spacing: Commons.Style.space(4)

                Repeater {
                  model: [
                    { keys: "↑ / ↓  ·  k / j", desc: "Move up / down (↑ past top focuses Play all)" },
                    { keys: "g / G  ·  Home / End", desc: "Jump to top / bottom of list" },
                    { keys: "Enter", desc: "Play track, Play all, or open playlist / album" },
                    { keys: "Shift+Enter", desc: "Quick Play all on highlighted playlist / album" },
                    { keys: "Space", desc: "Play / Pause" },
                    { keys: "← / →", desc: "Seek backward / forward (±5s or ±15s)" },
                    { keys: "n / p", desc: "Next / Previous track" },
                    { keys: "Tab / l  ·  Shift+Tab / h", desc: "Next / Previous source tab" },
                    { keys: "1 – 9", desc: "Jump directly to source tab" },
                    { keys: "s  ·  r", desc: "Toggle Shuffle · Cycle Repeat" },
                    { keys: "v", desc: "Cycle visualizer preset" },
                    { keys: "/", desc: "Focus search (↓ jumps to results)" },
                    { keys: "f", desc: "Cycle podcast filter (All / Spotify / YT / RSS)" },
                    { keys: ",", desc: "Toggle Settings" },
                    { keys: "Backspace", desc: "Go back from playlist / album or panel" },
                    { keys: "Esc", desc: "Step back / clear search / close popup" }
                  ]

                  delegate: Rectangle {
                    required property var modelData
                    width: parent.width
                    height: Commons.Style.space(28)
                    radius: popup.tRadius
                    color: popup.tCustom
                      ? "transparent"
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.035)
                    border.width: popup.tCustom ? 0 : 1
                    border.color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)

                    Row {
                      anchors.fill: parent
                      anchors.leftMargin: Commons.Style.space(8)
                      anchors.rightMargin: Commons.Style.space(8)
                      spacing: Commons.Style.space(10)

                      Rectangle {
                        id: keyCapBox
                        anchors.verticalCenter: parent.verticalCenter
                        width: keyCapText.implicitWidth + Commons.Style.space(12)
                        height: Commons.Style.space(20)
                        radius: popup.tCustom ? 0 : Math.max(3, popup.tRadius - 3)
                        color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.40)

                        Text {
                          id: keyCapText
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: modelData.keys
                          color: popup.tAccent
                          font.family: popup.tFont
                          font.pixelSize: Commons.Style.font.caption - 1
                          font.bold: true
                        }
                      }

                      Text {
                        width: Math.max(Commons.Style.space(60), parent.width - keyCapBox.width - parent.spacing)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: modelData.desc
                        color: popup.tText
                        font.family: popup.tFont
                        font.pixelSize: Commons.Style.font.caption
                      }
                    }
                  }
                }
              }
            }
          }
        }

        ListView {
          id: listView
          visible: !popup.showingSetupCard
          anchors.fill: parent
          clip: true
          spacing: popup.isTuiTheme ? 0 : Commons.Style.space(4)
          boundsBehavior: Flickable.StopAtBounds
          interactive: !listContainer.dragActive
          cacheBuffer: listContainer.dragActive ? Math.max(contentHeight, 4000) : 320
          model: popup.currentListModel

          NumberAnimation {
            id: kbScrollAnim
            target: listView
            property: "contentY"
            duration: Commons.Style.duration(110)
            easing.type: Easing.OutCubic
          }

          delegate: Rectangle {
            id: rowDelegate
            required property var modelData
            required property int index

            readonly property string rowKind: ((popup.searchActive || popup.activeTab === "podcast") && !popup.inDrillDown && modelData && modelData.kind)
              ? String(modelData.kind)
              : popup.currentRowKind
            readonly property bool isTrackRow: rowKind === "track"
            readonly property bool isHiddenTrack: isTrackRow && !!modelData.hidden
            readonly property bool isHiddenPlaylist: rowKind === "playlist" && popup.canHidePlaylists && !!modelData.hidden
            readonly property bool rowDraggable: popup.canSortPlaylists && (rowKind === "playlist" || (popup.activeTab === "podcast" && popup.podcastSearchFilter === "all"))
            readonly property bool isBeingDragged: listContainer.dragActive && listContainer.dragSourceIdx === index
            readonly property real dragShiftY: {
              if (!listContainer.dragActive || isBeingDragged) return 0
              if (listContainer.dragSourceIdx < listContainer.dragTargetIdx) {
                if (index > listContainer.dragSourceIdx && index <= listContainer.dragTargetIdx) return -listContainer.rowPitch
              } else if (listContainer.dragSourceIdx > listContainer.dragTargetIdx) {
                if (index >= listContainer.dragTargetIdx && index < listContainer.dragSourceIdx) return listContainer.rowPitch
              }
              return 0
            }
            readonly property bool hasQuickPlay: rowKind === "playlist" || rowKind === "album"
            readonly property bool hasPodcastSave: popup.activeTab === "podcast" && popup.searchActive && !popup.inDrillDown
            readonly property bool podcastSaved: hasPodcastSave && popup.isPodcastSaved(String(modelData.id || ""))
            readonly property bool isCurrentTrack: popup.activeTab === "queue" && Number(modelData.index) === popup.currentIndex
            readonly property bool isKbFocused: popup.isTuiTheme && !popup.kbPlayAllFocused && popup.kbIndex === index && !popup.showingSetupCard
            readonly property string rowArtUrl: String(modelData.artUrl || "")
            readonly property bool showRowArt: !popup.isTuiTheme && (rowArtUrl !== "" || rowKind === "playlist" || rowKind === "artist") && !(isTrackRow && popup.drillMode === "album")

            ListView.delayRemove: isBeingDragged
            width: listView.width
            height: popup.isTuiTheme ? Commons.Style.space(30) : Commons.Style.space(46)
            radius: popup.tRadius
            opacity: isBeingDragged ? 0.18 : ((isHiddenTrack || isHiddenPlaylist) ? 0.55 : 1.0)
            color: isCurrentTrack
              ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, popup.isTuiTheme ? (isKbFocused ? 0.22 : 0.14) : 0.16)
              : (isKbFocused
                  ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.10)
                  : ((rowArea.containsMouse || dragHandleArea.containsMouse) && !listContainer.dragActive
                      ? (popup.isTuiTheme ? Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.07) : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09))
                      : popup.tRowSurface))
            border.width: popup.isTuiTheme ? 1 : popup.tBorderWidth
            border.color: popup.isTuiTheme
              ? (isKbFocused ? popup.tBorder : "transparent")
              : (isCurrentTrack
                  ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                  : ((rowArea.containsMouse || dragHandleArea.containsMouse) && !listContainer.dragActive
                      ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.45)
                      : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.09)))

            Behavior on color { ColorAnimation { duration: Commons.Style.duration(85) } }
            Behavior on border.color { ColorAnimation { duration: Commons.Style.duration(85) } }

            transform: Translate {
              y: rowDelegate.dragShiftY
              Behavior on y {
                enabled: listContainer.dragActive
                NumberAnimation {
                  duration: Commons.Style.duration(130)
                  easing.type: Easing.OutCubic
                }
              }
            }

            MouseArea {
              id: rowArea
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor

              function triggerRowClick() {
                if (popup.activeTab === "queue") {
                  popup.playQueueIndex(Number(modelData.index))
                } else if (popup.drillMode === "playlist") {
                  popup.playPlaylistTrack(popup.drillProvider, popup.drillId, Number(modelData.index))
                } else if (popup.drillMode === "album") {
                  popup.playAlbumTrack(popup.drillProvider, popup.drillId, Number(modelData.index))
                } else if (popup.searchActive && rowKind === "track") {
                  popup.playSearchTrack(popup.searchProvider || popup.activeTab, popup.searchQuery, Number(modelData.index))
                } else if (popup.activeTab === "podcast" && rowKind === "track") {
                  popup.playSavedPodcast(String(modelData.id || ""))
                } else if (rowKind === "artist") {
                  popup.openArtistAlbums(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name))
                } else if (rowKind === "album") {
                  popup.openAlbumTracks(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name), popup.drillMode === "artist")
                } else {
                  popup.openPlaylistTracks(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name), !!modelData.writable, !!modelData.canRemoveTrack)
                }
              }

              onClicked: function(mouse) {
                popup.kbIndex = rowDelegate.index
                popup.kbPlayAllFocused = false
                card.forceActiveFocus()
                if (mouse.button === Qt.RightButton) {
                  popup.openRowContextMenu(rowDelegate, mouse.x, mouse.y, rowKind, modelData)
                  return
                }
                triggerRowClick()
              }
            }

            Row {
              anchors.fill: parent
              anchors.leftMargin: rowDelegate.rowDraggable ? Commons.Style.space(6) : (showRowArt ? Commons.Style.space(8) : Commons.Style.space(12))
              anchors.rightMargin: Commons.Style.space(10)
              spacing: Commons.Style.space(8)

              // Dedicated left drag-to-reorder handle (right beside the playlist/podcast album artwork)
              Item {
                id: dragGripSlot
                visible: rowDelegate.rowDraggable
                width: visible ? Commons.Style.space(14) : 0
                height: parent.height
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u{F01DD}"
                  color: (dragHandleArea.containsMouse || rowDelegate.isBeingDragged)
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.36)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.body
                }

                MouseArea {
                  id: dragHandleArea
                  anchors.fill: parent
                  anchors.leftMargin: -Commons.Style.space(6)
                  anchors.rightMargin: -Commons.Style.space(3)
                  enabled: rowDelegate.rowDraggable
                  acceptedButtons: Qt.LeftButton | Qt.RightButton
                  hoverEnabled: true
                  preventStealing: true
                  cursorShape: rowDelegate.isBeingDragged ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                  property bool leftPressed: false
                  property bool movedIntoDrag: false
                  property real pressContainerY: 0
                  property real pressRowY: 0

                  onEntered: {
                    if (rowDelegate.rowDraggable && !listContainer.dragActive) {
                      popup.showTip(
                        dragGripSlot,
                        popup.activeTab === "podcast"
                          ? popup.tr("tooltip.dragPodcast", "Drag to reorder podcast")
                          : popup.tr("tooltip.dragPlaylist", "Drag to reorder playlist")
                      )
                    }
                  }
                  onExited: popup.hideTip(dragGripSlot)

                  onPressed: function(mouse) {
                    popup.hideTip(dragGripSlot)
                    if (listContainer.dragSettling) return
                    if (mouse.button === Qt.RightButton) {
                      leftPressed = false
                      movedIntoDrag = false
                      var pt = dragHandleArea.mapToItem(rowDelegate, mouse.x, mouse.y)
                      popup.openRowContextMenu(rowDelegate, pt.x, pt.y, rowKind, modelData)
                      return
                    }
                    if (mouse.button === Qt.LeftButton) {
                      leftPressed = true
                      movedIntoDrag = false
                      pressRowY = dragHandleArea.mapToItem(rowDelegate, 0, mouse.y).y
                      pressContainerY = dragHandleArea.mapToItem(listContainer, 0, mouse.y).y
                    }
                  }

                  onPositionChanged: function(mouse) {
                    if (!leftPressed || !rowDelegate.rowDraggable) return
                    var curY = dragHandleArea.mapToItem(listContainer, 0, mouse.y).y
                    if (!movedIntoDrag && Math.abs(curY - pressContainerY) >= Commons.Style.space(4)) {
                      movedIntoDrag = true
                      popup.closeContextMenu()
                      popup.hideTip(null)
                      listContainer.dragSourceIdx = rowDelegate.index
                      listContainer.dragTargetIdx = rowDelegate.index
                      listContainer.dragOffsetY = pressRowY
                      listContainer.dragTitle = isTrackRow ? String(modelData.title || "") : String(modelData.name || "")
                      if (isTrackRow) {
                        listContainer.dragMeta = String(modelData.artist || "")
                      } else {
                        var cnt = Number(modelData.count)
                        if (popup.activeTab === "podcast") {
                          var pParts = []
                          if (modelData.artist) pParts.push(String(modelData.artist))
                          if (cnt >= 0) pParts.push(popup.trn("meta.tracks", cnt, "%1 tracks").arg(Commons.I18n.formatNumber(cnt)))
                          listContainer.dragMeta = pParts.join(" · ")
                        } else {
                          listContainer.dragMeta = cnt >= 0
                            ? popup.trn("meta.tracks", cnt, "%1 tracks").arg(Commons.I18n.formatNumber(cnt))
                            : ""
                        }
                      }
                      listContainer.dragArtUrl = rowDelegate.rowArtUrl
                      listContainer.dragSettling = false
                      listContainer.dragActive = true
                      listContainer.dragLifted = true
                    }
                    if (movedIntoDrag) {
                      listContainer.updateDragTarget(curY)
                    }
                  }

                  onReleased: function(mouse) {
                    if (mouse.button !== Qt.LeftButton) return
                    var wasDrag = movedIntoDrag
                    var wasPressed = leftPressed
                    leftPressed = false
                    movedIntoDrag = false
                    if (wasDrag) {
                      listContainer.endDrag(true)
                    } else if (wasPressed && containsMouse) {
                      rowArea.triggerRowClick()
                    }
                  }

                  onCanceled: {
                    var wasDrag = movedIntoDrag
                    leftPressed = false
                    movedIntoDrag = false
                    if (wasDrag) listContainer.endDrag(false)
                  }
                }
              }

              // Album artwork preview (most-played song art on playlists) or glyph / track number
              Item {
                id: leftSlot
                width: showRowArt ? Commons.Style.space(34) : (popup.isTuiTheme ? Commons.Style.space(40) : Commons.Style.space(24))
                height: showRowArt ? Commons.Style.space(34) : Commons.Style.space(24)
                anchors.verticalCenter: parent.verticalCenter

                AlbumArt {
                  anchors.fill: parent
                  visible: showRowArt
                  artUrl: popup.resolveArtUrl(rowArtUrl)
                  activeLoad: popup.visible && showRowArt
                  cornerRadius: rowKind === "artist" ? width / 2 : Commons.Style.space(6)
                  fallbackBackground: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)
                  fallbackIcon: isTrackRow ? "\u{F0387}" : (rowKind === "artist" ? "\u{F0004}" : (rowKind === "album" ? "\u{F0025}" : "\u{F0CB8}"))
                  fallbackIconColor: isCurrentTrack || !isTrackRow
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.55)
                  fallbackIconSize: Commons.Style.font.bodySmall
                  borderWidth: 1
                  borderColor: isCurrentTrack
                    ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                }

                // Active-track accent overlay on top of the thumbnail
                Rectangle {
                  anchors.fill: parent
                  visible: showRowArt && isCurrentTrack
                  radius: Commons.Style.space(6)
                  color: Qt.rgba(0, 0, 0, 0.48)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u{F057E}"
                    color: popup.tAccent
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.body
                    font.bold: true
                  }
                }

                Text {
                  anchors.fill: parent
                  visible: !showRowArt
                  horizontalAlignment: popup.isTuiTheme ? Text.AlignLeft : Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  textFormat: Text.PlainText
                  text: {
                    if (popup.isTuiTheme) {
                      var marker = isCurrentTrack ? "▸ " : (isKbFocused ? "> " : "  ")
                      if (isTrackRow) {
                        var num = (popup.activeTab === "queue" ? index : Number(modelData.index)) + 1
                        var numStr = (num < 10 ? ("0" + num) : String(num)) + "."
                        return marker + numStr
                      }
                      return isCurrentTrack ? "▸" : (isKbFocused ? ">" : "·")
                    }
                    if (isCurrentTrack) return "\u{F057E}"
                    if (isTrackRow) return Commons.I18n.formatNumber((popup.activeTab === "queue" ? index : Number(modelData.index)) + 1)
                    if (rowKind === "artist") return "\u{F0004}"
                    if (rowKind === "album") return "\u{F0025}"
                    return "\u{F0CB8}"
                  }
                  color: (isCurrentTrack || isKbFocused || !isTrackRow)
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.55)
                  font.family: popup.tFont
                  font.pixelSize: popup.isTuiTheme ? Commons.Style.font.bodySmall : (isTrackRow && !isCurrentTrack ? Commons.Style.font.bodySmall : Commons.Style.font.body)
                  font.bold: isCurrentTrack
                }
              }

              // Main label + subtitle (inline "· N tracks" on playlists, artists & chronological albums)
              Column {
                id: labelCol
                readonly property string rowSubtitle: {
                  if (isTrackRow) return String(modelData.artist || "")
                  var cnt = Number(modelData.count)
                  if (rowKind === "artist") {
                    var albTxt = cnt >= 0 ? popup.trn("meta.albums", cnt, "%1 albums").arg(Commons.I18n.formatNumber(cnt)) : ""
                    if (popup.searchActive) {
                      return albTxt !== "" ? popup.tr("meta.artistLabel", "Artist") + " · " + albTxt : popup.tr("meta.artistLabel", "Artist")
                    }
                    return albTxt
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
                readonly property bool inlineMetaMode: !isTrackRow
                  && popup.activeTab !== "podcast"
                  && (rowKind === "playlist" || rowKind === "artist" || (rowKind === "album" && (popup.drillMode === "artist" || !modelData.artist)))

                width: Math.max(
                  Commons.Style.space(60),
                  parent.width
                    - (dragGripSlot.visible ? dragGripSlot.width + Commons.Style.space(8) : 0)
                    - leftSlot.width
                    - rightSlot.width
                    - Commons.Style.space(16)
                )
                anchors.verticalCenter: parent.verticalCenter
                spacing: Commons.Style.space(1)

                Row {
                  visible: labelCol.inlineMetaMode
                  width: parent.width
                  spacing: Commons.Style.space(6)

                  Text {
                    id: inlineTitleText
                    width: Math.min(
                      implicitWidth,
                      Math.max(Commons.Style.space(48), parent.width - (inlineMetaText.visible ? inlineMetaText.implicitWidth + parent.spacing : 0))
                    )
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: String(modelData.name || "")
                    color: popup.tText
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.body
                    font.bold: true
                  }

                  Text {
                    id: inlineMetaText
                    visible: labelCol.rowSubtitle !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "· " + labelCol.rowSubtitle
                    color: popup.tTextMuted
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                  }
                }

                Text {
                  visible: !labelCol.inlineMetaMode
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: isTrackRow ? String(modelData.title || "") : String(modelData.name || "")
                  color: isCurrentTrack ? popup.tAccent : popup.tText
                  font.family: popup.tFont
                  font.pixelSize: popup.isTuiTheme ? Commons.Style.font.bodySmall : Commons.Style.font.body
                  font.bold: isCurrentTrack || !isTrackRow
                }

                Text {
                  width: parent.width
                  visible: !labelCol.inlineMetaMode && labelCol.rowSubtitle !== "" && !(popup.isTuiTheme && isTrackRow)
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: labelCol.rowSubtitle
                  color: popup.tTextMuted
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                }
              }

              // Right slot: duration (track), quick Play pill (playlist/album), optional Save/Unhide button, or chevron (artist)
              Item {
                id: rightSlot
                width: {
                  if (hasPodcastSave) {
                    if (isTrackRow) return Math.max(Commons.Style.space(36), durText.implicitWidth) + Commons.Style.space(34)
                    return Commons.Style.space(62)
                  }
                  if (isHiddenTrack) {
                    return Math.max(Commons.Style.space(36), durText.implicitWidth) + Commons.Style.space(34)
                  }
                  if (isHiddenPlaylist) {
                    return Commons.Style.space(62)
                  }
                  return isTrackRow ? Math.max(Commons.Style.space(36), durText.implicitWidth) : Commons.Style.space(30)
                }
                height: Commons.Style.space(28)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  id: durText
                  visible: isTrackRow
                  anchors.right: hasPodcastSave ? podSaveBtn.left : (isHiddenTrack ? unhideRowBtn.left : parent.right)
                  anchors.rightMargin: (hasPodcastSave || isHiddenTrack) ? Commons.Style.space(8) : 0
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: isTrackRow ? String(modelData.duration || "") : ""
                  color: (isCurrentTrack && popup.isTuiTheme)
                    ? popup.tAccent
                    : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.56)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                }

                Rectangle {
                  id: unhideRowBtn
                  visible: (isHiddenTrack || isHiddenPlaylist) && !hasPodcastSave
                  anchors.right: isHiddenPlaylist && hasQuickPlay ? quickPlayBtn.left : parent.right
                  anchors.rightMargin: isHiddenPlaylist && hasQuickPlay ? Commons.Style.space(6) : 0
                  anchors.verticalCenter: parent.verticalCenter
                  width: Commons.Style.space(26); height: Commons.Style.space(26); radius: width / 2
                  color: unhideRowArea.containsMouse
                    ? popup.tAccent
                    : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u{F0208}"
                    color: unhideRowArea.containsMouse ? popup.tOnAccent : popup.tAccent
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                  }

                  MouseArea {
                    id: unhideRowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: popup.showTip(
                      unhideRowBtn,
                      isHiddenPlaylist
                        ? popup.tr("menu.unhidePlaylist", "Unhide playlist")
                        : popup.tr("menu.unhideTrack", "Unhide track")
                    )
                    onExited: popup.hideTip(unhideRowBtn)
                    onClicked: function(mouse) {
                      mouse.accepted = true
                      popup.hideTip(unhideRowBtn)
                      if (isHiddenPlaylist) {
                        popup.unhidePlaylist(String(modelData.provider || popup.activeTab), String(modelData.id || ""), String(modelData.name || ""))
                      } else {
                        popup.unhideTrackInPlaylist(popup.drillProvider, popup.drillId, String(modelData.trackKey || ""), String(modelData.title || ""))
                      }
                    }
                  }
                }

                Rectangle {
                  id: podSaveBtn
                  visible: hasPodcastSave
                  anchors.right: hasQuickPlay ? quickPlayBtn.left : parent.right
                  anchors.rightMargin: hasQuickPlay ? Commons.Style.space(6) : 0
                  anchors.verticalCenter: parent.verticalCenter
                  width: Commons.Style.space(26); height: Commons.Style.space(26); radius: width / 2
                  color: podcastSaved
                    ? (podSaveArea.containsMouse
                        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.24)
                        : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.22))
                    : (podSaveArea.containsMouse
                        ? popup.tAccent
                        : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.10))

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: podcastSaved ? "\u{F012C}" : "\u{F0415}"
                    color: podcastSaved
                      ? (podSaveArea.containsMouse ? Commons.Color.urgent : popup.tAccent)
                      : (podSaveArea.containsMouse ? popup.tOnAccent : popup.tText)
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.bodySmall
                  }

                  MouseArea {
                    id: podSaveArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: popup.showTip(
                      podSaveBtn,
                      podcastSaved
                        ? popup.tr("tooltip.removePodcast", "Remove from Podcasts")
                        : popup.tr("tooltip.addPodcast", "Add to Podcasts")
                    )
                    onExited: popup.hideTip(podSaveBtn)
                    onClicked: function(mouse) {
                      mouse.accepted = true
                      popup.hideTip(podSaveBtn)
                      var label = isTrackRow ? String(modelData.title || "") : String(modelData.name || "")
                      if (podcastSaved) popup.removeSavedPodcast(String(modelData.id || ""), label)
                      else popup.addSavedPodcast(popup.searchQuery, Number(modelData.index), label)
                    }
                  }
                }

                Text {
                  visible: rowKind === "artist"
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.52)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.subtitle
                }

                Rectangle {
                  id: quickPlayBtn
                  visible: hasQuickPlay
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  width: Commons.Style.space(24); height: Commons.Style.space(24)
                  radius: (popup.tCustom && popup.tRadius <= 2) ? popup.tRadius : (width / 2)
                  color: quickPlayArea.containsMouse
                    ? popup.tAccent
                    : (popup.tCustom ? popup.tBg : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08))
                  border.width: popup.tBorderWidth
                  border.color: quickPlayArea.containsMouse
                    ? popup.tAccent
                    : popup.tBorder

                  Text {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 1
                    textFormat: Text.PlainText
                    text: "\u{F040A}"
                    color: quickPlayArea.containsMouse ? popup.tOnAccent : popup.tAccent
                    font.family: popup.tFont
                    font.pixelSize: Commons.Style.font.body + 3
                  }

                  MouseArea {
                    id: quickPlayArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: popup.showTip(quickPlayBtn, rowKind === "album" ? popup.tr("tooltip.playAlbum", "Play album") : popup.tr("tooltip.playPlaylist", "Play playlist"))
                    onExited: popup.hideTip(quickPlayBtn)
                    onClicked: function(mouse) {
                      mouse.accepted = true
                      popup.hideTip(quickPlayBtn)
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

        // Floating lifted drag ghost row with soft elevation glow & smooth drop-into-place settle
        Item {
          id: playlistDragGhost
          visible: listContainer.dragActive
          z: 30
          x: 0
          y: listContainer.dragSettling
            ? listContainer.dragDropY
            : Math.max(0, Math.min(listContainer.height - height, listContainer.dragPointerY - listContainer.dragOffsetY))
          width: listContainer.width
          height: Commons.Style.space(46)
          scale: listContainer.dragLifted ? 1.032 : 1.0

          Behavior on y {
            enabled: listContainer.dragSettling
            NumberAnimation {
              duration: Commons.Style.duration(150)
              easing.type: Easing.OutCubic
            }
          }

          Behavior on scale {
            NumberAnimation {
              duration: Commons.Style.duration(listContainer.dragLifted ? 140 : 150)
              easing.type: listContainer.dragLifted ? Easing.OutBack : Easing.OutCubic
            }
          }

          // Layered elevated drop shadow (fades in on lift, fades out cleanly on touchdown)
          Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Commons.Style.space(4)
            anchors.rightMargin: -Commons.Style.space(4)
            anchors.topMargin: Commons.Style.space(2)
            anchors.bottomMargin: -Commons.Style.space(8)
            radius: popup.tRadius + Commons.Style.space(4)
            color: Qt.rgba(0, 0, 0, listContainer.dragLifted ? 0.36 : 0.0)
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(150) } }
          }

          Rectangle {
            anchors.fill: parent
            anchors.margins: -Commons.Style.space(2)
            radius: popup.tRadius + Commons.Style.space(2)
            color: Qt.rgba(
              popup.tAccent.r,
              popup.tAccent.g,
              popup.tAccent.b,
              listContainer.dragLifted ? 0.20 : 0.0
            )
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(150) } }
          }

          Rectangle {
            anchors.fill: parent
            radius: popup.tRadius
            color: Qt.rgba(
              popup.tBg.r,
              popup.tBg.g,
              popup.tBg.b,
              0.98
            )
            border.width: 1
            border.color: listContainer.dragLifted
              ? popup.tAccent
              : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.45)

            Behavior on border.color { ColorAnimation { duration: Commons.Style.duration(150) } }

            Row {
              anchors.fill: parent
              anchors.leftMargin: Commons.Style.space(6)
              anchors.rightMargin: Commons.Style.space(12)
              spacing: Commons.Style.space(8)

              Item {
                width: Commons.Style.space(14)
                height: parent.height
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "\u{F01DD}"
                  color: popup.tAccent
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.body
                }
              }

              Item {
                visible: !popup.isTuiTheme
                width: visible ? Commons.Style.space(34) : 0
                height: Commons.Style.space(34)
                anchors.verticalCenter: parent.verticalCenter

                AlbumArt {
                  anchors.fill: parent
                  artUrl: popup.resolveArtUrl(listContainer.dragArtUrl)
                  activeLoad: listContainer.dragActive && !popup.isTuiTheme
                  cornerRadius: Commons.Style.space(6)
                  fallbackBackground: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.08)
                  fallbackIcon: "\u{F0CB8}"
                  fallbackIconColor: popup.tAccent
                  fallbackIconSize: Commons.Style.font.bodySmall
                  borderWidth: 1
                  borderColor: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.55)
                }
              }

              Row {
                width: Math.max(Commons.Style.space(60), parent.width - Commons.Style.space(66))
                anchors.verticalCenter: parent.verticalCenter
                spacing: Commons.Style.space(6)

                Text {
                  width: Math.min(
                    implicitWidth,
                    Math.max(Commons.Style.space(48), parent.width - (ghostMetaText.visible ? ghostMetaText.implicitWidth + parent.spacing : 0))
                  )
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: listContainer.dragTitle
                  color: popup.tAccent
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.body
                  font.bold: true
                }

                Text {
                  id: ghostMetaText
                  visible: listContainer.dragMeta !== ""
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "· " + listContainer.dragMeta
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.65)
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.bodySmall
                }
              }
            }
          }
        }

        // Brief floating confirmation pill for right-click queue actions
        Rectangle {
          id: toastPill
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Commons.Style.space(6)
          width: Math.min(parent.width - Commons.Style.space(24), toastLabel.implicitWidth + Commons.Style.space(20))
          height: Commons.Style.space(26)
          radius: popup.tRadius
          visible: opacity > 0.01
          opacity: popup.toastText !== "" ? 1 : 0
          color: popup.tCustom
            ? popup.tSurface
            : Qt.rgba(popup.tBg.r, popup.tBg.g, popup.tBg.b, 0.96)
          border.width: popup.tBorderWidth
          border.color: Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.65)

          Behavior on opacity {
            NumberAnimation {
              duration: Commons.Style.duration(160)
              easing.type: Easing.OutCubic
            }
          }

          Text {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, toastPill.width - Commons.Style.space(16))
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: popup.toastText
            color: popup.tAccent
            font.family: popup.tFont
            font.pixelSize: Commons.Style.font.caption
            font.bold: true
          }
        }
      }
    }

    // In-card right-click context menu overlay (queue, track/collection, and source management)
    Item {
      id: contextMenuOverlay
      anchors.fill: parent
      z: 50
      visible: popup.contextMenuOpen || contextMenuCard.opacity > 0.01

      MouseArea {
        anchors.fill: parent
        enabled: popup.contextMenuOpen
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: popup.closeContextMenu()
      }

      Rectangle {
        id: contextMenuCard
        readonly property real pad: Commons.Style.space(8)
        readonly property real maxMenuHeight: Math.max(Commons.Style.space(80), card.height - pad * 2)
        width: Math.min(card.width - pad * 2, Math.max(Commons.Style.space(196), popup.sc(220)))
        height: Math.min(maxMenuHeight, contextMenuCol.implicitHeight + Commons.Style.space(12))
        x: Math.max(pad, Math.min(popup.contextMenuAnchorX, card.width - width - pad))
        y: {
          var below = popup.contextMenuAnchorY
          if (below + height + pad <= card.height) return Math.max(pad, below)
          return Math.max(pad, popup.contextMenuAnchorY - height)
        }
        radius: popup.tRadius
        clip: true
        color: popup.tCustom
          ? popup.tBg
          : Qt.rgba(
              popup.tBg.r,
              popup.tBg.g,
              popup.tBg.b,
              0.98
            )
        border.width: popup.tBorderWidth
        border.color: popup.tCustom
          ? popup.tBorder
          : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.45)

        property real menuShown: popup.contextMenuOpen ? 1 : 0
        Behavior on menuShown {
          id: menuAnim
          NumberAnimation {
            duration: Commons.Style.duration(menuAnim.targetValue > 0 ? 140 : 90)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }
        opacity: menuShown
        scale: 0.96 + 0.04 * menuShown
        transformOrigin: Item.TopLeft

        Flickable {
          id: contextMenuFlick
          anchors.fill: parent
          anchors.margins: Commons.Style.space(6)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          contentWidth: width
          contentHeight: contextMenuCol.implicitHeight
          interactive: contentHeight > height

          Column {
            id: contextMenuCol
            width: contextMenuFlick.width
            spacing: Commons.Style.space(2)

            Repeater {
              model: popup.contextMenuItems

              delegate: Item {
                id: menuEntry
                required property var modelData
                readonly property string kind: String(modelData.kind || "action")
                width: contextMenuCol.width
                implicitWidth: kind === "action"
                  ? actionRow.implicitWidth + Commons.Style.space(16)
                  : (kind === "header" || kind === "info" ? metaLabel.implicitWidth + Commons.Style.space(16) : 0)
                height: {
                  if (kind === "separator") return Commons.Style.space(9)
                  if (kind === "header") return Commons.Style.space(22)
                  if (kind === "info") return Commons.Style.space(24)
                  return Commons.Style.space(28)
                }

                Rectangle {
                  visible: menuEntry.kind === "separator"
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: Commons.Style.space(6)
                  anchors.rightMargin: Commons.Style.space(6)
                  height: 1
                  color: Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.14)
                }

                Text {
                  id: metaLabel
                  visible: menuEntry.kind === "header" || menuEntry.kind === "info"
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: Commons.Style.space(8)
                  anchors.rightMargin: Commons.Style.space(8)
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: String(menuEntry.modelData.label || "")
                  color: Qt.rgba(
                    popup.tText.r,
                    popup.tText.g,
                    popup.tText.b,
                    menuEntry.kind === "header" ? 0.55 : 0.45
                  )
                  font.family: popup.tFont
                  font.pixelSize: Commons.Style.font.caption
                  font.bold: menuEntry.kind === "header"
                }

                Rectangle {
                  visible: menuEntry.kind === "action"
                  anchors.fill: parent
                  radius: popup.tCustom ? popup.tRadius : Math.max(4, Commons.Style.cornerRadius - 2)
                  color: menuActionArea.containsMouse
                    ? (menuEntry.modelData.danger
                        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
                        : Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.18))
                    : (menuEntry.modelData.active
                        ? Qt.rgba(popup.tAccent.r, popup.tAccent.g, popup.tAccent.b, 0.12)
                        : "transparent")

                  Row {
                    id: actionRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Commons.Style.space(8)
                    anchors.rightMargin: Commons.Style.space(8)
                    spacing: Commons.Style.space(8)

                    Text {
                      width: Commons.Style.space(18)
                      horizontalAlignment: Text.AlignHCenter
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: String(menuEntry.modelData.icon || "")
                      color: menuEntry.modelData.danger
                        ? (menuActionArea.containsMouse ? Commons.Color.urgent : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.85))
                        : (menuEntry.modelData.iconColor && String(menuEntry.modelData.iconColor) !== ""
                            ? String(menuEntry.modelData.iconColor)
                            : ((menuActionArea.containsMouse || menuEntry.modelData.active) ? popup.tAccent : Qt.rgba(popup.tText.r, popup.tText.g, popup.tText.b, 0.78)))
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.body
                    }

                    Text {
                      width: Math.max(Commons.Style.space(40), parent.width - Commons.Style.space(22))
                      anchors.verticalCenter: parent.verticalCenter
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: String(menuEntry.modelData.label || "")
                      color: menuEntry.modelData.danger && menuActionArea.containsMouse
                        ? Commons.Color.urgent
                        : ((menuActionArea.containsMouse || menuEntry.modelData.active) ? popup.tAccent : popup.tText)
                      font.family: popup.tFont
                      font.pixelSize: Commons.Style.font.bodySmall
                      font.bold: menuActionArea.containsMouse || !!menuEntry.modelData.active
                    }
                  }

                  MouseArea {
                    id: menuActionArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: popup.runContextMenuAction(menuEntry.modelData)
                  }
                }
              }
            }
          }
        }
      }
    }

    // Floating in-card hover tooltip
    Rectangle {
      id: hoverTooltip
      z: 60
      readonly property real pad: Commons.Style.space(8)
      readonly property real gap: Commons.Style.space(6)
      width: Math.min(card.width - pad * 2, hoverTipLabel.implicitWidth + Commons.Style.space(16))
      height: hoverTipLabel.implicitHeight + Commons.Style.space(8)
      x: Math.max(pad, Math.min(popup.tipAnchorX - width * 0.5, card.width - width - pad))
      y: {
        var above = popup.tipAnchorTopY - height - gap
        if (above >= pad) return above
        return Math.min(card.height - height - pad, popup.tipAnchorBottomY + gap)
      }
      radius: popup.tCustom ? popup.tRadius : Math.max(4, Commons.Style.cornerRadius - 2)
      color: popup.tCustom ? popup.tSurface : Commons.Color.tooltip.background
      border.width: popup.tBorderWidth
      border.color: popup.tCustom
        ? popup.tBorder
        : Qt.rgba(Commons.Color.tooltip.border.r, Commons.Color.tooltip.border.g, Commons.Color.tooltip.border.b, 0.35)
      visible: opacity > 0.01

      property real tipShown: popup.tipVisible && popup.tipText !== "" && !popup.contextMenuOpen && !tabStrip.dragActive && !listContainer.dragActive ? 1 : 0
      Behavior on tipShown {
        id: tipAnim
        NumberAnimation {
          duration: Commons.Style.duration(tipAnim.targetValue > 0 ? 120 : 80)
          easing.type: Easing.Bezier
          easing.bezierCurve: Commons.Style.easeOut
        }
      }
      opacity: tipShown
      scale: 0.96 + 0.04 * tipShown

      Text {
        id: hoverTipLabel
        anchors.centerIn: parent
        width: Math.min(implicitWidth, card.width - Commons.Style.space(32))
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: popup.tipText
        color: popup.tCustom ? popup.tText : Commons.Color.tooltip.text
        font.family: popup.tFont
        font.pixelSize: Commons.Style.font.caption
      }
    }
  }
}
