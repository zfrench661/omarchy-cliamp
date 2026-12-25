import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui

KeyboardPanel {
  id: popup

  property var strings: null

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
    if (!item || !text || popup.contextMenuOpen || tabStrip.dragActive) {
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
      items.push({
        kind: "action",
        icon: "\u{F0415}",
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
        icon: "\u{F04AC}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "play-next-queue",
        payload: { index: qIdx, title: qTitle }
      })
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
        icon: "\u{F04AC}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-drill-track",
        payload: { mode: popup.drillMode, provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0415}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-drill-track",
        payload: { mode: popup.drillMode, provider: popup.drillProvider, id: popup.drillId, index: tIdx, title: tTitle, next: false }
      })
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
        icon: "\u{F04AC}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-search-track",
        payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0415}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-search-track",
        payload: { provider: sProv, query: popup.searchQuery, index: sIdx, title: sTitle, next: false }
      })
      if (popup.activeTab === "podcast") {
        var sPodId = String(rowData.id || "")
        items.push({ kind: "separator" })
        if (sPodId !== "" && popup.isPodcastSaved(sPodId)) {
          items.push({
            kind: "action",
            icon: "\u{F0156}",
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
        icon: "\u{F04AC}",
        label: popup.tr("menu.playNext", "Play next"),
        danger: false,
        action: "enqueue-saved-podcast",
        payload: { id: spId, title: spTitle, next: true }
      })
      items.push({
        kind: "action",
        icon: "\u{F0415}",
        label: popup.tr("menu.addToQueue", "Add to queue"),
        danger: false,
        action: "enqueue-saved-podcast",
        payload: { id: spId, title: spTitle, next: false }
      })
      items.push({ kind: "separator" })
      items.push({
        kind: "action",
        icon: "\u{F0156}",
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
        payload: { rowKind: rowKind, provider: prov, id: cid, name: cname }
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
        icon: "\u{F0415}",
        label: popup.tr("menu.addAllToQueue", "Add all to queue"),
        danger: false,
        action: "enqueue-collection",
        payload: { rowKind: rowKind, provider: prov, id: cid, name: cname }
      })
      if (popup.activeTab === "podcast" && !popup.inDrillDown) {
        items.push({ kind: "separator" })
        if (popup.searchActive) {
          if (cid !== "" && popup.isPodcastSaved(cid)) {
            items.push({
              kind: "action",
              icon: "\u{F0156}",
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
            icon: "\u{F0156}",
            label: popup.tr("menu.removePodcast", "Remove from Podcasts"),
            danger: true,
            action: "remove-podcast",
            payload: { id: cid, title: cname }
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
      case "open-collection":
        if (p.rowKind === "album") popup.openAlbumTracks(String(p.provider), String(p.id), String(p.name), popup.drillMode === "artist")
        else popup.openPlaylistTracks(String(p.provider), String(p.id), String(p.name))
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
    }
  }

  // Navidrome sub-tab: "artists" | "albums" | "playlists"
  property string navSubTab: "artists"

  // Search state for Spotify, Navidrome, YouTube & Podcast tabs
  property string searchQuery: ""
  property string searchProvider: ""
  property var searchResults: []
  property bool searching: false
  property bool spotifySignedIn: false
  property string podcastSearchFilter: "all"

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
  readonly property string drillAlbumArt: {
    if (drillMode !== "album" || !drillTracks || drillTracks.length === 0) return ""
    for (var i = 0; i < drillTracks.length; i++) {
      if (drillTracks[i] && drillTracks[i].artUrl) return String(drillTracks[i].artUrl)
    }
    return ""
  }
  readonly property bool inDrillDown: activeTab !== "queue" && drillMode !== ""
  readonly property bool showNavSubTabs: activeTab === "navidrome" && !inDrillDown
  readonly property bool isSearchTab: activeTab === "spotify" || activeTab === "ytmusic" || activeTab === "yt" || activeTab === "youtube" || activeTab === "navidrome" || activeTab === "podcast"
  readonly property bool showSearchBar: isSearchTab && !inDrillDown
  readonly property bool searchActive: isSearchTab && searchQuery !== "" && searchProvider === activeTab
  readonly property bool showPodcastFilter: activeTab === "podcast" && searchActive && !inDrillDown && spotifySignedIn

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
    if (drillMode === "playlist" || drillMode === "album") return drillTracks || []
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
    return playlistsByProvider[activeTab] || []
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
    snapAlbum = String(obj.album || "")
    snapArtUrl = String(obj.artUrl || "")
    currentIndex = (obj.index !== undefined && obj.index !== null) ? Number(obj.index) : -1
    shuffleOn = !!obj.shuffle
    repeatMode = String(obj.repeat || "Off")
    queueItems = Array.isArray(obj.queue) ? obj.queue : []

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
    if (owner && typeof owner.syncVisualizerFromPopup === "function") {
      owner.syncVisualizerFromPopup(String(obj.visualizer || ""), obj.visualizers)
    }

    if (activeTab !== "queue" && enabledSources.indexOf(activeTab) === -1) {
      clearDrill()
      activeTab = "queue"
    }

    if (!tabPickedByUser && activeTab === "queue" && queueItems.length === 0) {
      for (var i = 0; i < enabledSources.length; i++) {
        if (enabledSources[i] !== "queue") {
          selectTab(String(enabledSources[i]), false)
          break
        }
      }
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

  function selectTab(tab, userInitiated) {
    closeContextMenu()
    if (userInitiated) tabPickedByUser = true
    activeTab = tab
    clearDrill()
    clearSearch()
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
      searchDebounceTimer.stop()
    }
    if (open) {
      tabPickedByUser = false
      errorText = ""
      runCtl("snapshot", "snap", ["snapshot"])
    }
  }

  // Sizing: wide pill-capsule panel adapting smoothly to list length and screen size
  readonly property int listDesiredHeight: {
    var n = currentListModel ? currentListModel.length : 0
    if (n === 0) return Commons.Style.space(76)
    var rowH = Commons.Style.space(46)
    return Math.min(Commons.Style.space(300), n * rowH + Commons.Style.space(4))
  }
  readonly property int targetWidth: popup.fittedContentWidth(Commons.Style.space(536))
  readonly property int headerHeight: Commons.Style.space(
    116
    + (inDrillDown ? 40 : 0)
    + (showNavSubTabs ? 40 : 0)
    + (showSearchBar ? 40 : 0)
    + (showPodcastFilter ? 36 : 0)
  )
  readonly property int targetHeight: popup.cappedContentHeight(
    Math.min(Commons.Style.space((showNavSubTabs || showPodcastFilter) && showSearchBar ? 524 : 496), headerHeight + listDesiredHeight + Commons.Style.space(28))
  )

  padding: 0
  contentWidth: targetWidth
  contentHeight: targetHeight
  focusTarget: showSearchBar ? searchInput : card
  borderSpec: Commons.Border.flat(
    popup.isPlaying
      ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16),
    1
  )

  // Inner card surface + timers/process + keyboard escape handler
  Item {
    id: card
    anchors.fill: parent
    focus: true

    Timer {
      id: tipDelayTimer
      interval: 320
      repeat: false
      onTriggered: {
        if (popup.tipTarget && popup.tipText !== "" && !popup.contextMenuOpen && !tabStrip.dragActive) {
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
              popup.manualRefreshPending = false
              if (kind === "search") popup.searching = false
              popup.errorText = String(obj.error || "Cliamp unavailable")
            } else {
              popup.errorText = ""
              if (kind === "snapshot" || kind === "action") {
                popup.applySnapshot(obj)
                if (tag === "play-source") {
                  popup.clearDrill()
                  popup.activeTab = "queue"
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
                }
              } else if (kind === "playlists") {
                var nextMap = Object.assign({}, popup.playlistsByProvider)
                var provKey = (tag === "podcast-add" || tag === "podcast-remove") ? "podcast" : tag
                nextMap[provKey] = Array.isArray(obj.playlists) ? obj.playlists : []
                popup.playlistsByProvider = nextMap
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
                }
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
          popup.runCtl(next.kind, next.tag, next.args)
        }
      }
    }

    Keys.onEscapePressed: function(event) {
      event.accepted = true
      if (popup.contextMenuOpen) popup.closeContextMenu()
      else if (popup.inDrillDown) popup.stepBack()
      else if (popup.searchActive || searchInput.text !== "") popup.clearSearch()
      else popup.close()
    }

    Column {
      id: mainCol
      anchors.fill: parent
      anchors.margins: Commons.Style.space(14)
      spacing: Commons.Style.space(10)

      // 1. Now-Playing Header
      Rectangle {
        width: parent.width
        height: Commons.Style.space(64)
        radius: Commons.Style.cornerRadius
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(10)
          anchors.rightMargin: Commons.Style.space(10)
          spacing: Commons.Style.space(10)

          AlbumArt {
            id: headerArt
            width: Commons.Style.space(46)
            height: Commons.Style.space(46)
            anchors.verticalCenter: parent.verticalCenter
            artUrl: popup.shownArtUrl
            activeLoad: popup.visible
            cornerRadius: Math.min(Commons.Style.cornerRadius, Commons.Style.space(8))
            fallbackBackground: popup.isPlaying
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
            fallbackIcon: popup.isPlaying ? "\u{F075A}" : "\u{F0387}"
            fallbackIconColor: popup.isPlaying ? Commons.Color.accent : Commons.Color.popups.text
            fallbackIconSize: Commons.Style.font.subtitle + 2
            borderWidth: 1
            borderColor: popup.isPlaying
              ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.48)
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
            cacheImage: false
          }

          Column {
            width: Math.max(Commons.Style.space(80), parent.width - headerArt.width - headerControls.implicitWidth - Commons.Style.space(20))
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
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.68)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }
            Text {
              width: parent.width
              visible: popup.shownAlbum !== ""
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: popup.shownAlbum
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.48)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.caption
            }
          }

          Row {
            id: headerControls
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(6)
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            Rectangle {
              id: prevBtn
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
                onEntered: popup.showTip(prevBtn, popup.tr("tooltip.prev", "Previous track"))
                onExited: popup.hideTip(prevBtn)
                onClicked: {
                  popup.hideTip(prevBtn)
                  popup.runCtl("action", "prev", ["prev"])
                }
              }
            }

            Rectangle {
              id: playBtn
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
                onEntered: popup.showTip(playBtn, popup.isPlaying ? popup.tr("tooltip.pause", "Pause") : popup.tr("tooltip.play", "Play"))
                onExited: popup.hideTip(playBtn)
                onClicked: {
                  popup.hideTip(playBtn)
                  popup.runCtl("action", "toggle", ["toggle"])
                }
              }
            }

            Rectangle {
              id: nextBtn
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
              height: Commons.Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
            }

            Rectangle {
              id: tuiBtn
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
                onEntered: popup.showTip(tuiBtn, popup.tr("tooltip.openTui", "Open Cliamp window"))
                onExited: popup.hideTip(tuiBtn)
                onClicked: {
                  popup.hideTip(tuiBtn)
                  popup.openFullTui()
                }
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
              spacing: Commons.Style.space(6)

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

                  width: tabLabel.implicitWidth + Commons.Style.space(20)
                  height: Commons.Style.space(28)
                  radius: Commons.Style.cornerRadius
                  opacity: isBeingDragged ? 0.25 : 1.0
                  color: selected
                    ? Commons.Color.accent
                    : (tabHover.containsMouse
                        ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06))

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
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: tabPill.isBeingDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                    property real pressStripX: 0
                    property bool leftPressed: false
                    property bool movedIntoDrag: false

                    onEntered: {
                      if (tabStrip.dragActive) return
                      popup.showTip(
                        tabPill,
                        modelData.id === "queue"
                          ? popup.tr("tooltip.queueTab", "Current queue · Drag to reorder · Right-click to manage sources")
                          : popup.tr("tooltip.sourceTab", "Drag to reorder · Right-click for options")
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
                        tabStrip.dragLabel = tabLabel.text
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
            height: Commons.Style.space(28)
            radius: Commons.Style.cornerRadius
            scale: 1.04
            color: tabStrip.dragSelected
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.96)
            border.width: 1
            border.color: Commons.Color.accent

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: tabStrip.dragLabel
              color: tabStrip.dragSelected ? Commons.Color.background : Commons.Color.accent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
              font.bold: true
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
          color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
        }

        Row {
          id: actionButtonsRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Commons.Style.space(6)

          Rectangle {
            id: shuffleBtn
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
              onEntered: popup.showTip(repeatBtn, popup.tr("tooltip.repeat", "Cycle repeat (%1)").arg(popup.repeatMode))
              onExited: popup.hideTip(repeatBtn)
              onClicked: {
                popup.hideTip(repeatBtn)
                popup.runCtl("action", "repeat", ["repeat"])
              }
            }
          }

          Rectangle {
            id: refreshBtn
            width: Commons.Style.space(28); height: Commons.Style.space(28); radius: width / 2
            color: refHover.containsMouse
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
              : "transparent"
            Text {
              id: refreshIcon
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0450}"
              color: (popup.loadingSnap || popup.loadingList)
                ? Commons.Color.accent
                : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall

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

          AlbumArt {
            id: drillArt
            visible: popup.drillMode === "album" && popup.drillAlbumArt !== ""
            width: visible ? Commons.Style.space(26) : 0
            height: Commons.Style.space(26)
            anchors.verticalCenter: parent.verticalCenter
            artUrl: popup.drillAlbumArt
            activeLoad: popup.visible && visible
            cornerRadius: Commons.Style.space(5)
            fallbackIcon: "\u{F0025}"
            fallbackIconColor: Commons.Color.accent
            fallbackIconSize: Commons.Style.font.bodySmall
            borderWidth: 1
            borderColor: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
          }

          Text {
            width: Math.max(
              Commons.Style.space(40),
              parent.width - backBtn.width
                - (drillArt.visible ? drillArt.width + Commons.Style.space(8) : 0)
                - (playAllBtn.visible ? playAllBtn.width + Commons.Style.space(16) : Commons.Style.space(8))
            )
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

      // 3c. Search Bar (Spotify & YouTube tabs)
      Rectangle {
        id: searchBar
        visible: popup.showSearchBar
        width: parent.width
        height: visible ? Commons.Style.space(30) : 0
        radius: Commons.Style.cornerRadius
        color: searchInput.activeFocus
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.09)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
        border.width: 1
        border.color: searchInput.activeFocus
          ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.62)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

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
              ? Commons.Color.accent
              : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
            font.family: Commons.Style.font.family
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
              text: (popup.activeTab === "podcast" && popup.spotifySignedIn)
                ? popup.tr("search.placeholderPodcastSpotify", "Search Podcasts & Spotify…")
                : popup.tr("search.placeholder", "Search %1…").arg(popup.providerLabel(popup.activeTab, popup.activeTab))
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.42)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
            }

            TextInput {
              id: searchInput
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              color: Commons.Color.popups.text
              selectionColor: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.35)
              selectedTextColor: Commons.Color.popups.text
              font.family: Commons.Style.font.family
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
              onAccepted: popup.submitSearch(text)
              Keys.onEscapePressed: function(event) {
                event.accepted = true
                if (popup.contextMenuOpen) popup.closeContextMenu()
                else if (text !== "" || popup.searchActive) popup.clearSearch()
                else popup.close()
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
              ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.16)
              : "transparent"

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0156}"
              color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
              font.family: Commons.Style.font.family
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
            radius: Math.max(4, Commons.Style.cornerRadius - 2)
            anchors.verticalCenter: parent.verticalCenter
            color: goSearchArea.containsMouse
              ? Qt.lighter(Commons.Color.accent, 1.1)
              : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: goSearchArea.containsMouse ? Commons.Color.background : Commons.Color.accent
              font.family: Commons.Style.font.family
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
            model: [
              { id: "all", label: popup.tr("filter.all", "All") },
              { id: "podcast", label: popup.tr("filter.shows", "Shows") },
              { id: "spotify", label: popup.tr("tab.spotify", "Spotify") }
            ]

            delegate: Rectangle {
              required property var modelData
              readonly property bool selected: popup.podcastSearchFilter === modelData.id
              width: pfLabel.implicitWidth + Commons.Style.space(16)
              height: Commons.Style.space(24)
              radius: Commons.Style.cornerRadius
              color: selected
                ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22)
                : (pfHover.containsMouse
                    ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04))
              border.width: selected ? 1 : 0
              border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)

              Text {
                id: pfLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: selected ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.caption
                font.bold: selected
              }

              MouseArea {
                id: pfHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popup.podcastSearchFilter = modelData.id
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
            id: rowDelegate
            required property var modelData
            required property int index

            readonly property string rowKind: ((popup.searchActive || popup.activeTab === "podcast") && !popup.inDrillDown && modelData && modelData.kind)
              ? String(modelData.kind)
              : popup.currentRowKind
            readonly property bool isTrackRow: rowKind === "track"
            readonly property bool hasQuickPlay: rowKind === "playlist" || rowKind === "album"
            readonly property bool hasPodcastSave: popup.activeTab === "podcast" && popup.searchActive && !popup.inDrillDown
            readonly property bool podcastSaved: hasPodcastSave && popup.isPodcastSaved(String(modelData.id || ""))
            readonly property bool isCurrentTrack: popup.activeTab === "queue" && Number(modelData.index) === popup.currentIndex
            readonly property string rowArtUrl: String(modelData.artUrl || "")
            readonly property bool showRowArt: rowArtUrl !== "" && !(isTrackRow && popup.drillMode === "album")

            width: listView.width
            height: Commons.Style.space(42)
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
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                  popup.openRowContextMenu(rowDelegate, mouse.x, mouse.y, rowKind, modelData)
                  return
                }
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
                  popup.openPlaylistTracks(String(modelData.provider || popup.activeTab), String(modelData.id), String(modelData.name))
                }
              }
            }

            Row {
              anchors.fill: parent
              anchors.leftMargin: showRowArt ? Commons.Style.space(8) : Commons.Style.space(12)
              anchors.rightMargin: Commons.Style.space(10)
              spacing: Commons.Style.space(10)

              // Left artwork thumbnail (for tracks/collections with art) or glyph / track number
              Item {
                id: leftSlot
                width: showRowArt ? Commons.Style.space(30) : Commons.Style.space(22)
                height: showRowArt ? Commons.Style.space(30) : Commons.Style.space(22)
                anchors.verticalCenter: parent.verticalCenter

                AlbumArt {
                  anchors.fill: parent
                  visible: showRowArt
                  artUrl: rowArtUrl
                  activeLoad: popup.visible && showRowArt
                  cornerRadius: Commons.Style.space(5)
                  fallbackBackground: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
                  fallbackIcon: isTrackRow ? "\u{F0387}" : (rowKind === "album" ? "\u{F0025}" : "\u{F0CB8}")
                  fallbackIconColor: isCurrentTrack || !isTrackRow
                    ? Commons.Color.accent
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.55)
                  fallbackIconSize: Commons.Style.font.bodySmall
                  borderWidth: 1
                  borderColor: isCurrentTrack
                    ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.65)
                    : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                }

                // Active-track accent overlay on top of the thumbnail
                Rectangle {
                  anchors.fill: parent
                  visible: showRowArt && isCurrentTrack
                  radius: Commons.Style.space(5)
                  color: Qt.rgba(0, 0, 0, 0.48)

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: "\u{F057E}"
                    color: Commons.Color.accent
                    font.family: Commons.Style.font.family
                    font.pixelSize: Commons.Style.font.body
                    font.bold: true
                  }
                }

                Text {
                  anchors.fill: parent
                  visible: !showRowArt
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  textFormat: Text.PlainText
                  text: {
                    if (isCurrentTrack) return "\u{F057E}"
                    if (isTrackRow) return Commons.I18n.formatNumber((popup.activeTab === "queue" ? index : Number(modelData.index)) + 1)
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
              }

              // Main label + subtitle
              Column {
                width: Math.max(Commons.Style.space(60), parent.width - leftSlot.width - rightSlot.width - Commons.Style.space(20))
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

              // Right slot: duration (track), quick Play pill (playlist/album), optional Save button (podcast search), or chevron (artist)
              Item {
                id: rightSlot
                width: {
                  if (hasPodcastSave) {
                    if (isTrackRow) return Math.max(Commons.Style.space(36), durText.implicitWidth) + Commons.Style.space(34)
                    return Commons.Style.space(62)
                  }
                  return isTrackRow ? Math.max(Commons.Style.space(36), durText.implicitWidth) : Commons.Style.space(30)
                }
                height: Commons.Style.space(28)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  id: durText
                  visible: isTrackRow
                  anchors.right: hasPodcastSave ? podSaveBtn.left : parent.right
                  anchors.rightMargin: hasPodcastSave ? Commons.Style.space(8) : 0
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: isTrackRow ? String(modelData.duration || "") : ""
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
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
                        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.22))
                    : (podSaveArea.containsMouse
                        ? Commons.Color.accent
                        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10))

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: podcastSaved ? "\u{F012C}" : "\u{F0415}"
                    color: podcastSaved
                      ? (podSaveArea.containsMouse ? Commons.Color.urgent : Commons.Color.accent)
                      : (podSaveArea.containsMouse ? Commons.Color.background : Commons.Color.popups.text)
                    font.family: Commons.Style.font.family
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
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.52)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.subtitle
                }

                Rectangle {
                  id: quickPlayBtn
                  visible: hasQuickPlay
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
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

        // Brief floating confirmation pill for right-click queue actions
        Rectangle {
          id: toastPill
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Commons.Style.space(6)
          width: Math.min(parent.width - Commons.Style.space(24), toastLabel.implicitWidth + Commons.Style.space(20))
          height: Commons.Style.space(26)
          radius: Commons.Style.cornerRadius
          visible: opacity > 0.01
          opacity: popup.toastText !== "" ? 1 : 0
          color: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.96)
          border.width: 1
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)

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
            color: Commons.Color.accent
            font.family: Commons.Style.font.family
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
        width: Math.min(card.width - pad * 2, Commons.Style.space(216))
        height: Math.min(maxMenuHeight, contextMenuCol.implicitHeight + Commons.Style.space(12))
        x: Math.max(pad, Math.min(popup.contextMenuAnchorX, card.width - width - pad))
        y: {
          var below = popup.contextMenuAnchorY
          if (below + height + pad <= card.height) return Math.max(pad, below)
          return Math.max(pad, popup.contextMenuAnchorY - height)
        }
        radius: Commons.Style.cornerRadius
        clip: true
        color: Qt.rgba(
          Commons.Color.popups.background.r,
          Commons.Color.popups.background.g,
          Commons.Color.popups.background.b,
          0.98
        )
        border.width: 1
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.45)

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
                  color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)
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
                    Commons.Color.popups.text.r,
                    Commons.Color.popups.text.g,
                    Commons.Color.popups.text.b,
                    menuEntry.kind === "header" ? 0.55 : 0.45
                  )
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                  font.bold: menuEntry.kind === "header"
                }

                Rectangle {
                  visible: menuEntry.kind === "action"
                  anchors.fill: parent
                  radius: Math.max(4, Commons.Style.cornerRadius - 2)
                  color: menuActionArea.containsMouse
                    ? (menuEntry.modelData.danger
                        ? Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.22)
                        : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18))
                    : (menuEntry.modelData.active
                        ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.12)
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
                      width: Commons.Style.space(14)
                      horizontalAlignment: Text.AlignHCenter
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: String(menuEntry.modelData.icon || "")
                      color: menuEntry.modelData.danger
                        ? (menuActionArea.containsMouse ? Commons.Color.urgent : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.85))
                        : ((menuActionArea.containsMouse || menuEntry.modelData.active) ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.78))
                      font.family: Commons.Style.font.family
                      font.pixelSize: Commons.Style.font.bodySmall
                    }

                    Text {
                      width: Math.max(Commons.Style.space(40), parent.width - Commons.Style.space(22))
                      anchors.verticalCenter: parent.verticalCenter
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: String(menuEntry.modelData.label || "")
                      color: menuEntry.modelData.danger && menuActionArea.containsMouse
                        ? Commons.Color.urgent
                        : ((menuActionArea.containsMouse || menuEntry.modelData.active) ? Commons.Color.accent : Commons.Color.popups.text)
                      font.family: Commons.Style.font.family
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
      radius: Math.max(4, Commons.Style.cornerRadius - 2)
      color: Commons.Color.tooltip.background
      border.width: 1
      border.color: Qt.rgba(Commons.Color.tooltip.border.r, Commons.Color.tooltip.border.g, Commons.Color.tooltip.border.b, 0.35)
      visible: opacity > 0.01

      property real tipShown: popup.tipVisible && popup.tipText !== "" && !popup.contextMenuOpen && !tabStrip.dragActive ? 1 : 0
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
        color: Commons.Color.tooltip.text
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
      }
    }
  }
}
