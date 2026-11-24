"use strict";

/**
 * Pure helpers behind the Google Places station discovery and import.
 * No network, no Firestore: everything here is unit-tested (see
 * places_discovery.test.js).
 *
 * The callables that use these live in places_discovery.js; the HTTP client
 * is places_client.js.
 */

/**
 * The box discovery is restricted to.
 *
 * MIRROR of lib/utils/angeles_city_bounds.dart. places_discovery.test.js
 * fails when the two drift.
 */
const ANGELES_BOUNDS = Object.freeze({
  south: 15.1050,
  west: 120.5200,
  north: 15.1950,
  east: 120.6400,
});

const STATION_TYPES = Object.freeze(["medical", "police", "fire"]);

/**
 * Station ID prefixes for imported stations. IDs must match
 * STATION_ID_PATTERN (the same rule as firestore.rules and
 * Validators.stationId). The Super Admin can override an ID in the review
 * dialog, so these are only the suggested scheme.
 */
const STATION_ID_PREFIX = Object.freeze({
  fire: "ACFS",
  police: "ACPO",
  medical: "ACMS",
});

/**
 * Value of `source` on every station created by Discover Stations. It marks
 * the stations whose Station ID the Super Admin may still change. Kept as
 * "google_places" (what existing imports already carry), so no data
 * migration is needed. MIRROR of kDiscoveredStationSource in
 * lib/models/admin/emergency_service_model.dart.
 */
const DISCOVERED_SOURCE = "google_places";

/**
 * Where a Station ID can be referenced from. A Station ID can only change
 * while none of these documents point at it (see changeDiscoveredStationId).
 * Each entry is [collection, field].
 */
const STATION_REFERENCES = Object.freeze([
  ["dispatcher", "serviceID"],
  ["dispatcher", "assignedAgencyID"],
  ["responders", "serviceID"],
  ["responders", "assignedAgencyID"],
  ["teams", "serviceID"],
  ["vehicles", "serviceID"],
  ["shifts", "serviceID"],
  ["shiftExceptions", "serviceID"],
  ["reports", "serviceID"],
  ["responses", "serviceID"],
]);

const STATION_ID_PATTERN = /^[A-Z]{2,10}-[0-9]{2,3}$/;

/** MIRROR of stationContactOk() in firestore.rules. */
const CONTACT_PATTERN = /^(09[0-9]{9}|0[2-8][0-9]{7,8}|[0-9]{3,4})$/;

const MAX_IMPORT_ITEMS = 100;

const METERS_PER_DEGREE_LAT = 110574;
const METERS_PER_DEGREE_LNG_EQUATOR = 111320;

// Match distances (metres).
const SAME_NAME_RADIUS_M = 500;
const NEARBY_RADIUS_M = 75;

// ---------------------------------------------------------------------------
// Geometry
// ---------------------------------------------------------------------------

/**
 * @param {number} lat Latitude.
 * @param {number} lng Longitude.
 * @return {boolean} True when the point is inside ANGELES_BOUNDS.
 */
function inBounds(lat, lng) {
  return Number.isFinite(lat) && Number.isFinite(lng) &&
    lat >= ANGELES_BOUNDS.south && lat <= ANGELES_BOUNDS.north &&
    lng >= ANGELES_BOUNDS.west && lng <= ANGELES_BOUNDS.east;
}

/**
 * Great-circle distance.
 *
 * @param {number} aLat Latitude of point A.
 * @param {number} aLng Longitude of point A.
 * @param {number} bLat Latitude of point B.
 * @param {number} bLng Longitude of point B.
 * @return {number} Metres.
 */
