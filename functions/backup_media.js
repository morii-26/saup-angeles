/**
 * Archiving report media (pictures, videos, audio, PDFs, frozen profile
 * pictures) INSIDE a backup, so a backup no longer depends on the original
 * links staying alive.
 *
 * How it is stored:
 *
 *   backups/{scope}/{backupId}.ndjson   the documents, plus a media manifest
 *       {"_":"blob", key, path, size, contentType, md5, crc32c, ...}
 *           one per archived file
 *       {"_":"ref", c, id, f, key, url, token, status, reason}
 *           one per place a document points at a file: collection `c`,
 *           document `id`, field path `f` ("attachments.0.url")
 *   backups/{scope}/media/{key}         the file itself: ONE shared copy per
 *       distinct file, made by Cloud Storage copying it server-side (the
 *       bytes never pass through this function, so a 300 MB video costs no
 *       memory). Backups only differ by their manifest, so the daily backup
 *       copies just what is new.
 *   backups/{scope}/{backupId}.media.json   the keys that backup needs, so a
 *       shared copy is deleted only when no backup refers to it any more.
 *   backups/{scope}/exports/{backupId}.zip  the downloadable bundle: the
 *       documents, every file and an index mapping files to records. Built
 *       on request and cached.
 *
 * Restore: a file that is gone is copied back to its ORIGINAL path with its
 * ORIGINAL download token, so the URL stored in the (restored) document works
 * again and no document has to be rewritten. A file that exists is never
 * touched in "missing" mode; "overwrite" mode puts a changed one back.
 *
 * A file that cannot be archived (already deleted, too large, outside the
 * allowed folders, an external link, out of time) never fails the backup: it
 * is recorded with its reason and counted, and the link stays in the document.
 */

"use strict";

const logger = require("firebase-functions/logger");

const {ZipWriter} = require("./zip_writer");
const logic = require("./backup_media_logic");

// One file bigger than this is not archived (recorded as "too_large").
const MAX_MEDIA_BYTES = 512 * 1024 * 1024;

// A bundle larger than this is refused (the restore itself has no limit).
const MAX_BUNDLE_BYTES = 1536 * 1024 * 1024;

const CONCURRENCY = 8;

// A shared copy that an unreferenced check may delete must be older than this.
const GC_MIN_AGE_MS = 2 * 60 * 60 * 1000;

// A reused copy is "touched" when it has not been used for this long, so a
// concurrent cleanup cannot delete it from under a backup being written.
const TOUCH_AFTER_MS = 60 * 60 * 1000;

/**
 * Runs [fn] over [items], [limit] at a time, keeping the order of results.
 *
 * @param {Array} items The inputs.
 * @param {number} limit How many run at once.
 * @param {Function} fn Async function (item, index).
 * @return {Promise<Array>} The results.
 */
async function mapLimit(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;

  const worker = async () => {
    while (next < items.length) {
      const index = next;

      next += 1;
      results[index] = await fn(items[index], index);
    }
  };

  const workers = [];

  for (let i = 0; i < Math.min(limit, items.length); i++) {
    workers.push(worker());
  }

  await Promise.all(workers);

  return results;
}

/**
 * @param {*} err An error from the Storage client.
 * @return {boolean} True for "no such object".
 */
function isNotFound(err) {
  return Boolean(err) && (err.code === 404 || err.status === 404);
}

/**
 * @param {*} err An error from the Storage client.
 * @return {boolean} True for a failed precondition (someone got there first).
 */
function isPreconditionFailed(err) {
  return Boolean(err) && (err.code === 412 || err.status === 412);
}

/**
 * Collects the media references of the documents as they stream past.
 *
 * @param {string[]} prefixes From logic.allowedPrefixes().
 * @return {{add: Function, refs: Array}} add(collection, id, data).
 */
function createCollector(prefixes) {
  const refs = [];

  return {
    refs,
    add(collection, id, data) {
      for (const ref of logic.extractMediaRefs(collection, id, data)) {
        refs.push(ref);
      }
    },
    prefixes,
  };
}

