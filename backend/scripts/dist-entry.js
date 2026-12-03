/**
 * Run after `nest build`. The build also compiles ../pharma/api, so TypeScript writes the API to
 * dist/backend/src/main.js. This writes dist/main.js so `npm run start:prod` / `node dist/main.js`
 * (the Render start command) keep working unchanged.
 */
const fs = require("fs");
const path = require("path");

const dist = path.join(__dirname, "..", "dist");
const real = path.join(dist, "backend", "src", "main.js");
if (!fs.existsSync(real)) {
  console.error(`dist-entry: ${path.relative(process.cwd(), real)} not found; did nest build run?`);
  process.exit(1);
}
fs.writeFileSync(path.join(dist, "main.js"), 'require("./backend/src/main");\n');
console.log("dist-entry: dist/main.js -> dist/backend/src/main.js");
