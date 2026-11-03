// node --test functions/gemini_config.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const g = require("./gemini_config");

test("a form check video thinks at low on Gemini 3", () => {
  const c = g.generateConfig({
    model: "gemini-3.8-flash", mimeType: "video/mp4", hasFile: true, jsonOnly: true,
  });
  assert.deepEqual(c, {
    responseMimeType: "application/json",
    thinkingConfig: { thinkingLevel: "LOW" },
  });
  const mov = g.generateConfig({ model: "gemini-3-pro", mimeType: "video/quicktime", hasFile: true });
  assert.deepEqual(mov, { thinkingConfig: { thinkingLevel: "LOW" } });
});

test("photos and text keep Gemini's default thinking", () => {
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", mimeType: "image/jpeg", hasFile: true, jsonOnly: true }),
    { responseMimeType: "application/json" });
  assert.equal(g.generateConfig({ model: "gemini-3.8-flash", hasFile: false }), null);
  // A video mime type without the file is not a video call.
  assert.equal(g.generateConfig({ model: "gemini-3.8-flash", mimeType: "video/mp4", hasFile: false }), null);
});

test("older models never get thinkingLevel, which they reject", () => {
  assert.equal(g.supportsThinkingLevel("gemini-2.5-flash"), false);
  assert.equal(g.supportsThinkingLevel("gemini-1.5-pro"), false);
  assert.equal(g.supportsThinkingLevel(""), false);
  assert.equal(g.supportsThinkingLevel("gemini-3.8-flash"), true);
  assert.equal(g.supportsThinkingLevel("gemini-10-flash"), true);
  assert.equal(
    g.generateConfig({ model: "gemini-2.5-flash", mimeType: "video/mp4", hasFile: true }), null);
});