/**
 * Copies one source file into the shared pool (unless it is already there).
 *
 * @param {Object} args
 * @param {Object} args.bucket The default Storage bucket.
 * @param {string} args.scopeKey "system" or "station-<id>".
 * @param {Object} args.source {path, tokens, name, contentType}.
 * @param {number} args.maxBytes The per file size limit.
 * @param {number} args.deadline Epoch ms after which nothing new is copied.
 * @param {Function} args.now Clock, for tests.
 * @return {Promise<Object>} {status: "archived", blob, copied} or
 *     {status: "missing"} or {status: "skipped", reason}.
 */
async function archiveOne({bucket, scopeKey, source, maxBytes, deadline, now}) {
  if (now() > deadline) return {status: "skipped", reason: "time_budget"};

  const file = bucket.file(source.path);
  let meta;

  try {
    [meta] = await file.getMetadata();
  } catch (err) {
    if (isNotFound(err)) return {status: "missing"};

    logger.warn("media metadata failed", {path: source.path, err: err.message});

    return {status: "skipped", reason: "unreadable"};
  }

  const size = Number(meta.size) || 0;

  if (size > maxBytes) return {status: "skipped", reason: "too_large"};

  const key = logic.blobKey(bucket.name, source.path, meta.generation);
  const dest = bucket.file(logic.poolPath(scopeKey, key));
  let copied = false;

  try {
    let reuse = false;

    try {
      const [existing] = await dest.getMetadata();

      reuse = Number(existing.size) === size;

      const last = Date.parse(existing.updated || existing.timeCreated || "");

      if (reuse && (!Number.isFinite(last) || now() - last > TOUCH_AFTER_MS)) {
        await dest.setMetadata({
          metadata: {lastReferencedAt: new Date(now()).toISOString()},
        }).catch(() => {});
      }
    } catch (err) {
      if (!isNotFound(err)) throw err;
    }

    if (!reuse) {
      await file.copy(dest, {
        metadata: {
          contentType: meta.contentType,
          cacheControl: "private, max-age=31536000, immutable",
          // Deliberately no download token: only the server reads the pool.
          metadata: {
            archivedFrom: source.path,
            sourceGeneration: String(meta.generation),
          },
        },
      });
      copied = true;

      // Never trust a copy that does not match its source.
      const [made] = await dest.getMetadata();

      if (meta.md5Hash && made.md5Hash && meta.md5Hash !== made.md5Hash) {
        await dest.delete({ignoreNotFound: true}).catch(() => {});

        return {status: "skipped", reason: "copy_failed"};
      }
    }
  } catch (err) {
    logger.warn("media copy failed", {path: source.path, err: err.message});

    return {status: "skipped", reason: "copy_failed"};
  }

  return {
    status: "archived",
    copied,
    blob: {
      _: "blob",
      key,
      bucket: bucket.name,
      path: source.path,
      size,
      contentType: meta.contentType || source.contentType || "",
      md5: meta.md5Hash || "",
      crc32c: meta.crc32c || "",
      generation: String(meta.generation || ""),
      name: source.name || "",
    },
  };
}

/**
 * Archives every media file the collected references point at.
 *
 * @param {Object} args
 * @param {Object} args.bucket The default Storage bucket.
 * @param {string} args.scopeKey "system" or "station-<id>".
 * @param {Array} args.refs From createCollector().
 * @param {string[]} args.prefixes Allowed path prefixes.
 * @param {number} args.budgetMs How long new copies may keep starting.
 * @param {Function=} args.now Clock, for tests.
 * @param {number=} args.maxBytes Per file limit, for tests.
 * @return {Promise<Object>} {blobRows, refRows, keys, summary}.
 */
