import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Bar icon that opens a filterable list of Italian web radios. The directory
// is fetched only when the panel opens and the saved copy is missing or older
// than a day. The left column is the player and favorites. The right column
// is the filters and the station list. A click asks radio-player to play the
// stream in one sandboxed mpv. The player pauses and resumes that stream.
// Logos are local files from radio-icon, after the public-address check.
Panel {
  id: root
  moduleName: "impero365.radio-italia"
  ipcTarget: "impero365.radio-italia"
  // This panel owns the handler so start/stop and next-favorite can share it
  // with open and close. A second handler for the same target is ignored.
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  ShellIpc {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function power(): string { return root.power() }
    function next(): string { return root.nextFavorite() }
  }

  readonly property string radioGlyph: "󰐹"
  readonly property string starOnGlyph: String.fromCodePoint(0xF04CE)
  readonly property string starOffGlyph: String.fromCodePoint(0xF04D2)
  readonly property string playGlyph: String.fromCodePoint(0xF040A)
  readonly property string pauseGlyph: String.fromCodePoint(0xF03E4)
  readonly property string cacheDir: {
    var home = String(Quickshell.env("HOME") || "")
    if (home.charAt(0) !== "/" || home.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(home)) return ""
    return home + "/.cache/impero365.radio-italia"
  }
  readonly property string cachePath: cacheDir !== "" ? cacheDir + "/stations.json" : ""
  readonly property string stateDir: {
    var home = String(Quickshell.env("HOME") || "")
    if (home.charAt(0) !== "/" || home.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(home)) return ""
    var state = String(Quickshell.env("XDG_STATE_HOME") || "")
    var base = home + "/.local/state"
    if (state.charAt(0) === "/" && state.indexOf("..") === -1 && !/[\u0000-\u001F\s]/.test(state))
      base = state.replace(/\/+$/, "")
    return base + "/impero365.radio-italia"
  }
  readonly property string favoritesPath: stateDir !== "" ? stateDir + "/favorites.json" : ""
  readonly property string playerPath: {
    var text = Qt.resolvedUrl("radio-player").toString()
    if (text.indexOf("file://") !== 0) return ""
    var path = decodeURIComponent(text.slice(7))
    if (path.charAt(0) !== "/" || path.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(path)) return ""
    return path
  }
  readonly property string iconTool: {
    var text = Qt.resolvedUrl("radio-icon").toString()
    if (text.indexOf("file://") !== 0) return ""
    var path = decodeURIComponent(text.slice(7))
    if (path.charAt(0) !== "/" || path.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(path)) return ""
    return path
  }
  readonly property string iconMapPath: cacheDir !== "" ? cacheDir + "/icons.json" : ""
  readonly property string manifestPath: {
    var text = Qt.resolvedUrl("manifest.json").toString()
    if (text.indexOf("file://") !== 0) return ""
    var path = decodeURIComponent(text.slice(7))
    if (path.charAt(0) !== "/" || path.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(path)) return ""
    return path
  }
  property string pluginVersion: ""
  property var iconFiles: ({})
  // radio-player rewrites this on every command. A reloaded bar icon has no
  // memory of the station, so it reads the file instead of waiting for a click.
  readonly property string playbackPath: {
    var runtime = String(Quickshell.env("XDG_RUNTIME_DIR") || "")
    if (runtime.charAt(0) !== "/" || runtime.indexOf("..") !== -1 || /[\u0000-\u001F\s]/.test(runtime)) return ""
    return runtime.replace(/\/+$/, "") + "/impero365.radio-italia/playback.json"
  }
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.45)
  // Brighter than list text, in the theme accent hue, so the station in the
  // player reads at a glance. A light panel uses a darker shade of that hue.
  readonly property color playingTitleColor: {
    var bg = Commons.Color.background
    var dark = (bg.r * 0.2126 + bg.g * 0.7152 + bg.b * 0.0722) < 0.5
    var hue = Commons.Color.accent.hslHue
    return dark ? Qt.hsla(hue, 0.55, 0.90, 1) : Qt.hsla(hue, 0.65, 0.28, 1)
  }
  // Title ink stays on the accent hue and steps a little toward the neighbors
  // so the wordmark reads in color without leaving the active theme.
  readonly property bool titleOnDark: {
    var bg = Commons.Color.background
    return (bg.r * 0.2126 + bg.g * 0.7152 + bg.b * 0.0722) < 0.5
  }
  function titleColorAt(offset) {
    var hue = Commons.Color.accent.hslHue + offset
    hue = hue - Math.floor(hue)
    return titleOnDark ? Qt.hsla(hue, 0.72, 0.70, 1) : Qt.hsla(hue, 0.78, 0.36, 1)
  }
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color hoverFill: bar ? Style.hoverFillFor(foreground, Commons.Color.accent) : "transparent"
  readonly property color selectedFill: bar ? Style.selectedFillFor(foreground, Commons.Color.accent) : "transparent"

  property var stations: []
  property double fetchedAt: 0
  property bool cacheReady: false
  property string query: ""
  property string regionQuery: ""
  property var favorites: []
  property bool favoritesReady: false
  property bool favoritesDirty: false
  property string pendingFavorites: ""
  readonly property var favoriteMark: {
    var mark = {}
    var rows = favorites
    for (var i = 0; i < rows.length; i++) mark[rows[i].id] = true
    return mark
  }
  readonly property var shownFavorites: Model.resolveFavorites(favorites, stations)
  // Each row is as tall as its own name and region. Text wraps onto full
  // lines and is not cut off.
  readonly property real entryActionSize: Math.round(Math.max(Style.space(22), Style.font.icon + Style.spacing.sm * 2)) | 1
  property int selectedIndex: 0
  property bool wheelScrolling: false
  property real lastCursorMs: 0
  property bool fetchBusy: false
  property bool loadFailed: false
  property int hostIndex: 0
  property string pendingCache: ""

  property string playingId: ""
  property string playingName: ""
  // Station from the latest click. An older start's status is ignored.
  property string requestedId: ""
  // "favorites" or "stations": the list the station was started from. The
  // loader shows on that list's row only.
  property string playSource: ""
  property int playerSeq: -1
  // Kept after stop, so the start key can play this station again.
  property var lastStation: null
  // Same directory row the lists use, so the player can show its icon and region.
  readonly property var playingStation: Model.findStation(stations, favorites, playingId)
  readonly property string playingIcon: playingStation && playingStation.icon ? playingStation.icon : ""
  // radio-icon saves a logo only after the public-address check. The image
  // widgets load that file, never the directory URL.
  function localIcon(remote) {
    var name = remote && iconFiles ? iconFiles[remote] : ""
    return Model.iconFileUrl(cacheDir, name || "")
  }
  function queueIcons() {
    if (!opened || !iconTool || cacheDir === "") return
    if (iconProc.running) {
      iconProc.again = true
      return
    }
    iconProc.again = false
    iconProc.command = [iconTool, cacheDir, favoritesPath]
    iconProc.running = true
  }
  readonly property string playingRegion: playingStation && playingStation.region ? playingStation.region : ""
  property bool paused: false
  property bool playerActive: false
  // True from the click until this station's stream is actually open.
  property bool connecting: false
  property real connectingPhase: 0
  property bool playbackError: false
  property string playerReason: ""
  property int volume: 100
  // The level the bar last asked for. Status replies are ignored until one matches it.
  property int volumeTarget: -1
  property bool volumeDragging: false

  readonly property var filtered: Model.filterStations(stations, query, regionQuery)
  readonly property string statusText: {
    if (fetchBusy && stations.length === 0) return strings.t("panel.loading")
    if (loadFailed && stations.length === 0) return strings.t("panel.failed")
    if (stations.length > 0 && filtered.length === 0) return strings.t("panel.none")
    if (playbackError && playerReason === "no-player") return strings.t("panel.noPlayer")
    if (playbackError) return strings.t("panel.playbackFailed")
    if (stations.length === 0) return ""
    return strings.tn("panel.count", filtered.length).arg(Commons.I18n.formatNumber(filtered.length))
  }
  readonly property string tooltipText: Model.tooltipText(
    playingName,
    strings.t("tooltip.idle"),
    strings.t("tooltip.playing")
  )

  function applyCache(raw) {
    var parsed = Model.parseCache(raw)
    if (parsed.stations.length === 0) return
    stations = parsed.stations
    fetchedAt = parsed.fetchedAt
  }

  function refreshIfStale() {
    if (!cacheReady || fetchBusy) return
    if (stations.length > 0 && !Model.cacheIsStale(fetchedAt, Date.now())) return
    refreshDirectory()
  }

  function refreshDirectory() {
    if (fetchBusy) return
    hostIndex = 0
    startFetch()
  }

  function startFetch() {
    var command = Model.fetchCommand(hostIndex)
    if (!command.length) {
      fetchBusy = false
      loadFailed = stations.length === 0
      return
    }
    fetchBusy = true
    loadFailed = false
    fetchProc.output = ""
    fetchProc.command = command
    fetchProc.running = true
  }

  function acceptFetch(raw) {
    var parsed = Model.parseDirectory(raw)
    if (parsed.length > 0) {
      stations = parsed
      fetchedAt = Date.now()
      fetchBusy = false
      loadFailed = false
      saveCache()
      return
    }
    hostIndex += 1
    if (Model.fetchCommand(hostIndex).length > 0) {
      startFetch()
      return
    }
    fetchBusy = false
    loadFailed = stations.length === 0
  }

  function isFavorite(id) {
    return favoriteMark[id] === true
  }

  function toggleFavorite(station) {
    favoritesDirty = true
    favorites = Model.toggleFavorite(favorites, station)
    saveFavorites()
  }

  function moveFavorite(from, to) {
    favoritesDirty = true
    favorites = Model.moveFavorite(favorites, from, to)
    saveFavorites()
  }

  function saveFavorites() {
    if (favoritesPath === "") return
    pendingFavorites = Model.favoritesPayload(favorites)
    if (!stateMkdir.running) stateMkdir.running = true
  }

  function syncFavoriteSnapshots() {
    if (lastStation && lastStation.id) rememberStation(lastStation.id, lastStation.name)
    if (!favoritesReady || favorites.length === 0) return
    var next = Model.resolveFavorites(favorites, stations)
    if (Model.favoritesPayload(next) === Model.favoritesPayload(favorites)) return
    favorites = next
    saveFavorites()
  }

  function saveCache() {
    if (cachePath === "") return
    var payload = Model.cachePayload(stations, fetchedAt)
    if (!payload) return
    pendingCache = payload
    if (!mkdirProc.running) mkdirProc.running = true
  }

  function focusFilter() {
    var field = panel.loadedContent ? panel.loadedContent.filterField : null
    if (field) field.forceActiveFocus()
  }

  function handleFieldKey(event) {
    var plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
    if (event.key === Qt.Key_Down) {
      moveCursor(1)
      event.accepted = true
    } else if (event.key === Qt.Key_Up) {
      moveCursor(-1)
      event.accepted = true
    } else if (plain && event.key === Qt.Key_PageDown) {
      moveByPage(1)
      event.accepted = true
    } else if (plain && event.key === Qt.Key_PageUp) {
      moveByPage(-1)
      event.accepted = true
    } else if (plain && event.key === Qt.Key_Home) {
      moveToEdge(false)
      event.accepted = true
    } else if (plain && event.key === Qt.Key_End) {
      moveToEdge(true)
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      activateCursor()
      event.accepted = true
    } else if (event.key === Qt.Key_Escape) {
      close()
      event.accepted = true
    }
  }

  function moveCursor(delta) {
    var now = Date.now()
    var gap = lastCursorMs === 0 ? 1000 : now - lastCursorMs
    lastCursorMs = now
    // A held arrow repeats much faster than a separate press. Treat that
    // like the wheel: scroll, and do not keep a highlight on a flying row.
    if (gap < 80) {
      noteWheelScroll()
      if (panel.loadedContent) panel.loadedContent.scrollByRows(delta)
      return
    }
    wheelScrolling = false
    pointerGate.reset()
    var count = filtered.length
    if (count === 0) {
      selectedIndex = -1
      return
    }
    if (selectedIndex < 0) {
      var visible = panel.loadedContent ? panel.loadedContent.indexAtEdge(delta < 0) : -1
      selectedIndex = visible >= 0 ? visible : (delta > 0 ? 0 : count - 1)
    } else {
      selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + delta))
    }
    if (panel.loadedContent) panel.loadedContent.revealSelection()
  }

  // One press moves about a viewport and keeps the target row highlighted.
  function moveByPage(direction) {
    var count = filtered.length
    if (count === 0) {
      selectedIndex = -1
      return
    }
    wheelScrolling = false
    pointerGate.reset()
    lastCursorMs = 0
    var page = panel.loadedContent ? panel.loadedContent.pageStride() : 1
    var origin = selectedIndex
    if (origin < 0 && panel.loadedContent)
      origin = panel.loadedContent.indexAtEdge(direction < 0)
    if (origin < 0) origin = direction > 0 ? 0 : count - 1
    selectedIndex = Math.max(0, Math.min(count - 1, origin + direction * page))
    if (panel.loadedContent) panel.loadedContent.revealSelection()
  }

  function moveToEdge(toEnd) {
    var count = filtered.length
    if (count === 0) {
      selectedIndex = -1
      return
    }
    wheelScrolling = false
    pointerGate.reset()
    lastCursorMs = 0
    selectedIndex = toEnd ? count - 1 : 0
    if (panel.loadedContent) panel.loadedContent.revealSelection()
  }

  function noteWheelScroll() {
    wheelScrolling = true
    pointerGate.reset()
    if (selectedIndex !== -1) selectedIndex = -1
    wheelIdle.restart()
  }

  function activateCursor() {
    if (selectedIndex < 0 || selectedIndex >= filtered.length) return
    toggleStation(filtered[selectedIndex], "stations")
  }

  function applyPlayerStatus(raw, failed, fromCommand) {
    var status = Model.parsePlayerStatus(raw)
    // A finished command answers the latest click, whatever it printed. A
    // crashed command must not leave later status updates ignored.
    if (fromCommand) root.requestedId = ""
    if (status && status.seq !== null && root.playerSeq > status.seq) return
    if (status && !fromCommand && root.requestedId && status.id !== root.requestedId) return
    if (status && status.seq !== null) root.playerSeq = status.seq
    if (status && status.volume !== null && !volumeDragging) {
      if (volumeTarget < 0 || status.volume === volumeTarget) {
        volumeTarget = -1
        volume = status.volume
      }
    }
    if (!status) {
      if (failed) {
        playbackError = true
        playerReason = "playback"
        playerActive = false
        connecting = false
      }
      return
    }
    if (!status.running && !status.error) {
      playingId = ""
      playingName = ""
      paused = false
      playerActive = false
      connecting = false
      playbackError = false
      playerReason = ""
      return
    }
    if (status.id) {
      playingId = status.id
      root.rememberStation(status.id, status.name)
    }
    if (status.name) playingName = status.name
    paused = status.paused
    playerActive = status.running && !status.error && (!status.idle || status.starting)
    connecting = playerActive && status.starting === true
    playbackError = status.error || (failed && !playerActive)
    playerReason = playbackError ? (status.reason || "playback") : ""
  }

  // env holds the station for play. Arguments are visible to every local
  // user, so the stream URL does not go there.
  function runPlayer(args, env) {
    if (!playerPath || !args || args.length === 0) {
      playbackError = true
      playerReason = "no-player"
      playerActive = false
      connecting = false
      return
    }
    if (playerAction.running) {
      // A second click on a station that has not started yet would toggle
      // the old one. The queued play stays, so the newer station starts.
      var queued = playerAction.queued
      if (args[1] === "toggle" && queued && queued.args[1] === "play") return
      playerAction.queued = { args: args, env: env || ({}) }
      return
    }
    playerAction.output = ""
    playerAction.errorOutput = ""
    playerAction.environment = env || ({})
    playerAction.command = args
    playerAction.running = true
  }

  function previewVolume(level) {
    var next = Math.max(0, Math.min(100, Math.round(level)))
    volumeTarget = next
    volume = next
    volumeSend.restart()
  }

  function commitVolume() {
    volumeSend.stop()
    if (!playerPath) return
    var next = Math.max(0, Math.min(100, Math.round(volume)))
    if (volumeProc.running) {
      volumeProc.pending = next
      return
    }
    volumeProc.pending = -1
    volumeProc.output = ""
    volumeProc.command = [playerPath, "volume", String(next)]
    volumeProc.running = true
  }

  // An idle session makes the first click a loadfile, not a sandbox start.
  // A session that is already up is kept, so this is cheap on later opens.
  function warmPlayer() {
    if (!playerPath || playerActive || warmProc.running) return
    warmProc.command = [playerPath, "warm"]
    warmProc.running = true
  }

  function refreshStatus() {
    if (!playerPath || playerAction.running || statusProc.running) return
    statusProc.output = ""
    statusProc.command = [playerPath, "status"]
    statusProc.running = true
  }

  function rememberStation(id, name) {
    var found = Model.findStation(stations, favorites, id)
    if (found) {
      lastStation = found
      return
    }
    if (lastStation && lastStation.id === id && lastStation.stream) return
    if (id) lastStation = { id: id, name: name || "", stream: "" }
  }

  function playStation(station, source) {
    if (!station) return false
    var resolved = Model.findStation(stations, favorites, station.id) || station
    if (!Model.streamUrl(resolved.stream)) {
      playbackError = true
      playerReason = "playback"
      return false
    }
    playbackError = false
    playerReason = ""
    paused = false
    playerActive = true
    connecting = true
    playingId = resolved.id
    playingName = resolved.name
    requestedId = resolved.id
    lastStation = resolved
    playSource = source === "favorites" || (isFavorite(resolved.id) && source !== "stations") ? "favorites" : "stations"
    runPlayer([playerPath, "play"], {
      RADIO_STATION_ID: resolved.id,
      RADIO_STATION_NAME: resolved.name,
      RADIO_STATION_URL: resolved.stream
    })
    return true
  }

  // Stop a running player, including while it is paused. Start the last
  // station, or the first favorite when nothing has played yet.
  function power() {
    if (playerActive) {
      playerActive = false
      connecting = false
      paused = false
      runPlayer([playerPath, "stop"])
      return "stopped"
    }
    var station = lastStation
    if (station && station.id) {
      var live = Model.findStation(stations, favorites, station.id)
      if (live) station = live
    }
    if (!station || !Model.streamUrl(station.stream)) {
      var saved = shownFavorites
      station = saved && saved.length ? saved[0] : null
    }
    return playStation(station) ? "started" : "no-station"
  }

  // The favorite after the one that is playing. The row after the last is
  // the first. A station that is not a favorite starts at the first.
  function nextFavorite() {
    var rows = shownFavorites || []
    if (!rows.length) return "no-favorites"
    var current = playingId || (lastStation && lastStation.id) || ""
    return playStation(Model.nextInCircle(rows, current), "favorites") ? "ok" : "no-station"
  }

  function toggleStation(station, source) {
    if (!station) return
    if (station.id === playingId && playerActive) {
      togglePause()
      return
    }
    playStation(station, source)
  }

  function togglePause() {
    if (!playerActive) {
      if (selectedIndex >= 0 && selectedIndex < filtered.length)
        toggleStation(filtered[selectedIndex], "stations")
      return
    }
    runPlayer([playerPath, "toggle"])
  }

  onQueryChanged: {
    pointerGate.reset()
    selectedIndex = filtered.length > 0 ? 0 : -1
  }
  onRegionQueryChanged: {
    pointerGate.reset()
    selectedIndex = filtered.length > 0 ? 0 : -1
  }
  onFilteredChanged: {
    if (selectedIndex >= filtered.length) selectedIndex = filtered.length > 0 ? 0 : -1
  }
  onStationsChanged: syncFavoriteSnapshots()
  Component.onCompleted: refreshStatus()
  onOpenedChanged: {
    if (!opened) return
    panel.ensureContent()
    refreshIfStale()
    refreshStatus()
    warmPlayer()
    Qt.callLater(focusFilter)
    queueIcons()
  }

  FileView {
    id: cacheFile
    path: root.cachePath
    printErrors: false
    watchChanges: false
    onLoaded: {
      root.applyCache(text())
      root.cacheReady = true
      if (root.opened) root.refreshIfStale()
    }
    onLoadFailed: {
      root.cacheReady = true
      if (root.opened) root.refreshIfStale()
    }
  }

  FileView {
    id: playbackFile
    path: root.playbackPath
    watchChanges: true
    printErrors: false
    onLoaded: root.applyPlayerStatus(text(), false)
    onFileChanged: reload()
  }

  FileView {
    id: favoritesFile
    path: root.favoritesPath
    printErrors: false
    watchChanges: false
    onLoaded: {
      if (!root.favoritesDirty) root.favorites = Model.parseFavorites(text())
      root.favoritesReady = true
      root.syncFavoriteSnapshots()
    }
    onLoadFailed: {
      root.favoritesReady = true
      root.syncFavoriteSnapshots()
    }
  }

  Process {
    id: stateMkdir
    command: ["mkdir", "-p", "--", root.stateDir]
    onExited: function(code) {
      if (code !== 0 || root.pendingFavorites === "" || root.favoritesPath === "") return
      favoritesFile.setText(root.pendingFavorites)
      root.pendingFavorites = ""
      Qt.callLater(root.queueIcons)
    }
  }

  Process {
    id: mkdirProc
    command: ["mkdir", "-p", "--", root.cacheDir]
    onExited: function(code) {
      if (code !== 0 || root.pendingCache === "" || root.cachePath === "") return
      cacheFile.setText(root.pendingCache)
      root.pendingCache = ""
      Qt.callLater(root.queueIcons)
    }
  }

  Process {
    id: fetchProc
    property string output: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: fetchProc.output = text
    }
    // The next host starts only from here. Starting it while this curl is
    // still running would be ignored. The collector writes after this signal.
    onExited: function() {
      Qt.callLater(function() {
        var raw = fetchProc.output
        fetchProc.output = ""
        root.acceptFetch(raw)
      })
    }
  }

  FileView {
    id: manifestFile
    path: root.manifestPath
    printErrors: false
    watchChanges: true
    onLoaded: root.pluginVersion = Model.pluginVersion(text())
    onFileChanged: reload()
  }

  FileView {
    id: iconMapFile
    path: root.iconMapPath
    watchChanges: true
    printErrors: false
    onLoaded: root.iconFiles = Model.parseIconMap(text())
    onFileChanged: reload()
  }

  Process {
    id: iconProc
    property bool again: false
    onExited: function() {
      iconMapFile.reload()
      if (!iconProc.again) return
      iconProc.again = false
      Qt.callLater(root.queueIcons)
    }
  }

  Timer {
    interval: 300
    repeat: true
    running: iconProc.running && root.iconMapPath !== ""
    onTriggered: iconMapFile.reload()
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.opened && !playerAction.running && !statusProc.running
    onTriggered: root.refreshStatus()
  }

  Timer {
    id: volumeSend
    interval: 80
    onTriggered: root.commitVolume()
  }

  Process {
    id: playerAction
    property var queued: null
    property string output: ""
    property string errorOutput: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: playerAction.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: playerAction.errorOutput = text
    }
    onExited: function(code) {
      var queued = playerAction.queued
      var failed = code !== 0
      playerAction.queued = null
      // The collector writes the output after this signal. Apply it on the next turn.
      // A queued station is the newer click, so this command's status is skipped.
      Qt.callLater(function() {
        if (queued) {
          root.runPlayer(queued.args, queued.env)
          return
        }
        root.applyPlayerStatus(playerAction.output, failed, true)
      })
    }
  }

  Process {
    id: statusProc
    property string output: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        statusProc.output = text
        if (!playerAction.running) root.applyPlayerStatus(text, false)
      }
    }
    onExited: function(code) {
      var failed = code !== 0
      Qt.callLater(function() {
        if (!playerAction.running && (failed || statusProc.output !== ""))
          root.applyPlayerStatus(statusProc.output, failed)
      })
    }
  }

  // Its output is not applied. The status poll reports the session.
  Process {
    id: warmProc
  }

  Process {
    id: volumeProc
    property int pending: -1
    property string output: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: volumeProc.output = text
    }
    onExited: function(code) {
      var pending = volumeProc.pending
      var output = volumeProc.output
      volumeProc.pending = -1
      Qt.callLater(function() {
        if (pending >= 0) {
          root.volume = pending
          root.volumeTarget = pending
          root.commitVolume()
          return
        }
        if (output !== "") root.applyPlayerStatus(output, code !== 0)
      })
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  PointerMoveGate { id: pointerGate }

  Timer {
    id: wheelIdle
    interval: 180
    onTriggered: root.wheelScrolling = false
  }

  NumberAnimation on connectingPhase {
    from: 0
    to: Math.PI * 2
    duration: Style.duration(900)
    loops: Animation.Infinite
    running: root.connecting && Style.duration(1) > 0
  }

  // Three dim circles. One shared phase walks the bright spot left to right.
  // With animations off the dots stay at a steady dim opacity.
  component ConnectingDots: Row {
    id: dots
    property bool shown: false

    spacing: Style.space(3)
    visible: shown
    Repeater {
      model: 3
      delegate: Rectangle {
        required property int index
        width: Style.space(4)
        height: width
        radius: width / 2
        color: root.foreground
        opacity: {
          if (Style.duration(1) === 0) return 0.4
          var wave = Math.sin(root.connectingPhase - index * 0.9)
          return 0.18 + 0.82 * Math.pow(Math.max(0, wave), 1.4)
        }
      }
    }
  }

  component FilterField: Item {
    id: box

    property string placeholder: ""
    property alias editor: field
    signal edited(string value)

    implicitHeight: field.implicitHeight

    TextField {
      id: field
      anchors.fill: parent
      placeholderText: box.placeholder
      foreground: root.foreground
      accent: Commons.Color.accent
      font.family: root.fontFamily
      rightPadding: horizontalPadding + clearButton.implicitWidth
      onTextChanged: box.edited(text)
      Keys.onPressed: function(event) { root.handleFieldKey(event) }
    }

    PanelActionButton {
      id: clearButton
      anchors.right: parent.right
      anchors.rightMargin: Style.space(3)
      anchors.verticalCenter: parent.verticalCenter
      z: 1
      visible: field.text !== ""
      iconText: "󰅖"
      tooltipText: strings.t("panel.clear")
      foreground: root.foreground
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      size: Style.space(18)
      onClicked: {
        field.text = ""
        field.forceActiveFocus()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.radioGlyph
    tooltipText: root.tooltipText
    active: root.playerActive && !root.paused
    activeColor: "#f5c518"
    onPressed: root.toggle()
  }

  // A notch or a trackpad tick moves about three times as far as the shell
  // default, so a long list does not crawl. Lifting two fingers off the
  // trackpad lets the list glide on and slow down, as a flick does.
  component ListWheel: WheelHandler {
    id: wheel
    required property Flickable list
    signal scrolled()
    // Content speed in px/s, positive toward the top, as flick() takes it.
    property real velocity: 0
    property real lastMs: 0
    // Some setups never report the fingers lifting. A pause in the stream
    // stands in for it until a real end has been seen.
    property bool sawEnd: false
    property Timer releaseTimer: Timer {
      interval: 120
      onTriggered: wheel.release(true)
    }
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

    // Fingers that rested before lifting do not glide. The pause fallback
    // fires after that rest by design, so it skips the check.
    function release(paused) {
      releaseTimer.stop()
      var v = velocity
      velocity = 0
      if (!paused && Date.now() - lastMs > 100) return
      if (Math.abs(v) <= 50) return
      // The lift event still reaches the list after this handler, and the
      // list's own gesture end cancels a running flick. Start it after that.
      Qt.callLater(function() { list.flick(0, v) })
    }

    onWheel: function(event) {
      // A mouse wheel has no phase. A trackpad gesture does.
      var gesture = event.phase !== Qt.NoScrollPhase
      // Claim every part of a gesture, so the list does not scroll it too.
      if (gesture) event.accepted = true
      if (gesture && event.phase === Qt.ScrollEnd) {
        sawEnd = true
        release()
        return
      }
      if (gesture && event.phase === Qt.ScrollBegin) {
        releaseTimer.stop()
        list.cancelFlick()
        velocity = 0
        lastMs = 0
      }
      // Resting fingers send nothing, so the first event of a swipe during a
      // glide stands in for touching down, in any direction or none: it stops
      // the glide and is not scrolled. The rest of the swipe scrolls from there.
      if (gesture && list.flicking) {
        list.cancelFlick()
        velocity = 0
        lastMs = Date.now()
        return
      }
      // A trackpad also reports whole pixels, which round slow motion to
      // 0 and 1. Its angle is about 12 times finer and keeps those steps.
      var dy = gesture ? event.angleDelta.y / 12
             : event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 8
      if (dy === 0)
        return
      list.cancelFlick()
      scrolled()
      var step = dy * 3.4
      var maxY = Math.max(0, list.contentHeight - list.height)
      list.contentY = Math.max(0, Math.min(maxY, list.contentY - step))
      event.accepted = true
      if (!gesture) {
        velocity = 0
        return
      }
      var now = Date.now()
      var dt = now - lastMs
      lastMs = now
      // A quick swipe can arrive as one event and then the lift, so the
      // first event of a swipe counts as one frame of about 20 ms. Later
      // gaps are clamped so one late or bunched event does not skew it.
      var fresh = dt >= 100
      var v = step * 1000 / (fresh ? 20 : Math.max(8, Math.min(40, dt)))
      velocity = fresh || velocity === 0 ? v : velocity * 0.6 + v * 0.4
      if (!sawEnd) releaseTimer.restart()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(860))
    contentHeight: panel.fittedContentHeight(panel.loadedContent ? panel.loadedContent.implicitHeight : Style.space(720))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias filterField: nameFilter.editor

      function revealSelection() {
        if (root.selectedIndex < 0) return
        stationList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
      }

      function indexAtEdge(fromEnd) {
        var y = fromEnd ? stationList.contentY + stationList.height - 2 : stationList.contentY + 2
        var item = stationList.itemAt(4, y)
        return item && item.index >= 0 ? item.index : -1
      }

      function pageStride() {
        var top = indexAtEdge(false)
        var bottom = indexAtEdge(true)
        if (top < 0 || bottom < top) return 1
        return Math.max(1, bottom - top + 1)
      }

      function scrollByRows(delta) {
        var sample = stationList.itemAt(4, stationList.contentY + 4)
        var step = (sample && sample.height > 0 ? sample.height : Style.space(36)) + stationList.spacing
        var maxY = Math.max(0, stationList.contentHeight - stationList.height)
        stationList.contentY = Math.max(0, Math.min(maxY, stationList.contentY + delta * step))
      }
      anchors.fill: parent
      implicitHeight: Style.space(720)
      blocked: nameFilter.editor.activeFocus || regionFilter.editor.activeFocus
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveCursor(dy)
      }
      // The catcher sees keys before a focused filter, and it does not use
      // Page Up, Page Down, Home, or End. Handle them here when the filter
      // does not already have the event.
      Component.onCompleted: {
        Keys.pressed.connect(function(event) {
          if (nameFilter.editor.activeFocus || regionFilter.editor.activeFocus) return
          root.handleFieldKey(event)
        })
      }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        anchors.fill: parent
        spacing: Style.space(8)

        Item {
          width: parent.width
          implicitHeight: titleRow.implicitHeight
          height: implicitHeight

          Row {
            id: titleRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(8)

            Text {
              id: titleText
              textFormat: Text.PlainText
              text: strings.t("panel.title")
              color: root.titleColorAt(0)
              font.family: "Adwaita Sans"
              font.pixelSize: Math.round(Style.font.display * 0.8)
              font.weight: 600
            }

            Text {
              visible: root.pluginVersion !== ""
              anchors.baseline: titleText.baseline
              textFormat: Text.PlainText
              text: root.pluginVersion
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.weight: 500
            }
          }
        }

        Row {
          id: columns
          width: parent.width
          height: Math.max(0, parent.height - y)
          spacing: Style.space(16)

          Item {
            id: leftCol
            width: Style.space(320)
            height: parent.height

            BorderSurface {
              id: playerCard
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: playerFace.height + playerStack.spacing + volumeRow.height + playerCard.contentTopInset + playerCard.contentBottomInset
              radius: Style.cornerRadius
              color: "transparent"
              borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)
              padding: Style.space(8)

              Column {
                id: playerStack
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: playerCard.contentLeftInset
                anchors.rightMargin: playerCard.contentRightInset
                anchors.topMargin: playerCard.contentTopInset
                spacing: Style.space(8)

                Item {
                  id: playerFace
                  width: parent.width
                  // The station row stays as tall as the name and region filters.
                  implicitHeight: nameFilter.implicitHeight + stationColumn.spacing + regionFilter.implicitHeight
                  height: implicitHeight

                Item {
                  id: playerIcon
                  width: Style.space(28)
                  height: Style.space(28)
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  implicitWidth: width
                  implicitHeight: height

                  Loader {
                    id: playerLogo
                    anchors.fill: parent
                    active: root.localIcon(root.playingIcon) !== ""
                    sourceComponent: SizedImage {
                      anchors.fill: parent
                      asynchronous: true
                      url: root.localIcon(root.playingIcon)
                    }
                    readonly property bool shown: item && item.status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: !playerLogo.shown
                    textFormat: Text.PlainText
                    text: root.radioGlyph
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.heading
                  }
                }

                Item {
                  id: playerNames
                  anchors.left: playerIcon.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: playButton.left
                  anchors.rightMargin: Style.space(8)
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  clip: true

                  Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(1)
                    visible: root.playingName !== ""

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      wrapMode: Text.Wrap
                      maximumLineCount: 2
                      elide: Text.ElideRight
                      text: root.playingStation && root.playingStation.name ? root.playingStation.name : root.playingName
                      color: root.playingTitleColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.title
                    }

                    Text {
                      width: parent.width
                      visible: root.playingRegion !== ""
                      height: visible ? implicitHeight : 0
                      textFormat: Text.PlainText
                      wrapMode: Text.NoWrap
                      elide: Text.ElideRight
                      text: root.playingRegion
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                    }
                  }

                  Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.playingName === ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: strings.t("panel.playerIdle")
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title
                  }
                }

                BorderSurface {
                  id: playButton
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  readonly property bool playable: root.playerActive || (root.selectedIndex >= 0 && root.selectedIndex < root.filtered.length)
                  readonly property string glyph: (!root.playerActive || root.paused) ? root.playGlyph : root.pauseGlyph
                  height: Math.min(playerFace.height, nameFilter.implicitHeight)
                  width: height
                  // A rounded square. Half the width would make a circle.
                  radius: Math.round(width * 0.22)
                  color: !playable ? Qt.alpha(Commons.Color.accent, 0.4)
                    : playMouse.pressed ? Qt.darker(Commons.Color.accent, 1.25)
                    : playMouse.containsMouse ? Qt.darker(Commons.Color.accent, 1.12)
                    : Commons.Color.accent
                  borderSpec: Border.none()

                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: playButton.glyph
                    color: playButton.playable ? "#000000" : Qt.rgba(0, 0, 0, 0.45)
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(playButton.height * 0.46)
                  }

                  MouseArea {
                    id: playMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: playButton.playable
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.togglePause()
                  }

                  PanelToolTip {
                    visible: playMouse.containsMouse
                    text: (!root.playerActive || root.paused) ? strings.t("panel.play") : strings.t("panel.pause")
                    fontFamily: root.fontFamily
                  }
                }
                }

                Item {
                  id: volumeRow
                  width: parent.width
                  height: Math.max(Style.space(28), volumeSlider.implicitHeight)

                  Text {
                    id: volumeGlyph
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(22)
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: "󰕾"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.heading

                    HoverHandler { id: volumeHover }

                    PanelToolTip {
                      visible: volumeHover.hovered || volumeSlider.dragging
                      text: strings.t("panel.volume")
                      fontFamily: root.fontFamily
                    }
                  }

                  Text {
                    id: volumePercent
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(44)
                    horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
                    text: Math.round(volumeSlider.dragging ? volumeSlider.liveValue : root.volume) + "%"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }

                  PanelSlider {
                    id: volumeSlider
                    bar: root.bar
                    anchors.left: volumeGlyph.right
                    anchors.right: volumePercent.left
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(8)
                    anchors.rightMargin: Style.space(8)
                    minimum: 0
                    maximum: 100
                    step: 5
                    integer: true
                    value: root.volume
                    onMoved: function(v) { root.previewVolume(v) }
                    onReleased: function(v) {
                      root.previewVolume(v)
                      root.commitVolume()
                    }
                    onDraggingChanged: root.volumeDragging = dragging
                  }
                }
              }
            }

            Column {
              id: favColumn
              anchors.top: playerCard.bottom
              anchors.topMargin: Style.space(12)
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(8)
              clip: true

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("panel.favorites")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: root.favorites.length === 0
          textFormat: Text.PlainText
          text: strings.t("panel.favoritesEmpty")
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        ListView {
          id: favoriteList
          width: parent.width
          visible: root.shownFavorites.length > 0
          height: visible ? Math.max(0, favColumn.height - y) : 0
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          maximumFlickVelocity: 7500
          flickDeceleration: 2500
          spacing: Style.space(2)
          model: root.shownFavorites
          ScrollBar.vertical: ScrollBar { id: favoriteScroll; policy: ScrollBar.AlwaysOn }

          // The station cursor is left alone.
          ListWheel { list: favoriteList }

          // Long-press a favorite, then drag it to a new place. The model stays
          // as it is while dragging, because replacing it would destroy the row
          // that holds the pointer. The other rows slide aside, and the new
          // order is saved on release.
          property int dragFrom: -1
          property int dragTo: -1
          property real dragHeight: 0
          property real dragOriginY: 0
          property real dragStartY: 0
          property real dragViewY: 0
          readonly property real dragDelta: dragFrom < 0 ? 0 : dragViewY + contentY - dragStartY
          interactive: dragFrom < 0
          // A new directory or a removed favorite rebuilds the rows.
          onModelChanged: if (dragFrom >= 0) endDrag(false)

          function beginDrag(row, viewY) {
            cancelFlick()
            dragHeight = row.height
            dragOriginY = row.y
            dragStartY = viewY + contentY
            dragViewY = viewY
            dragTo = row.index
            dragFrom = row.index
          }

          function moveDrag(viewY) {
            dragViewY = viewY
            var center = dragOriginY + dragDelta + dragHeight / 2
            if (center <= originY) {
              dragTo = 0
            } else if (center >= originY + contentHeight) {
              dragTo = count - 1
            } else {
              var i = indexAt(Style.space(4), center)
              if (i >= 0) dragTo = i
            }
          }

          function endDrag(commit) {
            var from = dragFrom
            var to = dragTo
            dragFrom = -1
            dragTo = -1
            if (commit && from >= 0 && to >= 0 && from !== to) root.moveFavorite(from, to)
          }

          // Holding a row near the top or bottom edge scrolls the list.
          Timer {
            readonly property real edge: Style.space(28)
            interval: 16
            repeat: true
            running: favoriteList.dragFrom >= 0
              && (favoriteList.dragViewY < edge || favoriteList.dragViewY > favoriteList.height - edge)
            onTriggered: {
              var dir = favoriteList.dragViewY < edge ? -1 : 1
              var maxY = Math.max(0, favoriteList.contentHeight - favoriteList.height)
              favoriteList.contentY = Math.max(0, Math.min(maxY, favoriteList.contentY + dir * Style.space(6)))
              favoriteList.moveDrag(favoriteList.dragViewY)
            }
          }

          delegate: CursorSurface {
            id: savedRow
            required property var modelData
            required property int index
            // The bar stays on screen, so rows end before it.
            width: favoriteList.width - favoriteScroll.width
            height: Math.max(savedBody.implicitHeight, Style.space(28), root.entryActionSize) + Style.space(8)
            implicitHeight: Math.max(savedBody.implicitHeight, Style.space(28), root.entryActionSize) + Style.space(8)
            readonly property bool dragged: favoriteList.dragFrom === index
            // Rows between the dragged row's old and new place move by its height.
            readonly property real shift: {
              var from = favoriteList.dragFrom
              var to = favoriteList.dragTo
              if (from < 0 || index === from) return 0
              var step = favoriteList.dragHeight + favoriteList.spacing
              if (from < to && index > from && index <= to) return -step
              if (from > to && index >= to && index < from) return step
              return 0
            }
            z: dragged ? 10 : 0
            hasCursor: dragged
            current: modelData.id === root.playingId
            foreground: root.foreground
            fill: root.hoverFill
            currentFill: root.selectedFill
            transform: Translate {
              y: savedRow.dragged ? favoriteList.dragDelta : savedRow.shift
              Behavior on y {
                enabled: favoriteList.dragFrom >= 0 && !savedRow.dragged
                NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              pressAndHoldInterval: 500
              // The row keeps the press, so the list does not take it over as a
              // drag-scroll. Two fingers or the wheel still scroll the list.
              preventStealing: true
              cursorShape: savedRow.dragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
              // A drag starts after a still half-second hold, or as soon as the
              // pressed pointer moves up or down. On a trackpad that is tap,
              // then touch again and move. A drag does not also play the station.
              property bool held: false
              property real pressY: 0
              onPressed: function(mouse) {
                held = false
                pressY = mapToItem(favoriteList, mouse.x, mouse.y).y
              }
              onPressAndHold: function(mouse) {
                if (held) return
                held = true
                favoriteList.beginDrag(savedRow, mapToItem(favoriteList, mouse.x, mouse.y).y)
              }
              onPositionChanged: function(mouse) {
                if (!pressed) return
                var y = mapToItem(favoriteList, mouse.x, mouse.y).y
                if (!held && Math.abs(y - pressY) > Qt.styleHints.startDragDistance) {
                  held = true
                  favoriteList.beginDrag(savedRow, pressY)
                }
                if (savedRow.dragged) favoriteList.moveDrag(y)
              }
              onReleased: if (savedRow.dragged) favoriteList.endDrag(true)
              onCanceled: if (savedRow.dragged) favoriteList.endDrag(false)
              onClicked: if (!held) root.toggleStation(savedRow.modelData, "favorites")
            }

            Item {
              id: savedBody
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(4)
              implicitHeight: Math.max(savedIcon.implicitHeight, savedNames.implicitHeight, savedStar.implicitHeight)

              Item {
                id: savedIcon
                width: Style.space(28)
                height: Style.space(28)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: width
                implicitHeight: height

                Loader {
                  id: savedLogo
                  anchors.fill: parent
                  active: root.localIcon(savedRow.modelData.icon) !== ""
                  sourceComponent: SizedImage {
                    anchors.fill: parent
                    asynchronous: true
                    url: root.localIcon(savedRow.modelData.icon)
                  }
                  readonly property bool shown: item && item.status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  visible: !savedLogo.shown
                  textFormat: Text.PlainText
                  text: root.radioGlyph
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.heading
                }
              }

              Column {
                id: savedNames
                anchors.left: savedIcon.right
                anchors.leftMargin: Style.space(8)
                anchors.right: savedStar.left
                // The dots take the end of a full-width name. Keep the line
                // count from the full width and shorten the last line.
                anchors.rightMargin: savedDots.shown ? savedDots.implicitWidth + Style.space(8) : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  id: savedName
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: savedDots.shown ? Math.max(1, savedNameFull.lineCount) : 100
                  elide: savedDots.shown ? Text.ElideRight : Text.ElideNone
                  text: savedRow.modelData.name
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  id: savedNameFull
                  visible: false
                  width: savedNames.width + savedNames.anchors.rightMargin
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  text: savedName.text
                  font.family: savedName.font.family
                  font.pixelSize: savedName.font.pixelSize
                }

                Text {
                  id: savedRegion
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: savedDots.shown ? Math.max(1, savedRegionFull.lineCount) : 100
                  elide: savedDots.shown ? Text.ElideRight : Text.ElideNone
                  visible: savedRow.modelData.region !== ""
                  height: visible ? implicitHeight : 0
                  text: savedRow.modelData.region
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Text {
                  id: savedRegionFull
                  visible: false
                  width: savedNameFull.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  text: savedRegion.text
                  font.family: savedRegion.font.family
                  font.pixelSize: savedRegion.font.pixelSize
                }
              }

              ConnectingDots {
                id: savedDots
                anchors.right: savedStar.left
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                z: 2
                shown: root.connecting && root.playSource === "favorites" && savedRow.modelData.id === root.playingId
              }

              PanelActionButton {
                id: savedStar
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                z: 1
                iconText: root.starOnGlyph
                tooltipText: strings.t("panel.favoriteRemove")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.toggleFavorite(savedRow.modelData)
              }
            }
          }
        }
            }
          }

          Column {
            id: stationColumn
            width: parent.width - leftCol.width - columns.spacing
            height: parent.height
            spacing: Style.space(8)

            FilterField {
              id: nameFilter
              width: parent.width
              placeholder: strings.t("panel.filter")
              onEdited: function(value) { root.query = value }
            }

            FilterField {
              id: regionFilter
              width: parent.width
              placeholder: strings.t("panel.region")
              onEdited: function(value) { root.regionQuery = value }
            }

            Text {
              width: parent.width
              visible: root.statusText !== ""
              textFormat: Text.PlainText
              text: root.statusText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

        ListView {
          id: stationList
          width: parent.width
          height: Math.max(0, parent.height - y)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          maximumFlickVelocity: 7500
          flickDeceleration: 2500
          spacing: Style.space(2)
          model: root.filtered
          currentIndex: root.selectedIndex
          ScrollBar.vertical: ScrollBar { id: stationScroll; policy: ScrollBar.AlwaysOn }

          ListWheel {
            list: stationList
            onScrolled: root.noteWheelScroll()
          }

          delegate: CursorSurface {
            id: row
            required property var modelData
            required property int index
            // The bar stays on screen, so rows end before it.
            width: stationList.width - stationScroll.width
            height: Math.max(rowBody.implicitHeight, Style.space(28), root.entryActionSize) + Style.space(8)
            implicitHeight: Math.max(rowBody.implicitHeight, Style.space(28), root.entryActionSize) + Style.space(8)
            hasCursor: root.selectedIndex === index
            current: modelData.id === root.playingId
            foreground: root.foreground
            fill: root.hoverFill
            currentFill: root.selectedFill

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleStation(row.modelData, "stations")
            }

            Item {
              id: rowBody
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(4)
              implicitHeight: Math.max(iconBox.implicitHeight, names.implicitHeight, starButton.implicitHeight)

              Item {
                id: iconBox
                width: Style.space(28)
                height: Style.space(28)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: width
                implicitHeight: height

                Loader {
                  id: logo
                  anchors.fill: parent
                  active: root.localIcon(row.modelData.icon) !== ""
                  sourceComponent: SizedImage {
                    anchors.fill: parent
                    asynchronous: true
                    url: root.localIcon(row.modelData.icon)
                  }
                  readonly property bool shown: item && item.status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  visible: !logo.shown
                  textFormat: Text.PlainText
                  text: root.radioGlyph
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.heading
                }
              }

              Column {
                id: names
                anchors.left: iconBox.right
                anchors.leftMargin: Style.space(8)
                anchors.right: starButton.left
                // The dots take the end of a full-width name. Keep the line
                // count from the full width and shorten the last line.
                anchors.rightMargin: rowDots.shown ? rowDots.implicitWidth + Style.space(8) : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  id: stationName
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: rowDots.shown ? Math.max(1, stationNameFull.lineCount) : 100
                  elide: rowDots.shown ? Text.ElideRight : Text.ElideNone
                  text: row.modelData.name
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  id: stationNameFull
                  visible: false
                  width: names.width + names.anchors.rightMargin
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  text: stationName.text
                  font.family: stationName.font.family
                  font.pixelSize: stationName.font.pixelSize
                }

                Text {
                  id: stationRegion
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: rowDots.shown ? Math.max(1, stationRegionFull.lineCount) : 100
                  elide: rowDots.shown ? Text.ElideRight : Text.ElideNone
                  visible: row.modelData.region !== ""
                  height: visible ? implicitHeight : 0
                  text: row.modelData.region
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Text {
                  id: stationRegionFull
                  visible: false
                  width: stationNameFull.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  text: stationRegion.text
                  font.family: stationRegion.font.family
                  font.pixelSize: stationRegion.font.pixelSize
                }
              }

              ConnectingDots {
                id: rowDots
                anchors.right: starButton.left
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                z: 2
                shown: root.connecting && root.playSource !== "favorites" && row.modelData.id === root.playingId
              }

              PanelActionButton {
                id: starButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                z: 1
                iconText: root.isFavorite(row.modelData.id) ? root.starOnGlyph : root.starOffGlyph
                tooltipText: root.isFavorite(row.modelData.id) ? strings.t("panel.favoriteRemove") : strings.t("panel.favoriteAdd")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.toggleFavorite(row.modelData)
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
