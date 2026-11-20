/**
 * Pure rules for archiving report media inside a backup (see
 * backup_media.js and backup.js).
 *
 * No firebase imports, so they are unit-tested with `node --test`
 * (backup_media_logic.test.js).
 *
 * What counts as media: ONLY the fields the dashboards render, found by
 * name, never by scanning every string of a document:
 *
 *   reports.attachments[]              a URL string, or a map with
 *                                      url / downloadURL / downloadUrl / link
 *   reports.reporterSnapshot.photoPath the frozen profile picture (a Storage
 *                                      path under profileSnapshots/)
 *   responses.responderAttachments[]   maps with a `url`
 *
 * Security: these fields are written by reporters and responders, so they
 * are NOT trusted. Without a check, a doctored URL would make the server
 * copy somebody else's file (an ID document, say) into a backup that a
 * dispatcher can download. So a value is only ever read when
 *
 *   - it points into THIS project's Storage bucket (never an arbitrary
 *     address: fetching those would be a server-side request forgery hole),
 *   - and its path starts with one of ALLOWED_PREFIXES.
 *
 * Anything else is recorded as "skipped" with a reason and keeps its link.
 */

"use strict";

const crypto = require("crypto");

const {parsePhotoSource} = require("./profile_photo_archive");

// Where the apps put report and response media. CONFIRM these against the
// mobile app's upload paths; override without a code change by setting
// BACKUP_MEDIA_PREFIXES (comma separated, e.g. "reports/,incident_media/").
const DEFAULT_PREFIXES = Object.freeze([
  "reports/",
  "responses/",
  "profileSnapshots/",
]);

// Never archive our own backups into a backup.
const FORBIDDEN_PREFIXES = Object.freeze(["backups/"]);

const URL_KEYS = Object.freeze(["url", "downloadURL", "downloadUrl", "link"]);
const TYPE_KEYS = Object.freeze(["type", "mimeType", "contentType", "kind"]);
const NAME_KEYS = Object.freeze(["name", "fileName"]);

const KEY_PATTERN = /^[a-f0-9]{40}$/;

const EXTENSION_BY_TYPE = Object.freeze({
  "image/jpeg": "jpg",
  "image/jpg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "image/gif": "gif",
  "image/heic": "heic",
  "video/mp4": "mp4",
  "video/quicktime": "mov",
  "video/webm": "webm",
  "audio/mpeg": "mp3",
  "audio/mp4": "m4a",
  "audio/aac": "aac",
  "audio/wav": "wav",
  "audio/ogg": "ogg",
  "application/pdf": "pdf",
});

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * @param {?string} configured The BACKUP_MEDIA_PREFIXES value, if any.
 * @return {string[]} Allowed path prefixes, each ending in "/".
 */
function allowedPrefixes(configured) {
  const wanted = clean(configured)
      .split(",")
      .map((p) => p.trim())
      .filter((p) => p !== "" && !p.startsWith("/") && !p.includes(".."))
      .map((p) => (p.endsWith("/") ? p : `${p}/`))
      .filter((p) => !FORBIDDEN_PREFIXES.some((f) => p.startsWith(f)));

  return wanted.length > 0 ? wanted : [...DEFAULT_PREFIXES];
}

/**
 * First non-empty string among [keys] of [map].
 *
 * @param {Object} map A plain object.
 * @param {string[]} keys Keys to try, in order.
 * @return {?{key: string, value: string}} The hit, or null.
 */
function firstString(map, keys) {
  for (const key of keys) {
    const value = clean(map[key]);

    if (value !== "") return {key, value};
  }

  return null;
}

/**
 * Every media reference of one document.
 *
 * @param {string} collection "reports" or "responses" (others have none).
 * @param {string} id The document id.
 * @param {Object} data The document's data.
 * @return {Array<Object>} {c, id, f, kind, raw, name, contentType}: `f` is
 *     the dotted path of the field that holds the value (array positions are
 *     numbers: "attachments.0.url"), `kind` is "url" or "path".
 */
