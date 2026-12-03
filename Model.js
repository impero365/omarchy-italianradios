// Pure helpers for the Italian radio panel. Directory text is untrusted:
// names that contain markup are dropped, and only http(s) stream URLs and
// http(s) image icons are kept. The panel does not load an icon URL itself.
// Directory fetches are an argv array, never a shell line. Playback goes
// through radio-player, which keeps one sandboxed mpv.

var BODY_LIMIT = 4000000
var STATION_CAP = 2500
var SCAN_CAP = 3000
var NAME_LIMIT = 80
var REGION_LIMIT = 48
var URL_LIMIT = 500
// One status line is under 1 KB. playback.json and command output are no longer.
var STATUS_LIMIT = 16384
var CACHE_MAX_AGE_MS = 24 * 60 * 60 * 1000
var FAVORITE_CAP = 100

var DIRECTORY_HOSTS = [
  "https://de1.api.radio-browser.info",
  "https://de2.api.radio-browser.info"
]

var SEARCH_PATH = "/json/stations/search?countrycode=IT&hidebroken=true&order=name&limit=2500"

var ACCENT_FROM = "àáâäãåèéêëìíîïòóôöõùúûüýÿñç"
var ACCENT_TO = "aaaaaaeeeeiiiiooooouuuuyync"

function plainName(value, maxLen) {
  var limit = maxLen || NAME_LIMIT
  var s = String(value == null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F]/g, " ")
  s = s.replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")
  if (!s || s.indexOf("<") !== -1 || s.indexOf(">") !== -1) return ""
  if (s.length > limit) s = s.slice(0, limit).replace(/\s+$/g, "")
  return s
}

function fold(value) {
  var s = String(value == null ? "" : value).toLowerCase()
  var out = ""
  for (var i = 0; i < s.length; i++) {
    var ch = s.charAt(i)
    var idx = ACCENT_FROM.indexOf(ch)
    out += idx >= 0 ? ACCENT_TO.charAt(idx) : ch
  }
  return out
}

function foldQuery(value) {
  var raw = String(value == null ? "" : value)
  if (raw.indexOf("<") !== -1 || raw.indexOf(">") !== -1) return null
  var s = fold(raw).replace(/[\u0000-\u001F\u007F]/g, " ").replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")
  if (!s) return ""
  if (s.length > NAME_LIMIT) s = s.slice(0, NAME_LIMIT)
  return s
}

