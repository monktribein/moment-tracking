import { type AddressInfo, connect, createServer, type Server, type Socket } from "node:net";

type Reply = string | number | null | Error | { simple: string } | Reply[];

const encode = (r: Reply): string => {
  if (r === null) return "$-1\r\n";
  if (typeof r === "number") return `:${r}\r\n`;
  if (typeof r === "string") return `$${Buffer.byteLength(r)}\r\n${r}\r\n`;
  if (r instanceof Error) return `-${r.message}\r\n`;
  if (Array.isArray(r)) return `*${r.length}\r\n${r.map(encode).join("")}`;
  return `+${r.simple}\r\n`;
};

/** Reads complete commands (arrays of strings) off the front of the buffer. */
function takeCommands(buffer: Buffer): { commands: string[][]; rest: Buffer } {
  const commands: string[][] = [];
  let at = 0;
  const line = (from: number) => {
    const end = buffer.indexOf("\r\n", from);
    return end < 0 ? null : { text: buffer.toString("utf8", from, end), next: end + 2 };
  };
  outer: while (at < buffer.length) {
    const head = line(at);
    if (!head || head.text[0] !== "*") break;
    let next = head.next;
    const words: string[] = [];
    for (let i = 0; i < Number(head.text.slice(1)); i++) {
      const size = line(next);
      if (!size) break outer;
      const length = Number(size.text.slice(1));
      if (buffer.length < size.next + length + 2) break outer;
      words.push(buffer.toString("utf8", size.next, size.next + length));
      next = size.next + length + 2;
    }
    commands.push(words);
    at = next;
  }
  return { commands, rest: buffer.subarray(at) };
}

/**
 * Just enough of Redis for the cache and the rate limits, for machines without one. It speaks the real
 * protocol, so the real client is tested. CI runs the same tests on a real Redis (REDIS_TEST_URL).
 */
export async function startFakeRedis(): Promise<{ url: string; stop: () => Promise<void> }> {
  const data = new Map<string, { value: string; endsAt: number }>();
  const live = (key: string) => {
    const entry = data.get(key);
    if (entry && entry.endsAt <= Date.now()) data.delete(key);
    return data.get(key);
  };
  const run = ([name, ...a]: string[]): Reply => {
    const entry = a.length ? live(a[0]) : undefined;
    switch (name.toUpperCase()) {
      case "GET":
        return entry?.value ?? null;
      case "SET": {
        const options = a.slice(2).map((o) => o.toUpperCase());
        if (options.includes("NX") && entry) return null;
        const ex = options.indexOf("EX");
        const px = options.indexOf("PX");
        const ms = ex >= 0 ? Number(options[ex + 1]) * 1000 : px >= 0 ? Number(options[px + 1]) : Infinity;
        data.set(a[0], { value: a[1], endsAt: Date.now() + ms });
        return { simple: "OK" };
      }
      case "INCR": {
        const value = String(Number(entry?.value ?? 0) + 1);
        data.set(a[0], { value, endsAt: entry?.endsAt ?? Infinity });
        return Number(value);
      }
      case "EXPIRE":
        if (!entry) return 0;
        entry.endsAt = Date.now() + Number(a[1]) * 1000;
        return 1;
      case "PTTL":
        return !entry ? -2 : entry.endsAt === Infinity ? -1 : Math.max(1, entry.endsAt - Date.now());
      case "KEYS":
        return [...data.keys()].filter((k) => live(k) && k.startsWith(a[0].replace(/\*$/, "")));
      case "INFO":
        return "redis_version:7.0.0\r\nloading:0\r\n";
      case "PING":
        return { simple: "PONG" };
      case "CLIENT":
      case "SELECT":
        return { simple: "OK" };
      default:
        return new Error(`ERR unknown command '${name}'`);
    }
  };
  const server = createServer((socket) => {
    let waiting = Buffer.alloc(0);
    let transaction: string[][] | null = null;
    socket.on("error", () => undefined);
    socket.on("data", (chunk) => {
      const { commands, rest } = takeCommands(Buffer.concat([waiting, chunk]));
      waiting = Buffer.from(rest);
      for (const command of commands) {
        const name = command[0].toUpperCase();
        if (name === "MULTI") {
          transaction = [];
          socket.write(encode({ simple: "OK" }));
        } else if (name === "EXEC") {
          socket.write(encode((transaction ?? []).map(run)));
          transaction = null;
        } else if (transaction) {
          transaction.push(command);
          socket.write(encode({ simple: "QUEUED" }));
        } else socket.write(encode(run(command)));
      }
    });
  });
  const port = await listen(server);
  return { url: `redis://127.0.0.1:${port}`, stop: () => new Promise((resolve) => server.close(() => resolve())) };
}

const listen = (server: Server, port = 0): Promise<number> => new Promise((resolve) => server.listen(port, "127.0.0.1", () => resolve((server.address() as AddressInfo).port)));

/** A network cable to a server that can be pulled out and put back. */
export async function cableTo(target: string): Promise<{ url: string; pull: () => Promise<void>; plugIn: () => Promise<void> }> {
  const { hostname, port } = new URL(target);
  const sockets = new Set<Socket>();
  const open = () =>
    createServer((near) => {
      const far = connect(Number(port || 6379), hostname);
      for (const [a, b] of [
        [near, far],
        [far, near],
      ]) {
        sockets.add(a);
        a.on("error", () => b.destroy());
        a.on("close", () => {
          sockets.delete(a);
          b.destroy();
        });
        a.pipe(b);
      }
    });
  let server = open();
  const own = await listen(server);
  return {
    url: target.replace(/\/\/([^/]*@)?[^/]+/, (_all, credentials: string | undefined) => `//${credentials ?? ""}127.0.0.1:${own}`),
    pull: async () => {
      const closed = new Promise<void>((resolve) => server.close(() => resolve()));
      for (const s of sockets) s.destroy();
      await closed;
    },
    plugIn: async () => {
      server = open();
      await listen(server, own);
    },
  };
}