function distanceMeters(aLat, aLng, bLat, bLng) {
  const rad = Math.PI / 180;
  const dLat = (bLat - aLat) * rad;
  const dLng = (bLng - aLng) * rad;
  const h = Math.sin(dLat / 2) ** 2 +
    Math.cos(aLat * rad) * Math.cos(bLat * rad) * Math.sin(dLng / 2) ** 2;

  return 2 * 6371000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

// ---------------------------------------------------------------------------
// Search plan
// ---------------------------------------------------------------------------

/**
 * Circles that together cover ANGELES_BOUNDS (Nearby Search returns at most
 * 20 places per call, so one big circle would miss stations).
 *
 * @param {number} rows Grid rows.
 * @param {number} cols Grid columns.
 * @return {Array<{latitude: number, longitude: number, radius: number}>}
 *     The circles.
 */
function coverageCircles(rows, cols) {
  const {south, west, north, east} = ANGELES_BOUNDS;
  const dLat = (north - south) / rows;
  const dLng = (east - west) / cols;
  const midLat = (south + north) / 2;
  const cellHeightM = dLat * METERS_PER_DEGREE_LAT;
  const cellWidthM = dLng * METERS_PER_DEGREE_LNG_EQUATOR *
    Math.cos(midLat * Math.PI / 180);
  // Half the cell diagonal covers the whole cell; 5% margin for rounding.
  const radius = Math.ceil(0.5 * Math.hypot(cellHeightM, cellWidthM) * 1.05);
  const circles = [];

  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      circles.push({
        latitude: south + dLat * (r + 0.5),
        longitude: west + dLng * (c + 0.5),
        radius: radius,
      });
    }
  }

  return circles;
}

/**
 * Every Places API (New) request one discovery run makes.
 *
 * Only Table A types are used as filters (fire_station, police, hospital):
 * medical_center and medical_clinic are response-only types and would be
 * rejected in includedTypes. Free-text queries catch local rescue / DRRMO /
 * medical-center listings that have no Table A type; their results are kept
 * only when classifyPlace() recognises them.
 *
 * @return {{text: Array<Object>, nearby: Array<Object>}} Steps. Each has a
 *     `label`, a request `body` and a `hint` (the station type a strictly
 *     typed query implies, or null).
 */
function buildSearchPlan() {
  const rectangle = {
    low: {latitude: ANGELES_BOUNDS.south, longitude: ANGELES_BOUNDS.west},
    high: {latitude: ANGELES_BOUNDS.north, longitude: ANGELES_BOUNDS.east},
  };
  const common = {languageCode: "en", regionCode: "PH"};

  const typedQueries = [
    ["fire station in Angeles City, Pampanga", "fire_station", "fire"],
    ["police station in Angeles City, Pampanga", "police", "police"],
    ["hospital in Angeles City, Pampanga", "hospital", "medical"],
  ];
  const freeQueries = [
    "Bureau of Fire Protection Angeles City",
    "Angeles City Police Office PNP",
    "Angeles City DRRMO rescue",
    "medical center in Angeles City, Pampanga",
    "emergency ambulance rescue Angeles City",
  ];

  const text = [
    ...typedQueries.map(([query, includedType, hint]) => ({
      label: `text:${includedType}`,
      hint: hint,
      body: {
        ...common,
        textQuery: query,
        includedType: includedType,
        strictTypeFiltering: true,
        locationRestriction: {rectangle: rectangle},
        pageSize: 20,
      },
    })),
    ...freeQueries.map((query) => ({
      label: `text:${query}`,
      hint: null,
      body: {
        ...common,
        textQuery: query,
        locationRestriction: {rectangle: rectangle},
        pageSize: 20,
      },
    })),
  ];

  const nearby = [];

  for (const [, includedType, hint] of typedQueries) {
    for (const circle of coverageCircles(2, 3)) {
      nearby.push({
        label: `nearby:${includedType}`,
        hint: hint,
        body: {
          ...common,
          includedTypes: [includedType],
          maxResultCount: 20,
          rankPreference: "DISTANCE",
          locationRestriction: {
            circle: {
              center: {
                latitude: circle.latitude,
                longitude: circle.longitude,
              },
              radius: circle.radius,
            },
          },
        },
      });
    }
  }

  return {text, nearby};
}

// ---------------------------------------------------------------------------
// Place mapping, classification, phone
// ---------------------------------------------------------------------------