function httpUrl(value, httpsOnly) {
  var s = String(value == null ? "" : value).replace(/^\s+|\s+$/g, "")
  if (s.length < 12 || s.length > URL_LIMIT) return ""
  if (/[\u0000-\u001F\u007F\s<>"'\\]/.test(s)) return ""
  var match = /^(https?):\/\/([^\/?#]+)([^]*)$/i.exec(s)
  if (!match) return ""
  if (httpsOnly && match[1].toLowerCase() !== "https") return ""
  var host = match[2]
  if (host.indexOf("@") !== -1 || host.indexOf("..") !== -1) return ""
  var named = /^[A-Za-z0-9.-]+(?::[0-9]{1,5})?$/.test(host)
  var v6 = /^\[[0-9A-Fa-f:.]+\](?::[0-9]{1,5})?$/.test(host)
  if (!named && !v6) return ""
  return s
}

function streamUrl(value) {
  return httpUrl(value, false)
}

function iconUrl(value) {
  var s = httpUrl(value, false)
  if (!s) return ""
  var path = s.split("?")[0].split("#")[0].toLowerCase()
  if (!/\.(png|jpe?g|webp|gif|ico|svg)$/.test(path)) return ""
  return s
}

function stationId(value) {
  var s = String(value == null ? "" : value).replace(/^\s+|\s+$/g, "")
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s)) return ""
  return s.toLowerCase()
}

function acceptStation(fields) {
  if (!fields) return null
  var id = stationId(fields.id)
  var name = plainName(fields.name, NAME_LIMIT)
  var stream = streamUrl(fields.stream)
  if (!id || !name || !stream) return null
  return {
    id: id,
    name: name,
    region: plainName(fields.region, REGION_LIMIT),
    stream: stream,
    icon: iconUrl(fields.icon)
  }
}

function sortStations(list) {
  return list.slice().sort(function(a, b) {
    var left = fold(a.name)
    var right = fold(b.name)
    if (left < right) return -1
    if (left > right) return 1
    if (a.id < b.id) return -1
    if (a.id > b.id) return 1
    return 0
  })
}

function fromApiItem(item) {
  if (!item || typeof item !== "object") return null
  if (String(item.countrycode || "").toUpperCase() !== "IT") return null
  if (item.lastcheckok === 0 || item.lastcheckok === false) return null
  var stream = streamUrl(item.url_resolved) || streamUrl(item.url)
  return acceptStation({
    id: item.stationuuid,
    name: item.name,
    region: item.state,
    stream: stream,
    icon: item.favicon
  })
}

function collect(rawItems, pick) {
  var list = []
  var seen = {}
  var scan = Math.min(rawItems.length, SCAN_CAP)
  for (var i = 0; i < scan && list.length < STATION_CAP; i++) {
    var station = pick(rawItems[i])
    if (!station || seen[station.id]) continue
    seen[station.id] = true
    list.push(station)
  }
  return sortStations(list)
}

function parseDirectory(raw) {
  var text = String(raw || "")
  if (!text || text.length > BODY_LIMIT) return []
  var data
  try {
    data = JSON.parse(text)
  } catch (e) {
    return []
  }
  if (!Array.isArray(data)) return []
  return collect(data, fromApiItem)
}

function parseCache(raw) {
  var text = String(raw || "")
  if (!text || text.length > BODY_LIMIT) return { fetchedAt: 0, stations: [] }
  var data
  try {
    data = JSON.parse(text)
  } catch (e) {
    return { fetchedAt: 0, stations: [] }
  }
  if (!data || typeof data !== "object" || !Array.isArray(data.stations)) return { fetchedAt: 0, stations: [] }
  var fetchedAt = Number(data.fetchedAt)
  if (!isFinite(fetchedAt) || fetchedAt < 0) fetchedAt = 0
  var stations = collect(data.stations, function(item) {
    return acceptStation(item)
  })
  return { fetchedAt: fetchedAt, stations: stations }
}

function cachePayload(stations, fetchedAt) {
  var clean = collect(stations || [], function(item) { return acceptStation(item) })
  if (!clean.length) return ""
  var when = Number(fetchedAt)
  if (!isFinite(when) || when < 0) when = 0
  return JSON.stringify({ fetchedAt: when, stations: clean })
}

function cacheIsStale(fetchedAt, now) {
  var then = Number(fetchedAt)
  var clock = Number(now)
  if (!isFinite(then) || then <= 0 || !isFinite(clock)) return true
  var age = clock - then
  if (age < -5 * 60 * 1000) return true
  return age > CACHE_MAX_AGE_MS
}

function parseFavorites(raw) {
  var text = String(raw || "")
  if (!text || text.length > BODY_LIMIT) return []
  var data
  try {
    data = JSON.parse(text)
  } catch (e) {
    return []
  }
  var items = Array.isArray(data) ? data : (data && Array.isArray(data.stations) ? data.stations : null)
  if (!items) return []
  var out = []
  var seen = {}
  var scan = Math.min(items.length, SCAN_CAP)
  for (var i = 0; i < scan && out.length < FAVORITE_CAP; i++) {
    var row = acceptStation(items[i])
    if (!row || seen[row.id]) continue
    seen[row.id] = true
    out.push(row)
  }
  return out
}

function favoritesPayload(list) {
  return JSON.stringify({ stations: parseFavorites(JSON.stringify({ stations: list || [] })) })
}

// Saved order is the user's order. A station still in the directory uses that
// newer row; a station the directory dropped keeps its saved snapshot.
function resolveFavorites(saved, directory) {
  var byId = {}
  var dir = directory || []
  for (var i = 0; i < dir.length; i++) {
    if (dir[i] && dir[i].id) byId[dir[i].id] = dir[i]
  }
  var rows = parseFavorites(JSON.stringify({ stations: saved || [] }))
  var out = []
  for (var j = 0; j < rows.length; j++) out.push(byId[rows[j].id] || rows[j])
  return out
}

function toggleFavorite(saved, station) {
  var rows = parseFavorites(JSON.stringify({ stations: saved || [] }))
  var row = acceptStation(station)
  if (!row) return rows
  var next = []
  var found = false
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].id === row.id) {
      found = true
      continue
    }
    next.push(rows[i])
  }
  if (!found) {
    next.unshift(row)
    if (next.length > FAVORITE_CAP) next.length = FAVORITE_CAP
  }
  return next
}

