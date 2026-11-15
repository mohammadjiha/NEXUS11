// node --test index.test.js
// index.js gathers every feature module's functions for the Firebase CLI.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
require("./test_support/endpoints");
const index = require("./index");

const modules = fs.readFileSync(__dirname + "/index.js", "utf8")
  .match(/require\("\.\/(\w+)"\)/g)
  .map((r) => r.slice(11, -2))
  .filter((m) => m !== "shared");

test("index deploys every function of every feature module", () => {
  const all = [];
  for (const m of modules) all.push(...Object.keys(require("./" + m)));
  assert.deepEqual(Object.keys(index).sort(), [...all].sort());
  assert.equal(Object.keys(index).length, 124);
});

test("no two feature modules export a function with the same name", () => {
  const owner = new Map();
  for (const m of modules) {
    for (const name of Object.keys(require("./" + m))) {
      assert.ok(!owner.has(name), `${name} is exported by ${owner.get(name)} and ${m}`);
      owner.set(name, m);
    }
  }
});

test("every export is a deployable function, and helpers stay out", () => {
  for (const [name, fn] of Object.entries(index)) {
    assert.ok(fn && fn.__endpoint, `${name} is not a Cloud Function`);
  }
  assert.equal("_internals" in index, false);
});

test("every feature module is a file next to index.js with a test of its own", () => {
  for (const m of modules) {
    assert.ok(fs.existsSync(`${__dirname}/${m}.test.js`), `${m}.js has no test`);
  }
});
