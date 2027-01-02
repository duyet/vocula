import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { changes, readListing } from "./store.mjs";

const text = readFileSync(new URL("listing.json", import.meta.url), "utf8");

test("the listing fits Apple's limits", () => {
  assert.match(readListing(text).description, /^Type something/);
});

test("a text over the limit is refused before anything is written", () => {
  const long = JSON.stringify({ ...JSON.parse(text), subtitle: "x".repeat(31) });
  assert.throws(() => readListing(long), /subtitle is longer than 30/);
});

test("only the fields that differ are sent", () => {
  assert.deepEqual(changes({ a: "1", b: null }, { a: "1", b: "2", c: "3" }), { b: "2", c: "3" });
  assert.deepEqual(changes(undefined, { a: "1" }), { a: "1" });
});
