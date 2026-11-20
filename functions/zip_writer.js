/**
 * A small streaming ZIP writer, so a backup can be handed out as ONE file
 * holding the documents AND the pictures / videos, without loading any of
 * them into memory.
 *
 * Entries are DEFLATE compressed (level 0 keeps already-compressed media as
 * is) and use data descriptors, so an entry can be written while it is still
 * being read. Every common unzip tool opens the result.
 *
 * Limits (plain ZIP, no ZIP64): each entry and the whole archive stay under
 * 4 GiB and there are at most 65,535 entries. The callers cap the bundle far
 * below that, and addStream() / finish() throw a clear error if it is ever
 * exceeded, rather than writing a corrupt file.
 */

"use strict";

const zlib = require("zlib");
const {Transform, Writable} = require("stream");
const {pipeline} = require("stream/promises");

const LIMIT_32 = 0xffffffff;
const MAX_ENTRIES = 0xffff;

const FLAG_DESCRIPTOR = 0x0008;
const FLAG_UTF8 = 0x0800;
const METHOD_DEFLATE = 8;
const VERSION = 20;

/**
 * @param {Date} date A date.
 * @return {{time: number, date: number}} MS-DOS time and date fields.
 */
function dosDateTime(date) {
  const year = Math.max(1980, date.getUTCFullYear());

  return {
    time: (date.getUTCHours() << 11) |
      (date.getUTCMinutes() << 5) |
      (date.getUTCSeconds() >> 1),
    date: ((year - 1980) << 9) |
      ((date.getUTCMonth() + 1) << 5) |
      date.getUTCDate(),
  };
}

/** Writes a ZIP archive to a Writable stream, one entry at a time. */
class ZipWriter {
  /**
   * @param {Object} out A Writable stream (it is ended by finish()).
   */
  constructor(out) {
    this.out = out;
    this.offset = 0;
    this.entries = [];
    this.failure = null;

    out.on("error", (err) => {
      this.failure = err;
    });
  }

  /**
   * @param {Buffer} chunk Bytes to append to the archive.
   * @return {Promise<void>} Resolves once the stream accepted them.
   */
  async write(chunk) {
    if (this.failure) throw this.failure;

    this.offset += chunk.length;

    if (this.out.write(chunk)) return;

    await new Promise((resolve, reject) => {
      const onDrain = () => {
        this.out.off("error", onError);
        resolve();
      };
      const onError = (err) => {
        this.out.off("drain", onDrain);
        reject(err);
      };

      this.out.once("drain", onDrain);
      this.out.once("error", onError);
    });
  }

  /**
   * Adds one entry read from a stream.
   *
   * @param {string} name The entry's path inside the archive ("/" folders).
   * @param {Object} readable A Readable stream with the entry's bytes.
   * @param {Object=} options
   * @param {number=} options.level zlib level: 0 stores (media), 6 default.
   * @param {Date=} options.mtime The entry's modified time.
   * @return {Promise<void>} Resolves when the entry is fully written.
   */
  async addStream(name, readable, {level = 6, mtime = new Date()} = {}) {
    if (this.entries.length >= MAX_ENTRIES) {
      throw new Error("The archive has too many entries.");
    }

    if (this.offset > LIMIT_32) {
      throw new Error("The archive is too large for a ZIP file.");
    }

    const nameBytes = Buffer.from(name, "utf8");
    const stamp = dosDateTime(mtime);
    const headerOffset = this.offset;

    const header = Buffer.alloc(30 + nameBytes.length);

    header.writeUInt32LE(0x04034b50, 0);
    header.writeUInt16LE(VERSION, 4);
    header.writeUInt16LE(FLAG_DESCRIPTOR | FLAG_UTF8, 6);
    header.writeUInt16LE(METHOD_DEFLATE, 8);
    header.writeUInt16LE(stamp.time, 10);
    header.writeUInt16LE(stamp.date, 12);
    // CRC and both sizes are unknown yet: they follow in the descriptor.
    header.writeUInt16LE(nameBytes.length, 26);
    nameBytes.copy(header, 30);

    await this.write(header);

    let crc = 0;
    let size = 0;
    let packed = 0;

    const measure = new Transform({
      transform(chunk, encoding, callback) {
        crc = zlib.crc32(chunk, crc);
        size += chunk.length;
        callback(null, chunk);
      },
    });

    const sink = new Writable({
      write: (chunk, encoding, callback) => {
        packed += chunk.length;
        this.write(chunk).then(() => callback(), callback);
      },
    });

    await pipeline(readable, measure, zlib.createDeflateRaw({level}), sink);

    if (size > LIMIT_32 || packed > LIMIT_32) {
      throw new Error("An entry is too large for a ZIP file.");
    }

    const descriptor = Buffer.alloc(16);

    descriptor.writeUInt32LE(0x08074b50, 0);
    descriptor.writeUInt32LE(crc >>> 0, 4);
    descriptor.writeUInt32LE(packed, 8);
    descriptor.writeUInt32LE(size, 12);

    await this.write(descriptor);

    this.entries.push({
      nameBytes,
      stamp,
      crc: crc >>> 0,
      packed,
      size,
      headerOffset,
    });
  }

  /**
   * @param {string} name The entry's path inside the archive.
   * @param {Buffer|string} content The entry's bytes.
   * @param {Object=} options See addStream().
   * @return {Promise<void>} Resolves when the entry is written.
   */
  async addBuffer(name, content, options) {
    const {Readable} = require("stream");

    await this.addStream(name, Readable.from([Buffer.from(content)]), options);
  }

  /**
   * Writes the central directory and ends the output stream.
   *
   * @return {Promise<void>} Resolves when the archive is complete.
   */
  async finish() {
    const directoryOffset = this.offset;

    for (const e of this.entries) {
      const record = Buffer.alloc(46 + e.nameBytes.length);

      record.writeUInt32LE(0x02014b50, 0);
      record.writeUInt16LE(VERSION, 4);
      record.writeUInt16LE(VERSION, 6);
      record.writeUInt16LE(FLAG_DESCRIPTOR | FLAG_UTF8, 8);
      record.writeUInt16LE(METHOD_DEFLATE, 10);
      record.writeUInt16LE(e.stamp.time, 12);
      record.writeUInt16LE(e.stamp.date, 14);
      record.writeUInt32LE(e.crc, 16);
      record.writeUInt32LE(e.packed, 20);
      record.writeUInt32LE(e.size, 24);
      record.writeUInt16LE(e.nameBytes.length, 28);
      record.writeUInt32LE(e.headerOffset, 42);
      e.nameBytes.copy(record, 46);

      await this.write(record);
    }

    const directorySize = this.offset - directoryOffset;

    if (this.offset > LIMIT_32) {
      throw new Error("The archive is too large for a ZIP file.");
    }

    const end = Buffer.alloc(22);

    end.writeUInt32LE(0x06054b50, 0);
    end.writeUInt16LE(this.entries.length, 8);
    end.writeUInt16LE(this.entries.length, 10);
    end.writeUInt32LE(directorySize, 12);
    end.writeUInt32LE(directoryOffset, 16);

    await this.write(end);

    await new Promise((resolve, reject) => {
      this.out.once("error", reject);
      this.out.end(resolve);
    });
  }
}

module.exports = {ZipWriter, dosDateTime, LIMIT_32};
