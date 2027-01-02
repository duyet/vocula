// Fetches what TestFlight testers sent: comments, screenshots and crash logs. The repository is public, and
// so are its logs and artifacts, so the log shows only counts, and the rest is encrypted for the owner.
//
//   node feedback.mjs fetch FILE         for the holder of the key to feedback.pub
//   node feedback.mjs open FILE KEY DIR  on that person's own machine
import crypto from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { api } from "./store.mjs";

export function seal(text, publicKey) {
  const key = crypto.randomBytes(32), iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv("aes-256-gcm", key, iv);
  const body = Buffer.concat([cipher.update(text, "utf8"), cipher.final()]);
  const parts = [crypto.publicEncrypt({ key: publicKey, oaepHash: "sha256" }, key), iv, cipher.getAuthTag(), body];
  return parts.map((part) => part.toString("base64")).join("\n");
}

export function unseal(sealed, privateKey) {
  const [key, iv, tag, body] = sealed.split("\n").map((part) => Buffer.from(part, "base64"));
  const decipher = crypto.createDecipheriv("aes-256-gcm", crypto.privateDecrypt({ key: privateKey, oaepHash: "sha256" }, key), iv);
  decipher.setAuthTag(tag);
  return Buffer.concat([decipher.update(body), decipher.final()]).toString("utf8");
}

async function fetchAll(bundleId) {
  const app = (await api("GET", `apps?filter[bundleId]=${bundleId}`)).data.find((a) => a.attributes.bundleId === bundleId);
  const found = [];
  for (const kind of ["betaFeedbackScreenshotSubmissions", "betaFeedbackCrashSubmissions"]) {
    const { data, links } = await api("GET", `apps/${app.id}/${kind}?limit=200&include=build`);
    console.log(`${kind}: ${data.length}${links?.next ? " or more" : ""}`);
    for (const { id, attributes, relationships } of data) {
      const { email, screenshots, ...facts } = attributes;  // Who sent it is not needed to fix it.
      const item = { kind, id, build: relationships?.build?.data?.id, ...facts, pictures: [] };
      for (const shot of screenshots ?? []) {
        const answer = await fetch(shot.url, { signal: AbortSignal.timeout(60_000) });
        if (answer.ok) item.pictures.push(Buffer.from(await answer.arrayBuffer()).toString("base64"));
      }
      if (kind === "betaFeedbackCrashSubmissions")
        item.log = (await api("GET", `betaFeedbackCrashSubmissions/${id}/crashLog`))?.data?.attributes?.logText;
      found.push(item);
    }
  }
  return found;
}

async function main([mode, file, key, folder]) {
  if (mode === "fetch") {
    const recipient = readFileSync(new URL("feedback.pub", import.meta.url), "utf8");
    const { bundleId } = JSON.parse(readFileSync(new URL("listing.json", import.meta.url), "utf8"));
    writeFileSync(file, seal(JSON.stringify(await fetchAll(bundleId)), recipient));
  } else if (mode === "open") {
    mkdirSync(folder, { recursive: true });
    for (const [index, { pictures, ...item }] of JSON.parse(unseal(readFileSync(file, "utf8"), readFileSync(key, "utf8"))).entries()) {
      writeFileSync(`${folder}/${index}.json`, JSON.stringify(item, null, 2));
      pictures.forEach((picture, n) => writeFileSync(`${folder}/${index}-${n}.jpg`, Buffer.from(picture, "base64")));
    }
  } else {
    throw new Error("usage: feedback.mjs fetch FILE | open FILE KEY DIR");
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).catch((error) => {
    console.error(`::error::${error.message.replace(/\s+/g, " ")}`);
    process.exit(1);
  });
}