function extractMediaRefs(collection, id, data) {
  const refs = [];

  if (!data || typeof data !== "object") return refs;

  const push = (f, raw, kind, name, contentType) => {
    refs.push({c: collection, id, f, kind, raw, name, contentType});
  };

  const eachMap = (field, urlKeys) => {
    const list = Array.isArray(data[field]) ? data[field] : [];

    list.forEach((item, i) => {
      if (typeof item === "string" && urlKeys === URL_KEYS) {
        const value = clean(item);

        if (value !== "") push(`${field}.${i}`, value, "url", "", "");

        return;
      }

      if (!item || typeof item !== "object" || Array.isArray(item)) return;

      const hit = firstString(item, urlKeys);

      if (!hit) return;

      const name = firstString(item, NAME_KEYS);
      const type = firstString(item, TYPE_KEYS);

      push(
          `${field}.${i}.${hit.key}`,
          hit.value,
          "url",
          name ? name.value : "",
          type ? type.value : "",
      );
    });
  };

  if (collection === "reports") {
    eachMap("attachments", URL_KEYS);

    const snapshot = data.reporterSnapshot;
    const photo = snapshot && typeof snapshot === "object" ?
      clean(snapshot.photoPath) : "";

    if (photo !== "") {
      push("reporterSnapshot.photoPath", photo, "path", "", "image");
    }
  }

  if (collection === "responses") {
    eachMap("responderAttachments", ["url"]);
  }

  return refs;
}

/**
 * "my-app.appspot.com" and "my-app.firebasestorage.app" are the two names
 * Firebase has used for the same default bucket; old URLs carry either.
 *
 * @param {string} bucket A bucket name.
 * @return {string} A name that is equal for both forms.
 */
function bucketIdentity(bucket) {
  return String(bucket || "")
      .toLowerCase()
      .replace(/\.(appspot\.com|firebasestorage\.app)$/, "");
}

/**
 * Whether [path] may be archived: inside this app's media folders, never a
 * traversal, never one of the backups themselves.
 *
 * @param {string} path An object path inside the bucket.
 * @param {string[]} prefixes From allowedPrefixes().
 * @return {boolean} True when allowed.
 */
function isAllowedPath(path, prefixes) {
  if (typeof path !== "string" || path === "") return false;
  if (path.startsWith("/") || path.includes("..")) return false;
  if (path.includes("\0") || path.endsWith("/")) return false;
  if (FORBIDDEN_PREFIXES.some((f) => path.startsWith(f))) return false;

  return prefixes.some((p) => path.startsWith(p));
}

/**
 * Where a reference points, and whether it may be read.
 *
 * @param {Object} ref One item of extractMediaRefs().
 * @param {string} defaultBucket The project's default Storage bucket.
 * @param {string[]} prefixes From allowedPrefixes().
 * @return {Object} {ok: true, bucket, path, token} or {ok: false, reason}
 *     where reason is "external", "not_allowed" or "empty".
 */
function resolveSource(ref, defaultBucket, prefixes) {
  const parsed = parsePhotoSource(ref.raw, defaultBucket);

  if (!parsed) {
    // Not a Storage address and not something we may fetch.
    return {ok: false, reason: /^https?:\/\//i.test(ref.raw) ?
      "external" : "not_allowed"};
  }

  if (parsed.kind !== "storage") return {ok: false, reason: "external"};

  if (bucketIdentity(parsed.bucket) !== bucketIdentity(defaultBucket)) {
    return {ok: false, reason: "not_allowed"};
  }

  if (!isAllowedPath(parsed.path, prefixes)) {
    return {ok: false, reason: "not_allowed"};
  }

  return {
    ok: true,
    bucket: defaultBucket,
    path: parsed.path,
    token: tokenOf(ref.raw),
  };
}

/**
 * The download token of a Firebase Storage URL ("" when it has none).
 *
 * @param {string} raw The stored value.
 * @return {string} The token.
 */
