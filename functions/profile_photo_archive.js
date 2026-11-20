/**
 * Frozen copies of a reporter's profile picture.
 *
 * Problem: a snapshot that only stored the picture's URL does not freeze the
 * picture. The reporter app may overwrite the same Storage object when the
 * reporter changes their photo, or delete it, so the URL would then show a
 * different picture (or none) on a report that was filed long before.
 *
 * Design: whenever a snapshot is taken (verification, profile edit, a report
 * filed by an unverified user, legacy), the picture is COPIED to
 *
 *     profileSnapshots/{uid}/{snapshotKey}.{ext}
 *
 * with the Admin SDK. Nothing ever writes to that folder again, clients cannot
 * write to it (see the Storage rule in the README of this change), and the
 * snapshot / report copy stores that path as `photoPath`. The dashboards turn
 * the path into a download URL, so what they show is the picture as it was at
 * snapshot time.
 *
 * Security: the source value comes from `users/{uid}`, which the user can
 * edit, so it is NOT trusted:
 *   - only Firebase Storage objects and Google account photos are read (no
 *     arbitrary URLs: a function that fetches any address is a server-side
 *     request forgery hole);
 *   - a Storage object is copied only if its path belongs to that user and
 *     looks like a profile picture, so pointing the field at someone else's
 *     file, or at an ID document, copies nothing.
 *
 * The pure helpers need no Firebase packages, so they are unit-tested with
 * `node --test` (profile_photo_archive.test.js).
 */

const ARCHIVE_ROOT = "profileSnapshots";

// A profile picture is small; anything bigger is not one.
const MAX_BYTES = 8 * 1024 * 1024;
const FETCH_TIMEOUT_MS = 10000;

const IMAGE_EXTENSIONS = {
  "image/jpeg": "jpg",
  "image/jpg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "image/gif": "gif",
  "image/heic": "heic",
};

/**
 * Where a stored photo value points.
 *
 * @param {*} raw The profile photo value (https URL, gs:// link or path).
 * @param {string} defaultBucket The project's default Storage bucket.
 * @return {?{kind: string, bucket: string, path: string, url: string}}
 *     A Storage object (`kind` "storage"), an allowed external image
 *     (`kind` "external"), or null when it is empty or not allowed.
 */