async function archiveMedia({
  bucket,
  scopeKey,
  refs,
  prefixes,
  budgetMs,
  now = Date.now,
  maxBytes = MAX_MEDIA_BYTES,
}) {
  const deadline = now() + budgetMs;

  // One entry per distinct file, however many documents point at it.
  const sources = new Map();
  const refRows = [];

  for (const ref of refs) {
    const row = {
      _: "ref",
      c: ref.c,
      id: ref.id,
      f: ref.f,
      kind: ref.kind,
      url: ref.raw,
      token: "",
      key: null,
      status: "skipped",
      reason: "",
    };

    refRows.push(row);

    const resolved = logic.resolveSource(ref, bucket.name, prefixes);

    if (!resolved.ok) {
      row.reason = resolved.reason;
      continue;
    }

    row.token = resolved.token;

    let source = sources.get(resolved.path);

    if (!source) {
      source = {
        path: resolved.path,
        name: ref.name,
        contentType: ref.contentType,
        rows: [],
      };
      sources.set(resolved.path, source);
    }

    source.rows.push(row);
  }

  const list = [...sources.values()];

  const results = await mapLimit(list, CONCURRENCY, (source) =>
    archiveOne({bucket, scopeKey, source, maxBytes, deadline, now}),
  );

  const blobRows = [];
  const summary = {
    refs: refRows.length,
    blobs: 0,
    archived: 0,
    missing: 0,
    skipped: 0,
    bytes: 0,
    copied: 0,
    copiedBytes: 0,
    incomplete: false,
  };

  results.forEach((result, i) => {
    const source = list[i];

    if (result.status === "archived") {
      blobRows.push(result.blob);
      summary.blobs += 1;
      summary.bytes += result.blob.size;

      if (result.copied) {
        summary.copied += 1;
        summary.copiedBytes += result.blob.size;
      }

      for (const row of source.rows) {
        row.key = result.blob.key;
        row.status = "archived";
        row.reason = "";
      }

      return;
    }

    for (const row of source.rows) {
      row.status = result.status;
      row.reason = result.reason || (result.status === "missing" ?
        "source_missing" : "");
    }

    if (result.reason === "time_budget") summary.incomplete = true;
  });

  for (const row of refRows) {
    if (row.status === "archived") summary.archived += 1;
    else if (row.status === "missing") summary.missing += 1;
    else summary.skipped += 1;
  }

  return {
    blobRows,
    refRows,
    keys: blobRows.map((b) => b.key),
    summary,
  };
}

/**
 * Reads the media manifest out of a backup file's lines.
 *
 * @param {Object} lines An async iterable of the file's lines.
 * @return {Promise<{blobs: Map<string, Object>, refs: Array}>} The manifest.
 */
async function readManifest(lines) {
  const blobs = new Map();
  const refs = [];

  for await (const line of lines) {
    if (line === "") continue;

    const row = JSON.parse(line);

    if (row._ === "blob" && logic.isValidKey(row.key)) {
      blobs.set(row.key, row);
    } else if (row._ === "ref") {
      refs.push(row);
    }
  }

  return {blobs, refs};
}

/**
 * Puts the backup's media back (or, with dryRun, only counts what would be).
 *
 * @param {Object} args
 * @param {Object} args.bucket The default Storage bucket.
 * @param {string} args.scopeKey The backup's scope key.
 * @param {string} args.backupId The backup being restored.
 * @param {{blobs: Map, refs: Array}} args.manifest From readManifest().
 * @param {string[]} args.collections The collections being restored.
 * @param {string[]} args.prefixes Allowed path prefixes.
 * @param {string} args.mode "missing" or "overwrite".
 * @param {boolean} args.dryRun True to change nothing.
 * @return {Promise<Object>} Stats shaped like a collection's restore stats.
 */