/**
 * Turns one Places API (New) place into the flat shape used here, or null
 * when it has no usable id / coordinates.
 *
 * @param {Object} raw A `places[]` entry.
 * @return {?Object} The flat place.
 */
function mapPlace(raw) {
  if (!raw || typeof raw.id !== "string" || raw.id.length === 0) return null;

  const loc = raw.location;

  if (!loc || !Number.isFinite(loc.latitude) ||
      !Number.isFinite(loc.longitude)) {
    return null;
  }

  const display = raw.displayName && typeof raw.displayName.text === "string" ?
    raw.displayName.text : "";

  return {
    placeId: raw.id,
    name: cleanText(display),
    address: cleanText(raw.formattedAddress || ""),
    latitude: loc.latitude,
    longitude: loc.longitude,
    types: Array.isArray(raw.types) ? raw.types.filter(isString) : [],
    primaryType: isString(raw.primaryType) ? raw.primaryType : "",
    nationalPhone: isString(raw.nationalPhoneNumber) ?
      raw.nationalPhoneNumber : "",
    internationalPhone: isString(raw.internationalPhoneNumber) ?
      raw.internationalPhoneNumber : "",
    websiteUri: isString(raw.websiteUri) ? raw.websiteUri : "",
    businessStatus: isString(raw.businessStatus) ? raw.businessStatus : "",
  };
}

/**
 * @param {*} value Anything.
 * @return {boolean} True for a string.
 */
function isString(value) {
  return typeof value === "string";
}

/**
 * Same clean-up as Validators.clean in the app: control characters become
 * spaces, runs of whitespace collapse, ends are trimmed.
 *
 * @param {*} value Text.
 * @return {string} Cleaned text.
 */
function cleanText(value) {
  // eslint-disable-next-line no-control-regex
  return String(value || "").replace(/[\u0000-\u001F\u007F]/g, " ")
      .replace(/\s+/g, " ").trim();
}

const TYPE_RULES = Object.freeze([
  {
    type: "fire",
    googleTypes: ["fire_station"],
    name: new RegExp(
        "\\b(bfp|bureau of fire|" +
        "fire\\s*(station|department|marshal|sub-?station))\\b", "i"),
  },
  {
    type: "police",
    googleTypes: ["police"],
    name: /\b(pnp|acpo|police|pcp)\b/i,
  },
  {
    type: "medical",
    googleTypes: ["hospital", "general_hospital", "medical_center"],
    name: new RegExp(
        "\\b(hospital|ospital|medical (center|centre)|drrmo|rescue|" +
        "ambulance|red cross)\\b", "i"),
  },
]);

/**
 * Infers the department (our `type`) of a place.
 *
 * Google's types win; the name is a fallback and a cross-check.
 * medical_clinic, doctor, pharmacy etc. are deliberately NOT medical
 * stations.
 *
 * @param {Object} place A mapPlace() result.
 * @param {?string} hint Station type implied by a strictly typed query.
 * @return {{type: ?string, confidence: string, reason: string}} Type is null
 *     when nothing recognises the place. Confidence is high, medium or low.
 */
function classifyPlace(place, hint) {
  const googleTypes = new Set(place.types);

  if (place.primaryType) googleTypes.add(place.primaryType);

  const typeHits = TYPE_RULES.filter(
      (rule) => rule.googleTypes.some((t) => googleTypes.has(t)),
  );
  const nameHits = TYPE_RULES.filter((rule) => rule.name.test(place.name));

  if (typeHits.length > 0) {
    const byPrimary = typeHits.find(
        (rule) => rule.googleTypes.includes(place.primaryType),
    );
    const chosen = byPrimary || typeHits[0];
    const nameAgrees = nameHits.some((rule) => rule.type === chosen.type);

    if (nameAgrees) {
      return {
        type: chosen.type,
        confidence: "high",
        reason: "Google category and station name agree.",
      };
    }

    if (nameHits.length === 0) {
      return {
        type: chosen.type,
        confidence: "medium",
        reason: "From Google's place category.",
      };
    }

    return {
      type: chosen.type,
      confidence: "low",
      reason: `Google says ${chosen.type} but the name suggests ` +
        `${nameHits[0].type}. Check it.`,
    };
  }

  if (hint && STATION_TYPES.includes(hint)) {
    return {
      type: hint,
      confidence: "low",
      reason: "Matched a search for this department only.",
    };
  }

  if (nameHits.length === 1) {
    return {
      type: nameHits[0].type,
      confidence: "low",
      reason: "Guessed from the name only.",
    };
  }

  return {type: null, confidence: "low", reason: "Not recognised."};
}

