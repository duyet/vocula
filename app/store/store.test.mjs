import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import crypto from "node:crypto";
import test from "node:test";
import { seal, unseal } from "./feedback.mjs";
import { changes, readListing } from "./store.mjs";

const text = readFileSync(new URL("listing.json", import.meta.url), "utf8");

test("the listing fits Apple's limits", () => {
  assert.match(readListing(text).description, /^Type something/);
});

test("every keyword counts for search", () => {
  const { name, subtitle, keywords } = JSON.parse(text);
  const shown = `${name} ${subtitle}`.toLowerCase().match(/[a-z]+/g);
  for (const word of keywords.split(",")) {
    assert.match(word, /^\S{3,}$/, "Apple wants more than two characters, and a space is a lost byte");
    assert.ok(!shown.includes(word), `${word} is in the name or subtitle, which Apple searches too`);
  }
});

test("a text over the limit is refused before anything is written", () => {
  const long = JSON.stringify({ ...JSON.parse(text), subtitle: "x".repeat(31) });
  assert.throws(() => readListing(long), /subtitle is longer than 30/);
});

test("only the fields that differ are sent", () => {
  assert.deepEqual(changes({ a: "1", b: null }, { a: "1", b: "2", c: "3" }), { b: "2", c: "3" });
  assert.deepEqual(changes(undefined, { a: "1" }), { a: "1" });
});

test("only the owner can read the testers' feedback", () => {
  const pair = () => crypto.generateKeyPairSync("rsa", {
    modulusLength: 2048, publicKeyEncoding: { type: "spki", format: "pem" }, privateKeyEncoding: { type: "pkcs8", format: "pem" } });
  const asker = pair();
  const sealed = seal("The button is cut off. Ổn", asker.publicKey);
  assert.equal(unseal(sealed, asker.privateKey), "The button is cut off. Ổn");
  assert.doesNotMatch(sealed, /button/);
  assert.throws(() => unseal(sealed, pair().privateKey));
});