async function restoreMedia({
  bucket,
  scopeKey,
  backupId,
  manifest,
  collections,
  prefixes,
  mode,
  dryRun,
}) {
  const stats = logic.emptyRestoreStats();
  const wanted = new Map();

  for (const ref of manifest.refs) {
    if (!collections.includes(ref.c)) continue;

    if (ref.status !== "archived" || !manifest.blobs.has(ref.key)) {
      // The backup itself could not keep this file.
      stats.total += 1;
      stats.skipped += 1;
      continue;
    }

    let entry = wanted.get(ref.key);

    if (!entry) {
      entry = {blob: manifest.blobs.get(ref.key), tokens: new Set()};
      wanted.set(ref.key, entry);
    }

    if (ref.token) entry.tokens.add(ref.token);
  }

  const entries = [...wanted.values()];

  stats.total += entries.length;

  await mapLimit(entries, CONCURRENCY, async ({blob, tokens}) => {
    // The backup file is server written, but its paths are checked again:
    // a restore must never write outside the media folders.
    if (!logic.isAllowedPath(blob.path, prefixes)) {
      stats.skipped += 1;
      return;
    }

    const target = bucket.file(blob.path);
    let current = null;

    try {
      [current] = await target.getMetadata();
    } catch (err) {
      if (!isNotFound(err)) {
        stats.failed += 1;
        return;
      }
    }

    let overwrite = false;

    if (!current) {
      stats.missing += 1;
    } else if (logic.sameContent(current, blob)) {
      stats.unchanged += 1;
      return;
    } else {
      stats.changed += 1;

      if (mode !== "overwrite") return;

      overwrite = true;
    }

    const pool = bucket.file(logic.poolPath(scopeKey, blob.key));

    try {
      await pool.getMetadata();
    } catch (err) {
      // The shared copy is gone: nothing to restore this file from.
      stats.failed += 1;
      logger.error("media pool copy missing", {key: blob.key, backupId});

      return;
    }

    if (dryRun) return;

    // Keep every token a document may use, plus the live file's own.
    const all = new Set(tokens);
    const live = current && current.metadata &&
      current.metadata.firebaseStorageDownloadTokens;

    for (const t of String(live || "").split(",")) {
      if (t.trim() !== "") all.add(t.trim());
    }

    const metadata = {restoredFromBackup: backupId};

    if (all.size > 0) {
      metadata.firebaseStorageDownloadTokens = [...all].join(",");
    }

    try {
      await pool.copy(target, {
        metadata: {
          contentType: blob.contentType || undefined,
          metadata,
        },
        preconditionOpts: {
          ifGenerationMatch: overwrite ? Number(current.generation) : 0,
        },
      });
      stats.written += 1;
    } catch (err) {
      if (isPreconditionFailed(err)) {
        // Created or changed by someone since we looked: leave it.
        stats.skipped += 1;
        return;
      }

      stats.failed += 1;
      logger.error("media restore failed", {path: blob.path, err: err.message});
    }
  });

  return stats;
}

/**
 * Deletes shared copies that no remaining backup needs.
 *
 * @param {Object} args
 * @param {Object} args.bucket The default Storage bucket.
 * @param {string} args.scopeKey "system" or "station-<id>".
 * @param {Set<string>} args.keep Keys that must stay.
 * @param {Function=} args.now Clock, for tests.
 * @return {Promise<{deleted: number, kept: number}>} What happened.
 */
async function pruneMediaPool({bucket, scopeKey, keep, now = Date.now}) {
  const prefix = logic.poolPrefix(scopeKey);
  const [files] = await bucket.getFiles({prefix});
  let deleted = 0;
  let kept = 0;

  for (const file of files) {
    const key = file.name.slice(prefix.length);
    const meta = file.metadata || {};
    const last = Math.max(
        Date.parse(meta.timeCreated || "") || 0,
        Date.parse(meta.updated || "") || 0,
    );

    // A fresh copy may belong to a backup that is still being written.
    if (keep.has(key) || now() - last < GC_MIN_AGE_MS) {
      kept += 1;
      continue;
    }

    await file.delete({ignoreNotFound: true});
    deleted += 1;
  }

  return {deleted, kept};
}