/**
 * @param {*} raw A phone number as Google formats it ("(045) 322 1234").
 * @return {boolean} True when it is a valid station contact in canonical
 *     digits.
 */
function isValidStationContact(raw) {
  return CONTACT_PATTERN.test(String(raw));
}

/**
 * Reduces a phone number to the canonical digits the app stores (mirror of
 * PhoneNumber.normalize in validators.dart), or "" when it is not a number
 * firestore.rules would accept.
 *
 * @param {*} raw The number as Google returned it.
 * @return {string} Canonical digits, or "".
 */
function normalizeContactNumber(raw) {
  const text = String(raw || "").trim();

  if (text.length === 0 || !/^\+?[0-9()\-\s]+$/.test(text)) return "";

  let digits = text.replace(/\D/g, "");

  if (text.startsWith("+")) {
    if (!digits.startsWith("63")) return "";

    digits = "0" + digits.slice(2);
  } else if (digits.startsWith("63") && digits.length === 12) {
    digits = "0" + digits.slice(2);
  }

  return isValidStationContact(digits) ? digits : "";
}

/**
 * @param {Object} place A mapPlace() result.
 * @return {string} The first usable contact number, or "".
 */
function contactFromPlace(place) {
  return normalizeContactNumber(place.nationalPhone) ||
    normalizeContactNumber(place.internationalPhone);
}

// ---------------------------------------------------------------------------
// Duplicate detection
// ---------------------------------------------------------------------------

const NAME_NOISE = new Set([
  "the", "of", "and", "city", "angeles", "pampanga", "philippines",
  "station", "office", "ph",
]);

/**
 * @param {string} text A station name.
 * @return {Array<string>} Lower-case, accent-free tokens without filler
 *     words ("Angeles City Fire Station" -> ["fire"]).
 */
function nameTokens(text) {
  return String(text || "")
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, " ")
      .split(" ")
      .filter((t) => t.length > 0 && !NAME_NOISE.has(t));
}

/**
 * @param {Array<string>} a Tokens.
 * @param {Array<string>} b Tokens.
 * @return {number} Jaccard overlap, 0..1.
 */
function tokenOverlap(a, b) {
  const sa = new Set(a);
  const sb = new Set(b);

  if (sa.size === 0 || sb.size === 0) return 0;

  let shared = 0;

  for (const t of sa) if (sb.has(t)) shared++;

  return shared / (sa.size + sb.size - shared);
}

const STRENGTH_RANK = Object.freeze({exact: 3, strong: 2, possible: 1});

/**
 * Finds the existing station a discovered place most likely is.
 *
 * - exact: the station already carries this Google placeId.
 * - strong: same type and the same name (within 500 m, or the station has no
 *   location), or a similar name within 75 m.
 * - possible: same name far away, or same type within 75 m under another
 *   name. Shown as a warning; never merged automatically.
 *
 * @param {Object} candidate {placeId, name, type, latitude, longitude}.
 * @param {Array<Object>} existing {id, name, type, placeId, latitude,
 *     longitude} for every emergencyServices document.
 * @return {?Object} {stationId, stationName, strength, matchedBy,
 *     distanceMeters} or null.
 */
