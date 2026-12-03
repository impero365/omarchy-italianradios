const test = require("node:test")
const assert = require("node:assert/strict")
const Model = require("./Model.js")

const UUID = "044acc55-255b-4382-af22-ccf28445bb3e"
const MARKUP = '<img src="https://example.invalid/tracker">'

function station(overrides) {
  return Object.assign({
    stationuuid: UUID,
    name: "\tRadio Capital",
    countrycode: "IT",
    lastcheckok: 1,
    state: "Lazio",
    url: "http://example.test/capital",
    url_resolved: "https://example.test/capital",
    favicon: "https://www.capital.it/favicon.ico"
  }, overrides || {})
}

test("markup-shaped names, regions, and icons never become display text or urls", function() {
  assert.equal(Model.plainName(MARKUP), "")
  assert.equal(Model.iconUrl('https://a.favicon.im/x?larger=true" alt="x" loading="lazy" />'), "")
  assert.equal(Model.tooltipText(MARKUP, "Italian radios", "Playing %1"), "Italian radios")
  assert.equal(Model.tooltipText("Radio Capital", "Italian radios", "Playing %1"), "Playing Radio Capital")
  assert.equal(Model.tooltipText("Radio $& $1", "Italian radios", "Playing %1"), "Playing Radio $& $1")
  assert.equal(Model.pluginVersion(JSON.stringify({ version: "1.0.4" })), "1.0.4")
  assert.equal(Model.pluginVersion(JSON.stringify({ version: MARKUP })), "")
  assert.equal(Model.pluginVersion("{"), "")

  var parsed = Model.parseDirectory(JSON.stringify([
    station({ name: MARKUP, state: MARKUP, favicon: MARKUP }),
    station({
      stationuuid: "11111111-1111-1111-1111-111111111111",
      name: "Radio Capital",
      state: MARKUP,
      favicon: "https://cdn.example.test/logo.png"
    })
  ]))
  assert.equal(parsed.length, 1)
  assert.equal(parsed[0].name, "Radio Capital")
  assert.equal(parsed[0].region, "")
  assert.equal(parsed[0].icon, "https://cdn.example.test/logo.png")
  assert.equal(JSON.stringify(parsed).indexOf("example.invalid"), -1)
  assert.equal(JSON.stringify(parsed).indexOf("<"), -1)
})

test("directory rows keep an italian stream, a region, and an https icon", function() {
  var parsed = Model.parseDirectory(JSON.stringify([
    station(),
    station({ countrycode: "FR", stationuuid: "22222222-2222-2222-2222-222222222222" }),
    station({ lastcheckok: 0, stationuuid: "33333333-3333-3333-3333-333333333333", name: "Broken" }),
    station({
      stationuuid: "44444444-4444-4444-4444-444444444444",
      name: "File radio",
      url: "file:///tmp/secret",
      url_resolved: "file:///tmp/secret"
    }),
    { name: "not an object" }
  ]))
  assert.equal(parsed.length, 1)
  assert.equal(parsed[0].name, "Radio Capital")
  assert.equal(parsed[0].region, "Lazio")
  assert.equal(parsed[0].stream, "https://example.test/capital")
  assert.equal(parsed[0].icon, "https://www.capital.it/favicon.ico")
  assert.equal(Model.parseDirectory("").length, 0)
  assert.equal(Model.parseDirectory("x".repeat(Model.BODY_LIMIT + 1)).length, 0)
  assert.equal(Model.iconUrl("http://cdn.example.test/logo.png"), "http://cdn.example.test/logo.png")
  assert.equal(Model.streamUrl("https://user:pass@example.test/a"), "")
})

