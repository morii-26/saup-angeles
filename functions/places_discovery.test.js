/**
 * Tests for places_discovery_logic.js and places_client.js.
 * Run with: node --test
 *
 * No Firebase packages needed: neither module imports them.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const logic = require("./places_discovery_logic");
const {discoverPlaces, fieldMask} = require("./places_client");

const place = (over = {}) => ({
  placeId: "p1",
  name: "Angeles City Fire Station",
  address: "Angeles, Pampanga",
  latitude: 15.145,
  longitude: 120.588,
  types: ["fire_station"],
  primaryType: "fire_station",
  nationalPhone: "",
  internationalPhone: "",
  websiteUri: "",
  businessStatus: "OPERATIONAL",
  ...over,
});

test("ANGELES_BOUNDS mirrors lib/utils/angeles_city_bounds.dart", () => {
  const dart = fs.readFileSync(
      path.join(__dirname, "..", "lib", "utils", "angeles_city_bounds.dart"),
      "utf8",
  );
  const read = (n) =>
    Number(new RegExp(`${n}\\s*=\\s*([0-9.]+)`).exec(dart)[1]);

  assert.equal(logic.ANGELES_BOUNDS.south, read("southLat"));
  assert.equal(logic.ANGELES_BOUNDS.north, read("northLat"));
  assert.equal(logic.ANGELES_BOUNDS.west, read("westLng"));
  assert.equal(logic.ANGELES_BOUNDS.east, read("eastLng"));
});

test("search plan only filters on Table A types", () => {
  const plan = logic.buildSearchPlan();
  const used = new Set([
    ...plan.text.map((s) => s.body.includedType).filter(Boolean),
    ...plan.nearby.flatMap((s) => s.body.includedTypes),
  ]);

  assert.deepEqual([...used].sort(), ["fire_station", "hospital", "police"]);
  assert.ok(!used.has("medical_center"));
  assert.ok(plan.text.every((s) => s.body.locationRestriction.rectangle));
});

test("coverage circles are inside the API limit and cover the corners", () => {
  const circles = logic.coverageCircles(2, 3);

  assert.equal(circles.length, 6);
  assert.ok(circles[0].radius > 0 && circles[0].radius <= 50000);

  const b = logic.ANGELES_BOUNDS;

  for (const [lat, lng] of [[b.south, b.west], [b.north, b.east],
    [b.south, b.east], [b.north, b.west]]) {
    assert.ok(circles.some((c) =>
      logic.distanceMeters(lat, lng, c.latitude, c.longitude) <= c.radius));
  }
});

test("classify: Google type and name agree -> high", () => {
  const r = logic.classifyPlace(place(), null);

  assert.equal(r.type, "fire");
  assert.equal(r.confidence, "high");
});

test("classify: type only -> medium; conflict -> low", () => {
  assert.equal(logic.classifyPlace(
      place({name: "Station 4", types: ["police"], primaryType: "police"}),
      null).confidence, "medium");

  const c = logic.classifyPlace(
      place({name: "BFP Sub-Station", types: ["police"],
        primaryType: "police"}), null);

  assert.equal(c.type, "police");
  assert.equal(c.confidence, "low");
});

test("classify: medical_center counts, clinics and pharmacies do not", () => {
  assert.equal(logic.classifyPlace(
      place({name: "Sunrise Care", types: ["medical_center"],
        primaryType: "medical_center"}), null).type, "medical");
  assert.equal(logic.classifyPlace(
      place({name: "Corner Pharmacy", types: ["pharmacy"],
        primaryType: "pharmacy"}), null).type, null);
  assert.equal(logic.classifyPlace(
      place({name: "Dr. Cruz Clinic", types: ["medical_clinic"],
        primaryType: "medical_clinic"}), null).type, null);
});

test("classify: name-only fallback and unrecognised", () => {
  const r = logic.classifyPlace(
      place({name: "Angeles City DRRMO", types: [], primaryType: ""}), null);

  assert.equal(r.type, "medical");
  assert.equal(r.confidence, "low");
  assert.equal(logic.classifyPlace(
      place({name: "Jollibee", types: ["restaurant"], primaryType: ""}),
      null).type, null);
});

test("phone numbers normalise like PhoneNumber.normalize", () => {
  assert.equal(logic.normalizeContactNumber("(045) 322 1234"), "0453221234");
  assert.equal(logic.normalizeContactNumber("0917 123 4567"), "09171234567");
  assert.equal(logic.normalizeContactNumber("+63 917 123 4567"),
      "09171234567");
  assert.equal(logic.normalizeContactNumber("+1 202 555 0100"), "");
  assert.equal(logic.normalizeContactNumber("call us"), "");
  assert.equal(logic.normalizeContactNumber("117"), "117");
  assert.equal(logic.normalizeContactNumber(""), "");
});

test("phone falls back to the international number", () => {
  assert.equal(logic.contactFromPlace(place({
    nationalPhone: "n/a", internationalPhone: "+63 45 322 1234",
  })), "0453221234");
});

test("name tokens drop filler words", () => {
  assert.deepEqual(logic.nameTokens("Angeles City Fire Station"), ["fire"]);
  assert.deepEqual(logic.nameTokens("Café Station 2"), ["cafe", "2"]);
});

const existing = [
  {id: "BFP-01", name: "Angeles City Fire Station", type: "fire",
    placeId: "", latitude: 15.1450, longitude: 120.5880},
  {id: "ACPO-04", name: "Police Station 4", type: "police",
    placeId: "gp-9", latitude: 15.15, longitude: 120.59},
  {id: "BFP-02", name: "Legacy Station", type: "fire",
    placeId: "", latitude: null, longitude: null},
];

test("match: placeId is exact regardless of name or type", () => {
  const m = logic.findExistingMatch(
      {placeId: "gp-9", name: "Renamed", type: "medical",
        latitude: 15.2, longitude: 120.6}, existing);

  assert.equal(m.stationId, "ACPO-04");
  assert.equal(m.strength, "exact");
});

test("match: same name nearby is strong", () => {
  const m = logic.findExistingMatch(
      place({placeId: "new", name: "BFP Angeles City Fire Station",
        type: "fire"}), existing);

  assert.equal(m.stationId, "BFP-01");
  assert.equal(m.strength, "strong");
});

test("match: same name far away is only possible", () => {
  const m = logic.findExistingMatch(
      {placeId: "x", name: "Angeles City Fire Station", type: "fire",
        latitude: 15.19, longitude: 120.63}, existing);

  assert.equal(m.strength, "possible");
});

test("match: legacy station without location matches by name", () => {
  const m = logic.findExistingMatch(
      {placeId: "x", name: "Legacy Station", type: "fire",
        latitude: 15.12, longitude: 120.6}, existing);

  assert.equal(m.stationId, "BFP-02");
  assert.equal(m.strength, "strong");
});

test("match: different type is never matched by name", () => {
  assert.equal(logic.findExistingMatch(
      {placeId: "x", name: "Angeles City Fire Station", type: "police",
        latitude: 15.145, longitude: 120.588}, existing), null);
});

test("buildCandidates filters closed, outside and unrecognised", () => {
  const entries = [
    place({placeId: "a"}),
    place({placeId: "b", businessStatus: "CLOSED_PERMANENTLY"}),
    place({placeId: "c", latitude: 14.5, longitude: 121.0}),
    place({placeId: "d", name: "Jollibee", types: ["restaurant"],
      primaryType: ""}),
  ].map((p) => ({place: p, hints: new Set()}));
  const {candidates, dropped} = logic.buildCandidates(entries, []);

  assert.equal(candidates.length, 1);
  assert.deepEqual(dropped, {closed: 1, outsideBounds: 1, unrecognised: 1});
  assert.equal(candidates[0].addressMentionsAngeles, true);
});

test("department prefixes are ACMS / ACPO / ACFS", () => {
  assert.deepEqual({...logic.STATION_ID_PREFIX},
      {medical: "ACMS", police: "ACPO", fire: "ACFS"});
});

test("station IDs are allocated per prefix and fit the pattern", () => {
  // Older manual IDs (BFP-01, MED-02) do not count toward the new prefixes.
  const used = new Set(["BFP-01", "MED-02", "ACFS-01", "ACFS-03", "ACPO-04"]);

  assert.equal(logic.allocateStationId("fire", used), "ACFS-04");
  assert.equal(logic.allocateStationId("police", used), "ACPO-05");
  assert.equal(logic.allocateStationId("medical", used), "ACMS-01");

  for (const t of logic.STATION_TYPES) {
    assert.match(logic.allocateStationId(t, new Set()),
        logic.STATION_ID_PATTERN);
  }

  const full = new Set(["ACFS-999"]);

  assert.equal(logic.allocateStationId("fire", full), null);
});

test("the sequence floor stops deleted or renamed IDs being reused", () => {
  // ACMS-05 once existed but is gone; ACMS-02 is the highest left.
  const used = new Set(["ACMS-01", "ACMS-02"]);

  assert.equal(logic.allocateStationId("medical", used, 5), "ACMS-06");
  assert.equal(logic.allocateStationId("medical", used, 0), "ACMS-03");
  // A floor below what exists changes nothing.
  assert.equal(logic.allocateStationId("medical", used, 1), "ACMS-03");
  // Bad floors are ignored.
  assert.equal(logic.allocateStationId("medical", used, NaN), "ACMS-03");
  assert.equal(logic.allocateStationId("medical", used, -4), "ACMS-03");
});

test("sequenceNumber and bumpSequence read only the matching prefix", () => {
  assert.equal(logic.sequenceNumber("ACMS", "ACMS-07"), 7);
  assert.equal(logic.sequenceNumber("ACMS", "ACMS-007"), 7);
  assert.equal(logic.sequenceNumber("ACMS", "ACPO-07"), 0);
  assert.equal(logic.sequenceNumber("ACMS", "XACMS-07"), 0);
  assert.equal(logic.sequenceNumber("ACMS", undefined), 0);

  const next = logic.bumpSequence({ACMS: 9, ACPO: 2},
      ["ACMS-04", "ACPO-11", "ACFS-03", "BFP-40"]);

  assert.deepEqual(next, {ACMS: 9, ACPO: 11, ACFS: 3});
});

test("validateStationIdChange cleans and checks the new ID", () => {
  const ok = logic.validateStationIdChange(" acms-01 ", "acms-12");

  assert.deepEqual(ok, {ok: true, oldId: "ACMS-01", newId: "ACMS-12",
    message: ""});

  for (const bad of ["", "   ", "ACMS", "ACMS-1", "A-01", "ACMS-1000",
    "ACMS_01", "ACMS 01", null, undefined, 12]) {
    assert.equal(logic.validateStationIdChange("ACMS-01", bad).ok, false,
        `should reject ${JSON.stringify(bad)}`);
  }

  assert.equal(logic.validateStationIdChange("ACMS-01", "acms-01").ok, false);
  assert.equal(logic.validateStationIdChange("", "ACMS-02").ok, false);
});

test("an ID change is blocked by every place that stores the ID", () => {
  const refs = logic.STATION_REFERENCES.map(([c, f]) => `${c}.${f}`);

  for (const expected of ["dispatcher.serviceID", "dispatcher.assignedAgencyID",
    "responders.serviceID", "teams.serviceID", "shifts.serviceID",
    "shiftExceptions.serviceID", "reports.serviceID", "responses.serviceID"]) {
    assert.ok(refs.includes(expected), `missing ${expected}`);
  }

  assert.equal(logic.DISCOVERED_SOURCE, "google_places");
});

test("validateImportItem enforces the rules the app enforces", () => {
  const ok = {action: "create", placeId: "p", name: "Angeles Fire",
    address: "x", latitude: 15.14, longitude: 120.58, type: "fire",
    contactNumber: "(045) 322 1234"};
  const good = logic.validateImportItem(ok);

  assert.ok(good.ok);
  assert.equal(good.item.contactNumber, "0453221234");
  assert.equal(good.item.address, "Angeles City, Pampanga");

  assert.equal(logic.validateImportItem({...ok, type: "x"}).ok, false);
  assert.equal(logic.validateImportItem({...ok, name: "ab"}).ok, false);
  assert.equal(logic.validateImportItem({...ok, latitude: 14}).ok, false);
  assert.equal(logic.validateImportItem({...ok, stationId: "bad"}).ok, false);
  assert.equal(logic.validateImportItem({...ok, stationId: "bfp-07"})
      .item.stationId, "BFP-07");
  assert.equal(logic.validateImportItem({...ok, action: "link"}).ok, false);
  assert.ok(logic.validateImportItem(
      {...ok, action: "link", linkStationId: "BFP-01", type: ""}).ok);
});

test("link never overwrites what the Super Admin set", () => {
  const item = {placeId: "p", latitude: 15.14, longitude: 120.58,
    address: "Google address", contactNumber: "0453221234"};
  const full = logic.planLinkUpdate({
    name: "Custom", contactNumber: "117", address: "Mine",
    location: {latitude: 15.1, longitude: 120.5}, isActive: false,
  }, item);

  assert.deepEqual(full.update, {placeId: "p", source: "google_places_linked"});
  assert.deepEqual(full.filled, []);

  const blank = logic.planLinkUpdate({name: "Legacy", contactNumber: ""}, item);

  assert.deepEqual(blank.filled.sort(), ["address", "contactNumber",
    "location"]);
  assert.ok(!("name" in blank.update) && !("isActive" in blank.update));

  assert.equal(logic.planLinkUpdate({placeId: "other"}, item).ok, false);
});

// --- client -----------------------------------------------------------

const json = (data, status = 200) => ({
  ok: status < 300, status, json: async () => data,
});
const raw = (id, extra = {}) => ({
  id, displayName: {text: `Place ${id}`}, formattedAddress: "Angeles",
  location: {latitude: 15.14, longitude: 120.58}, types: ["police"],
  primaryType: "police", ...extra,
});

test("field mask asks only for the listed fields", () => {
  const mask = fieldMask(true);

  assert.match(mask, /places\.nationalPhoneNumber/);
  assert.match(mask, /nextPageToken/);
  assert.ok(!mask.includes("*"));
  assert.ok(!fieldMask(false).includes("nextPageToken"));
});

test("discoverPlaces paginates, merges and records hints", async () => {
  const calls = [];
  const fetchImpl = async (url, init) => {
    const body = JSON.parse(init.body);

    calls.push({url, body, headers: init.headers});

    if (url.endsWith("searchText")) {
      return body.pageToken ?
        json({places: [raw("b")]}) :
        json({places: [raw("a")], nextPageToken: "t2"});
    }

    return json({places: [raw("a")]});
  };
  const plan = {
    text: [{label: "t", hint: "police", body: {textQuery: "q"}}],
    nearby: [{label: "n", hint: "police", body: {includedTypes: ["police"]}}],
  };
  const r = await discoverPlaces({apiKey: "K", fetchImpl, plan});

  assert.equal(r.requests, 3);
  assert.equal(r.found.size, 2);
  assert.ok(r.found.get("a").hints.has("police"));
  assert.equal(calls[0].headers["X-Goog-Api-Key"], "K");
  assert.ok(calls.some((c) => c.body.pageToken === "t2"));
});

test("one failing step is a warning; all failing throws", async () => {
  const plan = {
    text: [{label: "bad", hint: null, body: {}},
      {label: "good", hint: null, body: {}}],
    nearby: [],
  };
  let n = 0;
  const partial = await discoverPlaces({
    apiKey: "K", plan,
    fetchImpl: async () => (n++ === 0 ?
      json({error: {message: "nope"}}, 403) : json({places: [raw("a")]})),
  });

  assert.equal(partial.failures.length, 1);
  assert.equal(partial.found.size, 1);

  await assert.rejects(discoverPlaces({
    apiKey: "K", plan,
    fetchImpl: async () => json({error: {message: "denied"}}, 403),
  }), /denied/);
});