function findExistingMatch(candidate, existing) {
  const candTokens = nameTokens(candidate.name);
  const candKey = candTokens.join(" ");
  let best = null;

  /**
   * @param {Object} station The existing station.
   * @param {string} strength exact, strong or possible.
   * @param {string} matchedBy Why.
   * @param {?number} distance Metres, or null.
   */
  const consider = (station, strength, matchedBy, distance) => {
    const better = best === null ||
      STRENGTH_RANK[strength] > STRENGTH_RANK[best.strength] ||
      (STRENGTH_RANK[strength] === STRENGTH_RANK[best.strength] &&
        distance !== null &&
        (best.distanceMeters === null || distance < best.distanceMeters));

    if (!better) return;

    best = {
      stationId: station.id,
      stationName: station.name,
      strength: strength,
      matchedBy: matchedBy,
      distanceMeters: distance === null ? null : Math.round(distance),
    };
  };

  for (const station of existing) {
    if (station.placeId && station.placeId === candidate.placeId) {
      consider(station, "exact", "placeId", null);
      continue;
    }

    if (station.type !== candidate.type) continue;

    const hasLocation = Number.isFinite(station.latitude) &&
      Number.isFinite(station.longitude);
    const distance = hasLocation ?
      distanceMeters(
          candidate.latitude, candidate.longitude,
          station.latitude, station.longitude,
      ) : null;
    const stationTokens = nameTokens(station.name);
    const sameName = candKey.length > 0 &&
      candKey === stationTokens.join(" ");
    const similar = tokenOverlap(candTokens, stationTokens) >= 0.5;

    if (sameName && distance === null) {
      consider(station, "strong", "name", null);
    } else if (sameName && distance <= SAME_NAME_RADIUS_M) {
      consider(station, "strong", "nameAndLocation", distance);
    } else if (distance !== null && distance <= NEARBY_RADIUS_M && similar) {
      consider(station, "strong", "nearbySimilarName", distance);
    } else if (sameName) {
      consider(station, "possible", "name", distance);
    } else if (distance !== null && distance <= NEARBY_RADIUS_M) {
      consider(station, "possible", "nearby", distance);
    }
  }

  return best;
}

// ---------------------------------------------------------------------------
// Turning raw results into review candidates
// ---------------------------------------------------------------------------

/**
 * Filters, classifies and annotates raw places for the review dialog.
 *
 * @param {Iterable<{place: Object, hints: Set<string>}>} found Places keyed
 *     by id, each with the type hints of the strict queries that returned it.
 * @param {Array<Object>} existing Existing stations (see findExistingMatch).
 * @return {{candidates: Array<Object>, dropped: Object}} Sorted candidates
 *     and counts of what was dropped and why.
 */
function buildCandidates(found, existing) {
  const dropped = {closed: 0, outsideBounds: 0, unrecognised: 0};
  const candidates = [];

  for (const {place, hints} of found) {
    if (place.businessStatus === "CLOSED_PERMANENTLY") {
      dropped.closed++;
      continue;
    }

    if (!inBounds(place.latitude, place.longitude)) {
      dropped.outsideBounds++;
      continue;
    }

    if (place.name.length === 0) {
      dropped.unrecognised++;
      continue;
    }

    const hint = hints.size === 1 ? [...hints][0] : null;
    const cls = classifyPlace(place, hint);

    if (cls.type === null) {
      dropped.unrecognised++;
      continue;
    }

    const base = {
      placeId: place.placeId,
      name: place.name,
      address: place.address,
      latitude: place.latitude,
      longitude: place.longitude,
      contactNumber: contactFromPlace(place),
      phoneRaw: place.nationalPhone || place.internationalPhone,
      websiteUri: place.websiteUri,
      primaryType: place.primaryType,
      types: place.types.slice(0, 20),
      type: cls.type,
      confidence: cls.confidence,
      reason: cls.reason,
      // The box also takes in parts of Mabalacat, Magalang and Porac.
      addressMentionsAngeles: /angeles/i.test(place.address),
    };

    candidates.push({
      ...base,
      match: findExistingMatch(base, existing),
    });
  }

  const typeOrder = {fire: 0, police: 1, medical: 2};

  candidates.sort((a, b) =>
    (typeOrder[a.type] - typeOrder[b.type]) || a.name.localeCompare(b.name),
  );

  return {candidates, dropped};
}

// ---------------------------------------------------------------------------
// Import
// ---------------------------------------------------------------------------