function tokenOf(raw) {
  if (!/^https:\/\//i.test(raw)) return "";

  try {
    return clean(new URL(raw).searchParams.get("token"));
  } catch (e) {
    return "";
  }
}

/**
 * The identity of a stored object's CONTENT AT A MOMENT: its path and
 * generation. A file that is replaced gets a new generation, so it is a new
 * blob; an untouched one keeps its key from day to day, which is what lets
 * every daily backup reuse yesterday's copy instead of copying again.
 *
 * @param {string} bucket The bucket name.
 * @param {string} path The object path.
 * @param {string|number} generation The object's generation.
 * @return {string} 40 hex characters.
 */
function blobKey(bucket, path, generation) {
  return crypto
      .createHash("sha256")
      .update(`${bucketIdentity(bucket)}\n${path}\n${generation}`)
      .digest("hex")
      .slice(0, 40);
}

/**
 * @param {*} key A blob key read from a file.
 * @return {boolean} True when it is a well formed key.
 */
function isValidKey(key) {
  return typeof key === "string" && KEY_PATTERN.test(key);
}

/**
 * @param {string} scopeKey "system" or "station-<id>".
 * @param {string} key A blob key.
 * @return {string} Where the shared copy of the blob lives.
 */
function poolPath(scopeKey, key) {
  return `backups/${scopeKey}/media/${key}`;
}

/**
 * @param {string} scopeKey "system" or "station-<id>".
 * @return {string} The folder of the shared copies.
 */
function poolPrefix(scopeKey) {
  return `backups/${scopeKey}/media/`;
}

/**
 * The list of blob keys a backup needs, kept so a pool copy is only deleted
 * once no remaining backup refers to it.
 *
 * @param {string} scopeKey "system" or "station-<id>".
 * @param {string} backupId The backup.
 * @return {string} The side file's path.
 */
function keysPath(scopeKey, backupId) {
  return `backups/${scopeKey}/${backupId}.media.json`;
}

/**
 * @param {string} scopeKey "system" or "station-<id>".
 * @param {string} backupId The backup.
 * @return {string} Where the downloadable bundle is cached.
 */
function bundlePath(scopeKey, backupId) {
  return `backups/${scopeKey}/exports/${backupId}.zip`;
}

/**
 * File extension for a blob inside the bundle, so it opens when unzipped.
 *
 * @param {string} name The original file name, if any.
 * @param {string} path The original object path.
 * @param {string} contentType The object's content type.
 * @return {string} A lowercase extension without the dot, or "".
 */
function extensionOf(name, path, contentType) {
  for (const source of [name, path]) {
    const match = String(source || "")
        .toLowerCase()
        .match(/\.([a-z0-9]{1,8})$/);

    if (match) return match[1];
  }

  const type = String(contentType || "").split(";")[0].trim().toLowerCase();

  return EXTENSION_BY_TYPE[type] || "";
}

/**
 * @param {string} key A blob key.
 * @param {string} extension From extensionOf().
 * @return {string} The blob's name inside the bundle.
 */
function bundleEntryName(key, extension) {
  return `media/${key}${extension ? `.${extension}` : ""}`;
}

/**
 * Whether the stored object still has the content the manifest describes.
 * Compares hashes when both sides have one, and size otherwise.
 *
 * @param {Object} current The object's Storage metadata now.
 * @param {Object} blob The manifest's blob row.
 * @return {boolean} True when it is the same content.
 */
function sameContent(current, blob) {
  if (current.md5Hash && blob.md5) return current.md5Hash === blob.md5;
  if (current.crc32c && blob.crc32c) return current.crc32c === blob.crc32c;

  return Number(current.size) === Number(blob.size);
}

/**
 * @return {Object} Restore counters, shaped like one collection's stats so
 *     the dashboards show media next to reports and responses.
 */
function emptyRestoreStats() {
  return {
    total: 0,
    missing: 0,
    changed: 0,
    unchanged: 0,
    written: 0,
    skipped: 0,
    orphaned: 0,
    failed: 0,
  };
}

module.exports = {
  DEFAULT_PREFIXES,
  allowedPrefixes,
  extractMediaRefs,
  bucketIdentity,
  isAllowedPath,
  resolveSource,
  tokenOf,
  blobKey,
  isValidKey,
  poolPath,
  poolPrefix,
  keysPath,
  bundlePath,
  extensionOf,
  bundleEntryName,
  sameContent,
  emptyRestoreStats,
};