// Moves one favorite to a new place in the saved order. An index that is not
// a whole number inside the list leaves the order as it is.
function moveFavorite(saved, from, to) {
  var rows = parseFavorites(JSON.stringify({ stations: saved || [] }))
  if (!Number.isInteger(from) || !Number.isInteger(to)) return rows
  if (from < 0 || to < 0 || from >= rows.length || to >= rows.length || from === to) return rows
  var row = rows.splice(from, 1)[0]
  rows.splice(to, 0, row)
  return rows
}

function filterStations(list, nameQuery, regionQuery) {
  var src = list || []
  var name = foldQuery(nameQuery)
  var region = foldQuery(regionQuery)
  if (name === null || region === null) return []
  if (!name && !region) {
    var copy = []
    for (var i = 0; i < src.length; i++) copy.push(src[i])
    return copy
  }
  var nameNeedle = name ? fold(name) : ""
  var regionNeedle = region ? fold(region) : ""
  var out = []
  for (var j = 0; j < src.length; j++) {
    if (nameNeedle && fold(src[j].name).indexOf(nameNeedle) === -1) continue
    if (regionNeedle && fold(src[j].region).indexOf(regionNeedle) === -1) continue
    out.push(src[j])
  }
  return out
}

function directoryUrl(hostIndex) {
  var idx = Number(hostIndex)
  if (!isFinite(idx) || idx < 0 || idx >= DIRECTORY_HOSTS.length) return ""
  return DIRECTORY_HOSTS[idx] + SEARCH_PATH
}

function fetchCommand(hostIndex) {
  var url = directoryUrl(hostIndex)
  if (!url) return []
  return [
    "curl", "-fsS",
    "--max-time", "20",
    "--max-filesize", String(BODY_LIMIT),
    "-A", "impero365.radio-italia/1.0",
    "-H", "Accept: application/json",
    url
  ]
}

function parsePlayerStatus(raw) {
  var text = String(raw == null ? "" : raw)
  if (text.length > STATUS_LIMIT) return null
  var lines = text.split("\n")
  for (var i = lines.length - 1; i >= 0; i--) {
    if (!lines[i]) continue
    var data
    try { data = JSON.parse(lines[i]) } catch (error) { continue }
    if (!data || typeof data !== "object" || typeof data.running !== "boolean") continue
    var id = data.id == null || data.id === "" ? "" : stationId(data.id)
    if (data.id && !id) continue
    var name = data.name == null || data.name === "" ? "" : plainName(data.name, NAME_LIMIT)
    if (data.name && !name) continue
    var reason = data.reason == null || data.reason === "" ? "" : String(data.reason)
    if (reason !== "" && reason !== "no-player" && reason !== "playback") continue
    var volume = null
    if (typeof data.volume === "number" && data.volume >= 0 && data.volume <= 100)
      volume = Math.round(data.volume)
    var seq = null
    if (typeof data.seq === "number" && isFinite(data.seq) && data.seq >= 0 && data.seq <= 1e15)
      seq = Math.round(data.seq)
    return {
      running: data.running === true,
      paused: data.paused === true,
      idle: data.idle !== false,
      starting: data.starting === true,
      error: data.error === true,
      id: id,
      name: name,
      reason: reason,
      volume: volume,
      seq: seq
    }
  }
  return null
}

// The directory row wins, so the player shows the same name, region, and
// icon as the station list. A saved favorite covers a station the directory
// has not loaded yet.
function findStation(stations, favorites, id) {
  var key = stationId(id)
  if (!key) return null
  var lists = [stations, favorites]
  for (var n = 0; n < lists.length; n++) {
    var rows = lists[n]
    if (!rows || !rows.length) continue
    var scan = Math.min(rows.length, SCAN_CAP)
    for (var i = 0; i < scan; i++) {
      if (rows[i] && rows[i].id === key) return rows[i]
    }
  }
  return null
}