/**
 * @param {string} prefix A station ID prefix, e.g. ACMS.
 * @param {string} id A Station ID.
 * @return {number} The number in `<prefix>-##`, or 0 when the ID does not
 *     use that prefix.
 */
function sequenceNumber(prefix, id) {
  const m = new RegExp(`^${prefix}-([0-9]{2,3})$`).exec(String(id || ""));

  return m ? Number(m[1]) : 0;
}

/**
 * Next free Station ID for a department, e.g. ACMS-03.
 *
 * Numbers only ever go up: the next one is above BOTH the highest ID that
 * exists now AND `floor`, the highest number ever handed out (kept in
 * counters/stationIdSequence). The floor is what stops a deleted or renamed
 * station's ID from being reused, which would attach old reports and
 * responses to a different station.
 *
 * @param {string} type fire, police or medical.
 * @param {Set<string>} usedIds Upper-case IDs already in use (the caller adds
 *     each ID it allocates).
 * @param {number} [floor] Highest number ever allocated for this prefix.
 * @return {?string} The ID, or null when 01..999 are all taken.
 */
function allocateStationId(type, usedIds, floor = 0) {
  const prefix = STATION_ID_PREFIX[type];
  const pattern = new RegExp(`^${prefix}-([0-9]{2,3})$`);
  let highest = Number.isFinite(floor) && floor > 0 ? Math.floor(floor) : 0;

  for (const id of usedIds) {
    const m = pattern.exec(id);

    if (m) highest = Math.max(highest, Number(m[1]));
  }

  for (let n = highest + 1; n <= 999; n++) {
    const id = `${prefix}-${String(n).padStart(2, "0")}`;

    if (!usedIds.has(id)) return id;
  }

  return null;
}

/**
 * Checks a Station ID change request (pure; the callable adds the
 * database checks).
 *
 * @param {*} oldId Current Station ID.
 * @param {*} newId Requested Station ID.
 * @return {{ok: boolean, oldId: string, newId: string, message: string}}
 *     The cleaned (trimmed, upper-case) IDs.
 */
function validateStationIdChange(oldId, newId) {
  const clean = (v) => (typeof v === "string" ? v.trim().toUpperCase() : "");
  const from = clean(oldId);
  const to = clean(newId);
  const fail = (message) => ({ok: false, oldId: from, newId: to, message});

  if (from === "") return fail("Missing current Station ID.");
  if (to === "") return fail("Station ID is required.");

  if (!STATION_ID_PATTERN.test(to)) {
    return fail("Station ID must be capital letters, a hyphen, then 2-3 " +
      "digits (e.g. ACMS-04).");
  }

  if (to === from) return fail("That is already this station's ID.");

  return {ok: true, oldId: from, newId: to, message: ""};
}

/**
 * @param {Object<string, number>} sequence Current counters, by prefix.
 * @param {Iterable<string>} ids Station IDs that were just used or taken.
 * @return {Object<string, number>} A new object where every known prefix is
 *     at least as high as the highest number in `ids`.
 */
function bumpSequence(sequence, ids) {
  const next = {...sequence};

  for (const id of ids) {
    for (const prefix of Object.values(STATION_ID_PREFIX)) {
      const n = sequenceNumber(prefix, id);

      if (n > (Number(next[prefix]) || 0)) next[prefix] = n;
    }
  }

  return next;
}

/**
 * Validates and cleans one import item sent by the app. The app is trusted
 * no more than any client: firestore.rules would reject bad values on a
 * direct write, so the same limits apply here (the Admin SDK bypasses
 * rules).
 *
 * @param {Object} raw One item.
 * @return {{ok: boolean, item: ?Object, message: string}} The cleaned item.
 */