function parsePhotoSource(raw, defaultBucket) {
  if (typeof raw !== "string") return null;
  const value = raw.trim();
  if (!value) return null;

  if (value.startsWith("gs://")) {
    const rest = value.slice("gs://".length);
    const cut = rest.indexOf("/");
    if (cut <= 0 || cut === rest.length - 1) return null;

    return storageRef(rest.slice(0, cut), rest.slice(cut + 1));
  }

  if (/^https?:\/\//i.test(value)) {
    let url;
    try {
      url = new URL(value);
    } catch (e) {
      return null;
    }

    if (url.protocol !== "https:") return null;
    const host = url.hostname.toLowerCase();

    // https://firebasestorage.googleapis.com/v0/b/{bucket}/o/{path}?alt=media
    if (host === "firebasestorage.googleapis.com") {
      const match = url.pathname.match(/^\/v0\/b\/([^/]+)\/o\/(.+)$/);
      if (!match) return null;

      return storageRef(match[1], safeDecode(match[2]));
    }

    // https://storage.googleapis.com/{bucket}/{path}
    if (host === "storage.googleapis.com") {
      const rest = safeDecode(url.pathname.replace(/^\//, ""));
      const cut = rest.indexOf("/");
      if (cut <= 0 || cut === rest.length - 1) return null;

      return storageRef(rest.slice(0, cut), rest.slice(cut + 1));
    }

    // A Google account photo (the reporter signed in with Google).
    if (host.endsWith(".googleusercontent.com")) {
      return {kind: "external", bucket: "", path: "", url: value};
    }

    return null;
  }

  // A bare Storage path such as "profile_pictures/uid.png".
  return storageRef(defaultBucket, value.replace(/^\/+/, ""));
}

/**
 * @param {string} bucket Bucket name.
 * @param {string} path Object path.
 * @return {Object} A parsed Storage reference.
 */
function storageRef(bucket, path) {
  return {kind: "storage", bucket, path, url: ""};
}

/**
 * Decodes a URL path piece, leaving it as is when it is not valid.
 *
 * @param {string} text Encoded text.
 * @return {string} Decoded text.
 */
function safeDecode(text) {
  try {
    return decodeURIComponent(text);
  } catch (e) {
    return text;
  }
}

/**
 * Whether a Storage object may be copied as [uid]'s profile picture: it must
 * live under a path that names this user AND says "profile", and it must not
 * already be one of the archived copies.
 *
 * The "profile" and uid requirements are what keep a doctored field from
 * copying another person's file, or a verification document, into a folder
 * that dispatchers can read. If the reporter app stores pictures somewhere
 * else, widen THIS function (and its test), nothing else.
 *
 * @param {string} path Object path inside the bucket.
 * @param {string} uid The reporter.
 * @return {boolean} True when it may be archived.
 */
function isArchivablePath(path, uid) {
  if (typeof path !== "string" || !path || !uid) return false;
  if (path.includes("..")) return false;
  if (path.startsWith(`${ARCHIVE_ROOT}/`)) return false;

  const lower = path.toLowerCase();
  // Anything that looks like an identity document / attachment is never a
  // profile picture, whatever else its path says.
  if (/(document|verif|licen[sc]e|passport|valid|attach|medical|\bid[_\-./])/
      .test(lower)) return false;
  if (!/(profile|avatar|photo|picture|pfp)/.test(lower)) return false;

  return path.split("/").some((segment) => {
    const stem = segment.replace(/\.[^.]+$/, "");
    return segment === uid || stem === uid || stem.startsWith(`${uid}_`) ||
      stem.startsWith(`${uid}-`);
  });
}

/**
 * File extension for an archived copy.
 *
 * @param {string} contentType The object's content type, if known.
 * @param {string} sourcePath The source path, used when the type is unknown.
 * @return {string} jpg, png, webp, gif, heic, or "img".
 */
function extensionFor(contentType, sourcePath) {
  const type = String(contentType || "").split(";")[0].trim().toLowerCase();
  if (IMAGE_EXTENSIONS[type]) return IMAGE_EXTENSIONS[type];

  const match = String(sourcePath || "").toLowerCase().match(/\.([a-z0-9]+)$/);
  const ext = match ? match[1] : "";
  if (["jpg", "jpeg", "png", "webp", "gif", "heic"].includes(ext)) {
    return ext === "jpeg" ? "jpg" : ext;
  }

  return "img";
}

/**
 * Destination of an archived copy.
 *
 * @param {string} uid The reporter.
 * @param {string} snapshotKey The snapshot id the copy belongs to.
 * @param {string} extension From extensionFor().
 * @return {string} `profileSnapshots/{uid}/{snapshotKey}.{ext}`.
 */
function archivePathFor(uid, snapshotKey, extension) {
  const safeKey = String(snapshotKey).replace(/[^A-Za-z0-9_-]/g, "_");
  return `${ARCHIVE_ROOT}/${uid}/${safeKey}.${extension}`;
}

/**
 * Copies the reporter's current profile picture into the frozen archive.
 * NEVER throws: a snapshot must still be written when the picture cannot be
 * copied. The outcome is recorded instead:
 *
 *   photoCaptured  always true, so readers know the capture ran and must not
 *                  fall back to the (changeable) live picture
 *   photoPath      the archived object, or null (no picture, not allowed, or
 *                  the copy failed)
 *   photoSource    the stored value the copy was taken from ("" for none)
 *   photoCaptureError  a short reason when a picture existed but was not
 *                  copied, for a later retry / audit
 *
 * @param {Object} args
 * @param {string} args.uid The reporter.
 * @param {string} args.snapshotKey Id of the snapshot being written.
 * @param {*} args.rawPhoto The profile photo value (see identityOf).
 * @return {Promise<Object>} The fields to merge into the snapshot.
 */
async function archiveProfilePhoto({uid, snapshotKey, rawPhoto}) {
  const source = typeof rawPhoto === "string" ? rawPhoto.trim() : "";
  const base = {
    photoCaptured: true,
    photoPath: null,
    photoSource: source,
  };

  if (!source) return base;

  try {
    // Loaded here so the pure helpers above stay testable without them.
    const {getStorage} = require("firebase-admin/storage");
    const logger = require("firebase-functions/logger");

    const storage = getStorage();
    const defaultBucket = storage.bucket().name;
    const ref = parsePhotoSource(source, defaultBucket);

    if (!ref) {
      logger.warn("profile photo source not allowed", {uid, snapshotKey});
      return {...base, photoCaptureError: "source_not_allowed"};
    }

    let buffer;
    let contentType = "";
    let sourcePath = ref.path;

    if (ref.kind === "storage") {
      if (!isArchivablePath(ref.path, uid)) {
        logger.warn("profile photo path not allowed", {uid, snapshotKey});
        return {...base, photoCaptureError: "path_not_allowed"};
      }

      const file = storage.bucket(ref.bucket).file(ref.path);
      const [meta] = await file.getMetadata();
      if (Number(meta.size) > MAX_BYTES) {
        return {...base, photoCaptureError: "too_large"};
      }

      contentType = meta.contentType || "";
      [buffer] = await file.download();
    } else {
      const response = await fetch(ref.url, {
        redirect: "error",
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
      });
      contentType = response.headers.get("content-type") || "";

      if (!response.ok || !contentType.toLowerCase().startsWith("image/")) {
        return {...base, photoCaptureError: "not_an_image"};
      }

      buffer = Buffer.from(await response.arrayBuffer());
      sourcePath = "";
    }

    if (buffer.length === 0 || buffer.length > MAX_BYTES) {
      return {...base, photoCaptureError: "bad_size"};
    }

    const destination = archivePathFor(
        uid, snapshotKey, extensionFor(contentType, sourcePath));

    await storage.bucket().file(destination).save(buffer, {
      resumable: false,
      contentType: contentType || "application/octet-stream",
      metadata: {
        cacheControl: "private, max-age=31536000, immutable",
        metadata: {archivedFrom: "profile", snapshotKey: String(snapshotKey)},
      },
    });

    return {...base, photoPath: destination};
  } catch (error) {
    try {
      require("firebase-functions/logger").error(
          "profile photo archive failed",
          {uid, snapshotKey, error: `${error}`});
    } catch (e) {
      // Logging must never break the snapshot.
    }

    return {...base, photoCaptureError: "copy_failed"};
  }
}

exports.ARCHIVE_ROOT = ARCHIVE_ROOT;
exports.parsePhotoSource = parsePhotoSource;
exports.isArchivablePath = isArchivablePath;
exports.extensionFor = extensionFor;
exports.archivePathFor = archivePathFor;
exports.archiveProfilePhoto = archiveProfilePhoto;
