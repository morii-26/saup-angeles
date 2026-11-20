/**
 * An in-memory stand-in for a Cloud Storage bucket, used by the backup
 * tests only (not deployed behaviour).
 */
"use strict";

const crypto = require("crypto");
const {Readable, Writable} = require("stream");

const BUCKET = "capstone-project-ae71f.firebasestorage.app";

/** @return {Object} A tiny in-memory stand-in for a Storage bucket. */
function fakeBucket() {
  const objects = new Map();
  let generation = 1000;
  let clock = Date.now();

  const md5 = (buf) => crypto.createHash("md5").update(buf).digest("base64");

  const put = (name, buf, contentType, custom, when) => {
    generation += 1;

    const stamp = new Date(when || clock).toISOString();

    objects.set(name, {
      buf,
      metadata: {
        name,
        size: String(buf.length),
        contentType,
        md5Hash: md5(buf),
        generation: String(generation),
        timeCreated: stamp,
        updated: stamp,
        metadata: {...(custom || {})},
      },
    });
  };

  const bucket = {
    name: BUCKET,
    objects,
    put,
    setClock(ms) {
      clock = ms;
    },
    file(name) {
      const notFound = () => Object.assign(new Error("No such object"), {
        code: 404,
      });

      return {
        name,
        get metadata() {
          return objects.has(name) ? objects.get(name).metadata : undefined;
        },
        async getMetadata() {
          if (!objects.has(name)) throw notFound();

          return [objects.get(name).metadata];
        },
        async setMetadata(patch) {
          if (!objects.has(name)) throw notFound();

          const m = objects.get(name).metadata;

          m.metadata = {...m.metadata, ...(patch.metadata || {})};
          m.updated = new Date(clock).toISOString();

          return [m];
        },
        async exists() {
          return [objects.has(name)];
        },
        async delete({ignoreNotFound} = {}) {
          if (!objects.has(name) && !ignoreNotFound) throw notFound();

          objects.delete(name);
        },
        async download() {
          if (!objects.has(name)) throw notFound();

          return [objects.get(name).buf];
        },
        async save(content, options = {}) {
          put(name, Buffer.from(content), options.contentType, {});
        },
        createReadStream() {
          if (!objects.has(name)) throw notFound();

          return Readable.from([objects.get(name).buf]);
        },
        createWriteStream(options = {}) {
          const chunks = [];

          return new Writable({
            write(chunk, enc, cb) {
              chunks.push(chunk);
              cb();
            },
            final(cb) {
              put(
                  name,
                  Buffer.concat(chunks),
                  (options.metadata || {}).contentType,
                  (options.metadata || {}).metadata,
              );
              cb();
            },
          });
        },
        async copy(destination, options = {}) {
          if (!objects.has(name)) throw notFound();

          const pre = options.preconditionOpts || {};
          const existing = objects.get(destination.name);

          if (pre.ifGenerationMatch !== undefined) {
            const have = existing ? Number(existing.metadata.generation) : 0;

            if (have !== pre.ifGenerationMatch) {
              throw Object.assign(new Error("precondition"), {code: 412});
            }
          }

          const given = options.metadata || {};

          put(
              destination.name,
              objects.get(name).buf,
              given.contentType || objects.get(name).metadata.contentType,
              given.metadata,
          );
        },
      };
    },
    async getFiles({prefix}) {
      return [[...objects.keys()]
          .filter((n) => n.startsWith(prefix))
          .map((n) => bucket.file(n))]
          .map((files) => files);
    },
  };

  return bucket;
}

module.exports = {fakeBucket, BUCKET};