function validateImportItem(raw) {
  const fail = (message) => ({ok: false, item: null, message});

  if (!raw || typeof raw !== "object") return fail("Invalid item.");

  const action = raw.action;

  if (action !== "create" && action !== "link") {
    return fail("Unknown action.");
  }

  const placeId = cleanText(raw.placeId);

  if (placeId.length === 0 || placeId.length > 300) {
    return fail("Missing Google place ID.");
  }

  const stationName = cleanText(raw.name).slice(0, 100);

  if (stationName.length < 3) return fail("Name is too short.");

  const lat = Number(raw.latitude);
  const lng = Number(raw.longitude);

  if (!inBounds(lat, lng)) return fail("Outside Angeles City bounds.");

  const type = raw.type;

  if (action === "create" && !STATION_TYPES.includes(type)) {
    return fail("Choose a department.");
  }

  let address = cleanText(raw.address).slice(0, 250);

  if (address.length < 5) address = "Angeles City, Pampanga";

  let stationId = "";

  if (action === "create" && raw.stationId) {
    stationId = String(raw.stationId).trim().toUpperCase();

    if (!STATION_ID_PATTERN.test(stationId)) {
      return fail("Station ID must look like ACPO-04.");
    }
  }

  let linkStationId = "";

  if (action === "link") {
    linkStationId = String(raw.linkStationId || "").trim();

    if (linkStationId.length === 0) return fail("Pick the station to link.");
  }

  return {
    ok: true,
    message: "",
    item: {
      action: action,
      placeId: placeId,
      name: stationName,
      address: address,
      latitude: lat,
      longitude: lng,
      type: STATION_TYPES.includes(type) ? type : "",
      contactNumber: normalizeContactNumber(raw.contactNumber),
      primaryType: cleanText(raw.primaryType).slice(0, 80),
      websiteUri: cleanText(raw.websiteUri).slice(0, 500),
      stationId: stationId,
      linkStationId: linkStationId,
    },
  };
}

/**
 * The Google-owned fields stored beside a station. Plain values only; the
 * caller adds the server timestamp.
 *
 * @param {Object} item A validated import item.
 * @return {Object} `googlePlace` without its timestamp.
 */
function googlePlaceFields(item) {
  return {
    primaryType: item.primaryType,
    websiteUri: item.websiteUri,
  };
}

/**
 * What linking a Google place to an EXISTING station may change.
 *
 * Never touched: name, type, isActive, document ID, credentials, anything
 * not listed here. A blank field is filled; a field the Super Admin already
 * set is left alone.
 *
 * @param {Object} existing The station's current data.
 * @param {Object} item A validated "link" item.
 * @return {{ok: boolean, message: string, update: ?Object,
 *     filled: Array<string>}} The plain-field update.
 */
function planLinkUpdate(existing, item) {
  if (existing.placeId && existing.placeId !== item.placeId) {
    return {
      ok: false,
      message: "Already linked to a different Google place.",
      update: null,
      filled: [],
    };
  }

  const update = {placeId: item.placeId};
  const filled = [];

  if (!existing.source) update.source = "google_places_linked";

  const hasLocation = existing.location &&
    Number.isFinite(existing.location.latitude);

  if (!hasLocation) {
    update.location = {latitude: item.latitude, longitude: item.longitude};
    filled.push("location");
  }

  if (!cleanText(existing.contactNumber) && item.contactNumber) {
    update.contactNumber = item.contactNumber;
    filled.push("contactNumber");
  }

  if (!cleanText(existing.address) && item.address) {
    update.address = item.address;
    filled.push("address");
  }

  return {ok: true, message: "", update, filled};
}

module.exports = {
  ANGELES_BOUNDS,
  STATION_TYPES,
  STATION_ID_PREFIX,
  STATION_ID_PATTERN,
  DISCOVERED_SOURCE,
  STATION_REFERENCES,
  MAX_IMPORT_ITEMS,
  inBounds,
  distanceMeters,
  coverageCircles,
  buildSearchPlan,
  mapPlace,
  cleanText,
  classifyPlace,
  normalizeContactNumber,
  isValidStationContact,
  contactFromPlace,
  nameTokens,
  findExistingMatch,
  buildCandidates,
  sequenceNumber,
  allocateStationId,
  validateStationIdChange,
  bumpSequence,
  validateImportItem,
  googlePlaceFields,
  planLinkUpdate,
};