/**
 * Builds the downloadable bundle of a backup: the documents file, every
 * archived media file, and an index that says which record each file
 * belongs to.
 *
 * @param {Object} args
 * @param {Object} args.bucket The default Storage bucket.
 * @param {string} args.scopeKey The backup's scope key.
 * @param {Object} args.meta The backup's metadata document.
 * @param {Object} args.mainFile The backup's NDJSON Storage file.
 * @param {{blobs: Map, refs: Array}} args.manifest From readManifest().
 * @param {Object} args.destination A Storage file to write the ZIP to.
 * @param {string} args.token The download token to set on it.
 * @return {Promise<{bytes: number, files: number}>} What was bundled.
 */
async function buildBundle({
  bucket,
  scopeKey,
  meta,
  mainFile,
  manifest,
  destination,
  token,
}) {
  const blobs = [...manifest.blobs.values()];
  const total = blobs.reduce((sum, b) => sum + (Number(b.size) || 0), 0);

  if (total > MAX_BUNDLE_BYTES) {
    const error = new Error("bundle_too_large");

    error.code = "bundle_too_large";
    throw error;
  }

  const usedBy = new Map();
  const notSaved = [];

  for (const ref of manifest.refs) {
    const place = {collection: ref.c, id: ref.id, field: ref.f};

    if (ref.status === "archived" && manifest.blobs.has(ref.key)) {
      if (!usedBy.has(ref.key)) usedBy.set(ref.key, []);
      usedBy.get(ref.key).push(place);
    } else {
      notSaved.push({
        ...place,
        link: ref.url,
        reason: ref.reason || ref.status,
      });
    }
  }

  const names = new Map();
  const index = blobs.map((blob) => {
    const ext = logic.extensionOf(blob.name, blob.path, blob.contentType);
    const file = logic.bundleEntryName(blob.key, ext);

    names.set(blob.key, file);

    return {
      file,
      originalName: blob.name || blob.path.split("/").pop(),
      originalPath: blob.path,
      contentType: blob.contentType,
      sizeBytes: blob.size,
      usedBy: usedBy.get(blob.key) || [],
    };
  });

  const out = destination.createWriteStream({
    resumable: false,
    metadata: {
      contentType: "application/zip",
      contentDisposition:
        `attachment; filename="${String(meta.filename || "backup")
            .replace(/\.ndjson$/, "")}.zip"`,
      metadata: {firebaseStorageDownloadTokens: token},
    },
  });

  const finished = new Promise((resolve, reject) => {
    out.on("finish", resolve);
    out.on("error", reject);
  });

  finished.catch(() => {});

  const zip = new ZipWriter(out);

  try {
    await zip.addBuffer("README.txt", [
      "Saup Angeles backup bundle",
      "",
      "backup.ndjson     the documents (one JSON value per line) plus the",
      "                  media manifest (\"blob\" and \"ref\" lines).",
      "media/            every picture / video / file, named by its key.",
      "media-index.json  which record each file belongs to, and the links",
      "                  that could not be saved, with the reason.",
      "",
      "Restore from the dashboard (Backup & Restore). This bundle is for",
      "keeping and inspecting; the restore uses the copy kept in storage.",
      "",
    ].join("\n"));

    await zip.addBuffer(
        "media-index.json",
        JSON.stringify({backupId: meta.id, files: index, notSaved}, null, 2),
    );

    await zip.addStream("backup.ndjson", mainFile.createReadStream());

    for (const blob of blobs) {
      const pooled = bucket.file(logic.poolPath(scopeKey, blob.key));

      await zip.addStream(names.get(blob.key), pooled.createReadStream(), {
        level: 0,
      });
    }

    await zip.finish();
    await finished;
  } catch (err) {
    out.destroy();
    await destination.delete({ignoreNotFound: true}).catch(() => {});
    throw err;
  }

  return {bytes: total, files: blobs.length};
}

module.exports = {
  MAX_MEDIA_BYTES,
  MAX_BUNDLE_BYTES,
  createCollector,
  archiveMedia,
  readManifest,
  restoreMedia,
  pruneMediaPool,
  buildBundle,
  mapLimit,
};