test("name filter ignores case and italian accents", function() {
  var list = Model.parseDirectory(JSON.stringify([
    station({ name: "Città Radio", stationuuid: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" }),
    station({ name: "Radio Capital", stationuuid: UUID })
  ]))
  assert.deepEqual(Model.filterStations(list, "citta").map(function(row) { return row.name }), ["Città Radio"])
  assert.deepEqual(Model.filterStations(list, "CAPITAL").map(function(row) { return row.name }), ["Radio Capital"])
  assert.equal(Model.filterStations(list, MARKUP).length, 0)
  assert.equal(Model.filterStations(list, "").length, 2)
})

test("region filter matches the stored region and combines with the name", function() {
  var list = Model.parseDirectory(JSON.stringify([
    station({ name: "Radio Capital", state: "Lazio" }),
    station({
      name: "Città Radio",
      state: "Toscana",
      stationuuid: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    }),
    station({
      name: "Radio Senza Regione",
      state: "",
      stationuuid: "cccccccc-cccc-cccc-cccc-cccccccccccc"
    }),
    station({
      name: "Südtirol Radio",
      state: "Trentino-Alto Adige/Südtirol",
      stationuuid: "dddddddd-dddd-dddd-dddd-dddddddddddd"
    })
  ]))
  assert.deepEqual(Model.filterStations(list, "", "lazio").map(function(row) { return row.name }), ["Radio Capital"])
  assert.deepEqual(Model.filterStations(list, "", "sudtirol").map(function(row) { return row.name }), ["Südtirol Radio"])
  assert.deepEqual(Model.filterStations(list, "radio", "toscana").map(function(row) { return row.name }), ["Città Radio"])
  assert.equal(Model.filterStations(list, "", MARKUP).length, 0)
  assert.equal(Model.filterStations(list, "radio", "").length, 4)
})

test("player status accepts one status object and drops anything else", function() {
  var status = Model.parsePlayerStatus(JSON.stringify({
    running: true,
    paused: false,
    idle: false,
    starting: false,
    error: false,
    id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
    name: "Radio Capital",
    reason: ""
  }))
  assert.equal(status.name, "Radio Capital")
  assert.equal(status.running, true)
  assert.equal(status.idle, false)
  assert.equal(status.seq, null)
  var newer = Model.parsePlayerStatus(JSON.stringify({
    running: true,
    paused: false,
    idle: true,
    starting: true,
    error: false,
    id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
    name: "Radio Capital",
    reason: "",
    seq: 2
  }))
  assert.equal(newer.seq, 2)
  assert.equal(newer.starting, true)
  assert.equal(Model.parsePlayerStatus('{"running":true,"name":"<img>"}'), null)
  assert.equal(Model.parsePlayerStatus('{"running":true,"reason":"shell"}'), null)
  assert.equal(Model.parsePlayerStatus("not json"), null)
  assert.equal(Model.parsePlayerStatus(""), null)
  var padded = JSON.stringify({ running: false }) + "\n" + " ".repeat(20000)
  assert.equal(Model.parsePlayerStatus(padded), null)
})

test("the playing station is the directory row, then a saved favorite", function() {
  var live = {
    id: UUID,
    name: "Radio Capital",
    region: "Lazio",
    stream: "https://example.test/capital",
    icon: "https://cdn.example.test/live.png"
  }
  var saved = {
    id: UUID,
    name: "Radio Capital",
    region: "Old",
    stream: "https://example.test/capital",
    icon: "https://cdn.example.test/saved.png"
  }
  var found = Model.findStation([live], [saved], UUID)
  assert.equal(found.icon, "https://cdn.example.test/live.png")
  assert.equal(found.region, "Lazio")
  var fallback = Model.findStation([], [saved], UUID.toUpperCase())
  assert.equal(fallback.icon, "https://cdn.example.test/saved.png")
  assert.equal(Model.findStation([live], [saved], "not-an-id"), null)
  assert.equal(Model.findStation([live], [saved], ""), null)
})

test("the next favorite wraps around the list", function() {
  var rows = [
    { id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", name: "A" },
    { id: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb", name: "B" },
    { id: UUID, name: "C" }
  ]
  assert.equal(Model.nextInCircle(rows, rows[0].id).name, "B")
  assert.equal(Model.nextInCircle(rows, UUID).name, "A")
  assert.equal(Model.nextInCircle(rows, "").name, "A")
  assert.equal(Model.nextInCircle(rows, "not-an-id").name, "A")
  assert.equal(Model.nextInCircle([], rows[0].id), null)
  assert.equal(Model.nextInCircle(null, rows[0].id), null)
})

test("row height follows the longest name and region", function() {
  var stations = [{ name: "Radio Capital", region: "Lazio" }, { name: "A", region: "" }]
  var favorites = [{ name: "Free Radio Conselve", region: "Veneto" }]
  assert.equal(Model.longestField(stations, favorites, "name"), "Free Radio Conselve")
  assert.equal(Model.longestField(stations, favorites, "region"), "Veneto")
  assert.equal(Model.longestField([], [], "name"), "")
  assert.equal(Model.longestField(null, [{ name: "Only" }], "name"), "Only")
})

test("directory fetches are fixed argv, not a shell", function() {
  var fetch = Model.fetchCommand(0)
  assert.equal(fetch[0], "curl")
  assert.equal(fetch[fetch.length - 1], "https://de1.api.radio-browser.info/json/stations/search?countrycode=IT&hidebroken=true&order=name&limit=2500")
  assert.ok(fetch.indexOf("--max-filesize") !== -1)
  assert.equal(Model.fetchCommand(1)[Model.fetchCommand(1).length - 1].indexOf("https://de2.api.radio-browser.info/"), 0)
  assert.equal(Model.fetchCommand(2).length, 0)
  assert.equal(Model.fetchCommand("https://evil.example/").length, 0)
})

test("favorites keep the user's order and prefer a live directory row", function() {
  var liveId = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
  var goneId = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
  var saved = [
    {
      id: goneId,
      name: "Gone Radio",
      region: "Lazio",
      stream: "https://old.example.test/gone",
      icon: ""
    },
    {
      id: liveId,
      name: "Old Name",
      region: "",
      stream: "https://old.example.test/live",
      icon: ""
    },
    {
      id: goneId,
      name: "Duplicate",
      region: "",
      stream: "https://old.example.test/dup",
      icon: ""
    },
    {
      id: "cccccccc-cccc-cccc-cccc-cccccccccccc",
      name: MARKUP,
      region: "Lazio",
      stream: "javascript:alert(1)",
      icon: ""
    }
  ]
  var stored = Model.parseFavorites(Model.favoritesPayload(saved))
  assert.deepEqual(stored.map(function(row) { return row.id }), [goneId, liveId])

  var directory = Model.parseDirectory(JSON.stringify([
    station({
      stationuuid: liveId,
      name: "Live Name",
      state: "Toscana",
      url_resolved: "https://live.example.test/stream"
    })
  ]))
  var resolved = Model.resolveFavorites(stored, directory)
  assert.equal(resolved[0].stream, "https://old.example.test/gone")
  assert.equal(resolved[1].name, "Live Name")
  assert.equal(resolved[1].region, "Toscana")
  assert.equal(resolved[1].stream, "https://live.example.test/stream")

  var removed = Model.toggleFavorite(stored, directory[0])
  assert.deepEqual(removed.map(function(row) { return row.id }), [goneId])
  var added = Model.toggleFavorite(removed, directory[0])
  assert.equal(added[0].id, liveId)
  assert.equal(added[0].name, "Live Name")
  assert.equal(added[0].stream, "https://live.example.test/stream")
  assert.equal(added.length, 2)
  assert.equal(Model.toggleFavorite(added, { id: "nope", name: "X", stream: "file:///tmp/x" }).length, 2)

  var many = []
  for (var n = 0; n < Model.FAVORITE_CAP + 5; n++) {
    many.push({
      id: "dddddddd-dddd-dddd-dddd-" + String(100000000000 + n),
      name: "Station " + n,
      region: "",
      stream: "https://example.test/" + n,
      icon: ""
    })
  }
  assert.equal(Model.parseFavorites(JSON.stringify({ stations: many })).length, Model.FAVORITE_CAP)
  assert.equal(Model.parseFavorites("not json").length, 0)
})

test("a saved list is checked again and expires after a day", function() {
  var payload = Model.cachePayload([
    {
      id: UUID,
      name: "Radio Capital",
      region: "Lazio",
      stream: "https://example.test/capital",
      icon: "https://cdn.example.test/logo.png"
    },
    {
      id: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
      name: MARKUP,
      region: "Lazio",
      stream: "javascript:alert(1)",
      icon: "https://cdn.example.test/logo.png"
    }
  ], 1000)
  var cached = Model.parseCache(payload)
  assert.equal(cached.stations.length, 1)
  assert.equal(cached.stations[0].stream, "https://example.test/capital")
  assert.equal(Model.cacheIsStale(cached.fetchedAt, cached.fetchedAt + Model.CACHE_MAX_AGE_MS + 1), true)
  assert.equal(Model.cacheIsStale(cached.fetchedAt, cached.fetchedAt + 1000), false)
  assert.equal(Model.cacheIsStale(0, 1000), true)
})

test("a logo widget can load only a cached image file", function() {
  var hash = "ab".repeat(32)
  var remote = "https://cdn.example.test/logo.png"
  assert.equal(
    Model.iconFileUrl("/home/a b/.cache/impero365.radio-italia", hash + ".png"),
    "file:///home/a%20b/.cache/impero365.radio-italia/icons/" + hash + ".png"
  )
  assert.equal(Model.iconFileUrl("/tmp/cache", hash + ".png"), "file:///tmp/cache/icons/" + hash + ".png")
  assert.equal(Model.iconFileUrl("/tmp/cache", remote), "")
  assert.equal(Model.iconFileUrl("/tmp/../cache", hash + ".png"), "")
  assert.equal(Model.iconFileUrl("relative", hash + ".png"), "")
  assert.equal(Model.iconFileUrl("/tmp/cache", "../" + hash + ".png"), "")

  var mapped = Model.parseIconMap(JSON.stringify({
    icons: {
      "https://cdn.example.test/logo.png": hash + ".webp",
      "https://127.0.0.1/logo.png": hash + ".png",
      "https://user:pass@cdn.example.test/logo.png": hash + ".png",
      "https://cdn.example.test/ok.ico": "../secret.png"
    }
  }))
  assert.deepEqual(mapped, {
    "https://cdn.example.test/logo.png": hash + ".webp",
    "https://127.0.0.1/logo.png": hash + ".png"
  })
})

test("a favorite moves to a new place and bad indexes keep the order", function() {
  var rows = ["a", "b", "c", "d"].map(function(letter, i) {
    return {
      id: letter.repeat(8) + "-0000-0000-0000-00000000000" + i,
      name: "Radio " + letter.toUpperCase(),
      region: "",
      stream: "https://" + letter + ".example.test/stream",
      icon: ""
    }
  })
  var names = function(list) { return list.map(function(row) { return row.name }) }
  assert.deepEqual(names(Model.moveFavorite(rows, 0, 2)), ["Radio B", "Radio C", "Radio A", "Radio D"])
  assert.deepEqual(names(Model.moveFavorite(rows, 3, 0)), ["Radio D", "Radio A", "Radio B", "Radio C"])
  assert.deepEqual(names(Model.moveFavorite(rows, 1, 1)), ["Radio A", "Radio B", "Radio C", "Radio D"])
  assert.deepEqual(names(Model.moveFavorite(rows, -1, 2)), ["Radio A", "Radio B", "Radio C", "Radio D"])
  assert.deepEqual(names(Model.moveFavorite(rows, 0, 4)), ["Radio A", "Radio B", "Radio C", "Radio D"])
  assert.deepEqual(names(Model.moveFavorite(rows, 0.5, 2)), ["Radio A", "Radio B", "Radio C", "Radio D"])
  assert.deepEqual(names(Model.moveFavorite(rows, "0", 2)), ["Radio A", "Radio B", "Radio C", "Radio D"])
  assert.equal(names(rows)[0], "Radio A")
})