// The row after the current id, wrapping to the first. An id that is not in
// the list starts at the first row. An empty list has no next row.
function nextInCircle(rows, currentId) {
  if (!rows || !rows.length) return null
  var index = -1
  var key = stationId(currentId)
  var scan = Math.min(rows.length, SCAN_CAP)
  if (key) {
    for (var i = 0; i < scan; i++) {
      if (rows[i] && rows[i].id === key) {
        index = i
        break
      }
    }
  }
  return rows[(index + 1) % rows.length]
}

function longestField(left, right, field) {
  var best = ""
  function scan(rows) {
    if (!rows || !rows.length) return
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      var value = row && row[field] != null ? String(row[field]) : ""
      if (value.length > best.length) best = value
    }
  }
  scan(left)
  scan(right)
  return best
}

function tooltipText(playingName, idleLabel, playingLabel) {
  var name = plainName(playingName, NAME_LIMIT)
  if (!name) return String(idleLabel || "")
  // A function replacement keeps "$&" and similar in a name as plain text.
  return String(playingLabel || "").replace("%1", function() { return name })
}

var ICON_FILE = /^[a-f0-9]{64}\.(png|jpe?g|gif|webp|ico)$/
var PLUGIN_VERSION = /^\d{1,4}\.\d{1,4}\.\d{1,4}$/

// The panel shows only a plain release number from its own manifest.
function pluginVersion(raw) {
  var text = String(raw || "")
  if (!text || text.length > 8192) return ""
  var data
  try {
    data = JSON.parse(text)
  } catch (e) {
    return ""
  }
  if (!data || typeof data.version !== "string" || !PLUGIN_VERSION.test(data.version)) return ""
  return data.version
}

// A logo widget may load only a file radio-icon wrote under the cache.
function iconFileUrl(cacheDir, name) {
  var dir = String(cacheDir == null ? "" : cacheDir)
  var file = String(name == null ? "" : name)
  if (dir.charAt(0) !== "/" || dir.indexOf("..") !== -1 || /[\u0000-\u001F]/.test(dir)) return ""
  if (!ICON_FILE.test(file)) return ""
  var path = dir.replace(/\/+$/, "") + "/icons/" + file
  return "file://" + encodeURI(path).replace(/#/g, "%23").replace(/\?/g, "%3F")
}

function parseIconMap(raw) {
  var text = String(raw || "")
  if (!text || text.length > BODY_LIMIT) return {}
  var data
  try {
    data = JSON.parse(text)
  } catch (e) {
    return {}
  }
  var icons = data && data.icons
  if (!icons || typeof icons !== "object" || Array.isArray(icons)) return {}
  var out = {}
  var count = 0
  for (var url in icons) {
    if (!Object.prototype.hasOwnProperty.call(icons, url)) continue
    if (count >= STATION_CAP) break
    if (iconUrl(url) !== url) continue
    var name = icons[url]
    if (typeof name !== "string" || !ICON_FILE.test(name)) continue
    out[url] = name
    count++
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    BODY_LIMIT: BODY_LIMIT,
    STATION_CAP: STATION_CAP,
    CACHE_MAX_AGE_MS: CACHE_MAX_AGE_MS,
    FAVORITE_CAP: FAVORITE_CAP,
    plainName: plainName,
    foldQuery: foldQuery,
    streamUrl: streamUrl,
    iconUrl: iconUrl,
    parseDirectory: parseDirectory,
    parseCache: parseCache,
    cachePayload: cachePayload,
    cacheIsStale: cacheIsStale,
    filterStations: filterStations,
    parseFavorites: parseFavorites,
    favoritesPayload: favoritesPayload,
    resolveFavorites: resolveFavorites,
    toggleFavorite: toggleFavorite,
    moveFavorite: moveFavorite,
    directoryUrl: directoryUrl,
    fetchCommand: fetchCommand,
    parsePlayerStatus: parsePlayerStatus,
    findStation: findStation,
    nextInCircle: nextInCircle,
    longestField: longestField,
    tooltipText: tooltipText,
    iconFileUrl: iconFileUrl,
    parseIconMap: parseIconMap,
    pluginVersion: pluginVersion
  }
}
