/**
 * The backup file, shared by backup.js and restore.js.
 *
 * Inside it is plain SQL, one COPY block per table, compressed with gzip. The first line names the
 * migrations the data belongs to (they make the tables), the last line has the number of rows per table.
 *
 * With BACKUP_PASSPHRASE the file is encrypted the way openssl does it, so it can be opened without this tool:
 *   openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -pass env:BACKUP_PASSPHRASE -in FILE | gunzip
 */
const { createCipheriv, createDecipheriv, pbkdf2Sync, randomBytes } = require("crypto");
const fs = require("fs");
const { Transform } = require("stream");
const { createGunzip } = require("zlib");

const UNREADABLE = "the file cannot be opened: BACKUP_PASSPHRASE is wrong or the file is damaged";
const SALTED = Buffer.from("Salted__");
const HEAD = SALTED.length + 8;

const keyAndIv = (passphrase, salt) => {
  const bytes = pbkdf2Sync(passphrase, salt, 600_000, 48, "sha256");
  return [bytes.subarray(0, 32), bytes.subarray(32)];
};

function encrypt(passphrase) {
  const salt = randomBytes(8);
  const cipher = createCipheriv("aes-256-cbc", ...keyAndIv(passphrase, salt));
  const stream = new Transform({
    transform: (chunk, _encoding, done) => done(null, cipher.update(chunk)),
    flush: (done) => done(null, cipher.final()),
  });
  stream.push(Buffer.concat([SALTED, salt]));
  return stream;
}

function decrypt(passphrase) {
  let head = Buffer.alloc(0);
  let cipher = null;
  return new Transform({
    transform(chunk, _encoding, done) {
      if (cipher) return done(null, cipher.update(chunk));
      head = Buffer.concat([head, chunk]);
      if (head.length < HEAD) return done();
      cipher = createDecipheriv("aes-256-cbc", ...keyAndIv(passphrase, head.subarray(SALTED.length, HEAD)));
      done(null, cipher.update(head.subarray(HEAD)));
    },
    flush(done) {
      try {
        done(null, cipher ? cipher.final() : undefined);
      } catch {
        done(new Error(UNREADABLE));
      }
    },
  });
}

/** The SQL inside a backup file, as a stream. */
function open(file, passphrase) {
  const start = Buffer.alloc(SALTED.length);
  const fd = fs.openSync(file, "r");
  fs.readSync(fd, start);
  fs.closeSync(fd);
  const source = fs.createReadStream(file, { highWaterMark: 1 << 18 });
  const gunzip = createGunzip({ chunkSize: 1 << 18 });
  const fail = (error) => gunzip.destroy(error);
  source.on("error", fail);
  if (!start.equals(SALTED)) return source.pipe(gunzip);
  if (!passphrase) {
    source.destroy();
    throw new Error("the file is encrypted: set BACKUP_PASSPHRASE");
  }
  return source.pipe(decrypt(passphrase).on("error", fail)).pipe(gunzip);
}

/** Reads the SQL in a backup file line by line, and the rows of a COPY block as they are. */
class Reader {
  constructor(file, passphrase) {
    // Opened at the first read: a file that is damaged right at the start must not fail before anyone listens.
    this.open = () => open(file, passphrase)[Symbol.asyncIterator]();
    this.buffer = Buffer.alloc(0);
  }

  async more() {
    let next;
    try {
      this.chunks ??= this.open();
      next = await this.chunks.next();
    } catch (error) {
      // What a wrong passphrase makes of the file is no longer gzip.
      throw /^Z_/.test(error.code ?? "") ? new Error(UNREADABLE) : error;
    }
    if (next.done) return false;
    this.buffer = this.buffer.length ? Buffer.concat([this.buffer, next.value]) : next.value;
    return true;
  }

  /** The next line without its line break; null at the end of the file. */
  async line() {
    for (;;) {
      const at = this.buffer.indexOf(10);
      if (at >= 0) {
        const text = this.buffer.toString("utf8", 0, at);
        this.buffer = this.buffer.subarray(at + 1);
        return text;
      }
      if (!(await this.more())) return null;
    }
  }

  /** The rows up to the line with only "\." that ends them. */
  async *rows() {
    let first = true;
    for (;;) {
      if (first && this.buffer.length >= 3 && this.buffer.toString("latin1", 0, 3) === "\\.\n") {
        this.buffer = this.buffer.subarray(3);
        return;
      }
      const end = this.buffer.indexOf("\n\\.\n");
      if (end >= 0) {
        yield this.buffer.subarray(0, end + 1);
        this.buffer = this.buffer.subarray(end + 4);
        return;
      }
      // The ending may be cut in two by the edge of a chunk: hold back as much as could belong to it.
      if (this.buffer.length > 3) {
        const ready = this.buffer.subarray(0, this.buffer.length - 3);
        this.buffer = this.buffer.subarray(this.buffer.length - 3);
        first = false;
        yield ready;
      }
      if (!(await this.more())) throw new Error("the file ends in the middle of a table: it is not complete");
    }
  }
}

const HEADER = "-- movement-tracking backup ";
const FOOTER = "-- end of backup ";

module.exports = { encrypt, Reader, HEADER, FOOTER };
