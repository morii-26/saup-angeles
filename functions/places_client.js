"use strict";

/**
 * Thin client for Places API (New): Text Search and Nearby Search.
 *
 * Runs on the server only, so the API key never reaches the browser and
 * CORS is not an issue (the Flutter app talks to a callable, not to Google).
 * `fetch` is injected so tests can run without the network.
 */

const {mapPlace} = require("./places_discovery_logic");

const API_ROOT = "https://places.googleapis.com/v1";
const MAX_PAGES = 3;
const REQUEST_TIMEOUT_MS = 20000;

// Pro SKU: id, displayName, formattedAddress, location, types, primaryType,
// businessStatus. Enterprise SKU (billed higher per request): the phone
// numbers and websiteUri. Nothing else is requested.
const PLACE_FIELDS = Object.freeze([
  "id",
  "displayName",
  "formattedAddress",
  "location",
  "types",
  "primaryType",
  "businessStatus",
  "nationalPhoneNumber",
  "internationalPhoneNumber",
  "websiteUri",
]);

/**
 * @param {boolean} paged Whether nextPageToken is needed (Text Search).
 * @return {string} The X-Goog-FieldMask value.
 */
function fieldMask(paged) {
  const fields = PLACE_FIELDS.map((f) => `places.${f}`);

  if (paged) fields.push("nextPageToken");

  return fields.join(",");
}

/**
 * @param {number} ms Milliseconds.
 * @return {Promise<void>} Resolves after the delay.
 */
function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * POSTs one request, retrying once on 429 / 5xx.
 *
 * @param {Function} fetchImpl fetch.
 * @param {string} url Endpoint.
 * @param {string} apiKey The server key.
 * @param {string} mask X-Goog-FieldMask.
 * @param {Object} body JSON body.
 * @return {Promise<Object>} Parsed response.
 */
async function postJson(fetchImpl, url, apiKey, mask, body) {
  let lastError = null;

  for (let attempt = 0; attempt < 2; attempt++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);

    try {
      const response = await fetchImpl(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": apiKey,
          "X-Goog-FieldMask": mask,
        },
        body: JSON.stringify(body),
        signal: controller.signal,
      });

      if (response.ok) return await response.json();

      let message = `HTTP ${response.status}`;

      try {
        const data = await response.json();

        if (data && data.error && data.error.message) {
          message = data.error.message;
        }
      } catch (_) {
        // Keep the HTTP status as the message.
      }

      lastError = Object.assign(new Error(message), {status: response.status});

      if (response.status !== 429 && response.status < 500) throw lastError;
    } catch (error) {
      lastError = error.status ?
        error : Object.assign(new Error(error.message), {status: 0});

      if (lastError.status && lastError.status < 500 &&
          lastError.status !== 429) {
        throw lastError;
      }
    } finally {
      clearTimeout(timer);
    }

    if (attempt === 0) await sleep(400);
  }

  throw lastError;
}

/**
 * Runs one plan step and returns every place it found.
 *
 * @param {Object} step {kind, body, label, hint}.
 * @param {{fetchImpl: Function, apiKey: string}} deps Dependencies.
 * @return {Promise<{places: Array<Object>, requests: number}>} Raw places.
 */
async function runStep(step, deps) {
  const places = [];
  let requests = 0;

  if (step.kind === "nearby") {
    const data = await postJson(
        deps.fetchImpl, `${API_ROOT}/places:searchNearby`, deps.apiKey,
        fieldMask(false), step.body,
    );

    requests++;
    places.push(...(data.places || []));

    return {places, requests};
  }

  let pageToken = "";

  for (let page = 0; page < MAX_PAGES; page++) {
    const body = pageToken ? {...step.body, pageToken} : step.body;
    const data = await postJson(
        deps.fetchImpl, `${API_ROOT}/places:searchText`, deps.apiKey,
        fieldMask(true), body,
    );

    requests++;
    places.push(...(data.places || []));
    pageToken = data.nextPageToken || "";

    if (!pageToken) break;
  }

  return {places, requests};
}

/**
 * Runs the whole plan (a few steps at a time) and merges the results.
 *
 * A failed step is recorded, not fatal, so one bad query cannot hide the
 * rest. If EVERY step fails the first error is thrown.
 *
 * @param {Object} options
 * @param {string} options.apiKey The server key.
 * @param {Function} options.fetchImpl fetch.
 * @param {{text: Array<Object>, nearby: Array<Object>}} options.plan Plan.
 * @param {number} [options.concurrency] Parallel steps.
 * @return {Promise<{found: Map<string, Object>, requests: number,
 *     failures: Array<{label: string, status: number, message: string}>}>}
 *     `found` maps placeId -> {place, hints}.
 */
async function discoverPlaces({apiKey, fetchImpl, plan, concurrency = 4}) {
  const steps = [
    ...plan.text.map((s) => ({...s, kind: "text"})),
    ...plan.nearby.map((s) => ({...s, kind: "nearby"})),
  ];
  const found = new Map();
  const failures = [];
  let requests = 0;
  let succeeded = 0;
  let next = 0;
  let firstError = null;

  /** Worker loop: takes the next step until none are left. */
  const worker = async () => {
    while (next < steps.length) {
      const step = steps[next++];

      try {
        const result = await runStep(step, {fetchImpl, apiKey});

        requests += result.requests;
        succeeded++;

        for (const raw of result.places) {
          const place = mapPlace(raw);

          if (!place) continue;

          const entry = found.get(place.placeId) ||
            {place: place, hints: new Set()};

          if (step.hint) entry.hints.add(step.hint);

          found.set(place.placeId, entry);
        }
      } catch (error) {
        firstError = firstError || error;
        failures.push({
          label: step.label,
          status: error.status || 0,
          message: error.message,
        });
      }
    }
  };

  await Promise.all(
      Array.from({length: Math.min(concurrency, steps.length)}, worker),
  );

  if (succeeded === 0 && firstError) throw firstError;

  return {found, requests, failures};
}

module.exports = {discoverPlaces, fieldMask, PLACE_FIELDS, MAX_PAGES};
