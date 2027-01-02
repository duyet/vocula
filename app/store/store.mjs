// Fills in the App Store page of the iPhone and iPad app from listing.json and screenshots/, through
// the App Store Connect API. Run by .github/workflows/app-store.yml.
//
//   node store.mjs check    what is set, and what would change; writes nothing
//   node store.mjs apply    writes the texts, screenshots and newest build; never submits
//   node store.mjs submit   sends the version to App Review
//
// It never answers for the owner: age rating, content rights, App Privacy, price, countries, EU trader
// status and the contact for App Review are only reported. The workflow's log is public, so a contact is
// shown as set or empty.
import crypto from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

const here = fileURLToPath(new URL(".", import.meta.url));
const EDITABLE = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"];
// Apple counts the keywords in bytes.
const LIMITS = { name: 30, subtitle: 30, keywords: 100, promotionalText: 170, description: 4000, reviewNotes: 4000 };
// One size of each is enough: App Store Connect scales it down for smaller screens.
const SETS = { iphone: "APP_IPHONE_67", ipad: "APP_IPAD_PRO_3GEN_129" };

/** listing.json with its lines joined, after checking Apple's length limits. */
export function readListing(text) {
  const listing = JSON.parse(text);
  for (const key of ["description", "reviewNotes"]) listing[key] = listing[key].join("\n");
  for (const [key, limit] of Object.entries(LIMITS))
    if (Buffer.byteLength(listing[key]) > limit) throw new Error(`${key} is longer than ${limit}`);
  return listing;
}

/** The fields of `want` that differ from what App Store Connect has. */
export function changes(have, want) {
  return Object.fromEntries(Object.entries(want).filter(([key, value]) => (have?.[key] ?? null) !== value));
}

function token() {
  const part = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const claims = { iss: process.env.ASC_ISSUER_ID, iat: now, exp: now + 600, aud: "appstoreconnect-v1" };
  const data = `${part({ alg: "ES256", kid: process.env.ASC_KEY_ID, typ: "JWT" })}.${part(claims)}`;
  const key = { key: process.env.ASC_KEY_P8, dsaEncoding: "ieee-p1363" };
  return `${data}.${crypto.sign("sha256", Buffer.from(data), key).toString("base64url")}`;
}

/** One API call; null for a 404. Apple's own words are in the error. */
export async function api(method, path, data) {
  const response = await fetch(`https://api.appstoreconnect.apple.com/v1/${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, "Content-Type": "application/json" },
    body: data && JSON.stringify({ data }),
    signal: AbortSignal.timeout(60_000),
  });
  if (response.status === 404) return null;
  const text = await response.text();
  const body = text ? JSON.parse(text) : {};
  if (!response.ok) {
    const problems = (body.errors ?? []).flatMap((e) => [e, ...Object.values(e.meta?.associatedErrors ?? {}).flat()]);
    throw new Error(`${method} ${path.split("?")[0]}: ${response.status} ${problems.map((e) => e.detail).join("; ")}`);
  }
  return body;
}

const ref = (type, id) => ({ data: { type, id } });
const state = (version) => version.attributes.appVersionState ?? version.attributes.appStoreState;

/** Update what exists, or create it. Returns its id. */
async function save(type, have, attributes, relationships) {
  const body = have
    ? await api("PATCH", `${type}/${have.id}`, { type, id: have.id, attributes })
    : await api("POST", type, { type, attributes, relationships });
  return body.data.id;
}

async function upload(set, file, bytes, checksum) {
  const attributes = { fileName: file, fileSize: bytes.length };
  const shot = (await api("POST", "appScreenshots", {
    type: "appScreenshots", attributes, relationships: { appScreenshotSet: ref("appScreenshotSets", set) },
  })).data;
  for (const part of shot.attributes.uploadOperations) {
    const response = await fetch(part.url, {
      method: part.method,
      headers: Object.fromEntries(part.requestHeaders.map((h) => [h.name, h.value])),
      body: bytes.subarray(part.offset, part.offset + part.length),
      signal: AbortSignal.timeout(120_000),
    });
    if (!response.ok) throw new Error(`${file}: upload answered ${response.status}`);
  }
  await api("PATCH", `appScreenshots/${shot.id}`, {
    type: "appScreenshots", id: shot.id, attributes: { uploaded: true, sourceFileChecksum: checksum },
  });
  return shot.id;
}

async function main(mode) {
  if (!["check", "apply", "submit"].includes(mode)) throw new Error("usage: store.mjs check | apply | submit");
  const write = mode === "apply";
  const listing = readListing(readFileSync(`${here}listing.json`, "utf8"));
  const wanted = readFileSync(`${here}../project.yml`, "utf8").match(/MARKETING_VERSION: "([\d.]+)"/)[1];
  const tell = (what, diff) => console.log(`${what}: ${Object.keys(diff).join(", ") || "as in the repo"}`);

  const app = (await api("GET", `apps?filter[bundleId]=${listing.bundleId}`)).data.find(
    (a) => a.attributes.bundleId === listing.bundleId);
  if (!app) throw new Error(`There is no app record for ${listing.bundleId}`);
  console.log(`App: ${app.attributes.name}`);

  const versions = (await api("GET", `apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=20`)).data;
  for (const v of versions) console.log(`Version: ${v.attributes.versionString}, ${state(v)}`);
  const builds = (await api("GET", `builds?filter[app]=${app.id}&filter[preReleaseVersion.platform]=IOS` +
    `&filter[preReleaseVersion.version]=${wanted}&sort=-uploadedDate&limit=5`)).data;
  for (const b of builds) console.log(`Build of ${wanted}: ${b.attributes.version}, ${b.attributes.processingState}`);
  const build = builds.find((b) => b.attributes.processingState === "VALID" && !b.attributes.expired);
  let version = versions.find((v) => EDITABLE.includes(state(v)));

  if (mode === "submit") return submit(app, version, wanted);

  // The page's own facts: name, subtitle, privacy policy and categories.
  const info = (await api("GET", `apps/${app.id}/appInfos?include=primaryCategory,secondaryCategory`)).data.find(
    (i) => EDITABLE.includes(i.attributes.state ?? i.attributes.appStoreState));
  if (info) {
    const names = (await api("GET", `appInfos/${info.id}/appInfoLocalizations`)).data;
    const name = names.find((l) => l.attributes.locale === listing.locale);
    const facts = changes(name?.attributes,
      { name: listing.name, subtitle: listing.subtitle, privacyPolicyUrl: listing.privacyPolicyUrl });
    tell(`Name, subtitle and privacy policy (${listing.locale}${name ? "" : ", missing"})`, facts);
    if (write && Object.keys(facts).length)
      await save("appInfoLocalizations", name, name ? facts : { locale: listing.locale, ...facts },
        { appInfo: ref("appInfos", info.id) });
    const category = (key) => info.relationships[key]?.data?.id ?? null;
    const sorted = changes({ primaryCategory: category("primaryCategory"), secondaryCategory: category("secondaryCategory") },
      { primaryCategory: listing.primaryCategory, secondaryCategory: listing.secondaryCategory });
    tell("Categories", sorted);
    if (write && Object.keys(sorted).length)
      await api("PATCH", `appInfos/${info.id}`, {
        type: "appInfos", id: info.id,
        relationships: Object.fromEntries(Object.entries(sorted).map(([key, id]) => [key, ref("appCategories", id)])),
      });
  }

  // The version, its texts, screenshots and build.
  const facts = changes(version?.attributes,
    { versionString: wanted, copyright: listing.copyright, releaseType: "AFTER_APPROVAL" });
  tell(`Version ${wanted}${version ? "" : " (to be created)"}`, facts);
  if (write && Object.keys(facts).length) {
    const id = await save("appStoreVersions", version, version ? facts : { platform: "IOS", ...facts }, { app: ref("apps", app.id) });
    version = (await api("GET", `appStoreVersions/${id}`)).data;
  }
  const page = version && (await api("GET", `appStoreVersions/${version.id}/appStoreVersionLocalizations`)).data.find(
    (l) => l.attributes.locale === listing.locale);
  const { description, keywords, promotionalText, supportUrl, marketingUrl } = listing;
  const texts = changes(page?.attributes, { description, keywords, promotionalText, supportUrl, marketingUrl });
  tell("Texts", texts);
  let pageID = page?.id;
  if (write && Object.keys(texts).length)
    pageID = await save("appStoreVersionLocalizations", page, page ? texts : { locale: listing.locale, ...texts },
      { appStoreVersion: ref("appStoreVersions", version.id) });

  const sets = pageID ? (await api("GET", `appStoreVersionLocalizations/${pageID}/appScreenshotSets`)).data : [];
  for (const [folder, screenshotDisplayType] of Object.entries(SETS)) {
    const files = readdirSync(`${here}screenshots/${folder}`).filter((f) => f.endsWith(".jpg")).sort().map((name) => {
      const bytes = readFileSync(`${here}screenshots/${folder}/${name}`);
      return { name, bytes, checksum: crypto.createHash("md5").update(bytes).digest("hex") };
    });
    const set = sets.find((s) => s.attributes.screenshotDisplayType === screenshotDisplayType);
    const old = set ? (await api("GET", `appScreenshotSets/${set.id}/appScreenshots`)).data : [];
    const same = old.map((s) => s.attributes.sourceFileChecksum).join() === files.map((f) => f.checksum).join();
    console.log(`Screenshots, ${folder}: ${same ? "as in the repo" : `${old.length} there, ${files.length} in the repo`}`);
    if (!write || same) continue;
    for (const shot of old) await api("DELETE", `appScreenshots/${shot.id}`);
    const setID = set?.id ?? (await save("appScreenshotSets", null, { screenshotDisplayType },
      { appStoreVersionLocalization: ref("appStoreVersionLocalizations", pageID) }));
    const ids = [];
    for (const file of files) ids.push(await upload(setID, file.name, file.bytes, file.checksum));
    await api("PATCH", `appScreenshotSets/${setID}/relationships/appScreenshots`, ids.map((id) => ({ type: "appScreenshots", id })));
  }

  const attached = version && (await api("GET", `appStoreVersions/${version.id}/build`))?.data;
  console.log(`Build on the page: ${attached?.attributes.version ?? "none"}; newest ready: ${build?.attributes.version ?? "none"}`);
  if (write && build && attached?.id !== build.id)
    await api("PATCH", `appStoreVersions/${version.id}/relationships/build`, { type: "builds", id: build.id });

  // App Store Connect takes the notes only together with a full contact, which is the owner's to give.
  const review = version && (await api("GET", `appStoreVersions/${version.id}/appStoreReviewDetail`))?.data;
  const contact = ["contactFirstName", "contactLastName", "contactPhone", "contactEmail"];
  const empty = contact.filter((key) => !review?.attributes[key]);
  const notes = changes(review?.attributes, { notes: listing.reviewNotes, demoAccountRequired: false });
  tell("Review notes", notes);
  if (write && !empty.length && Object.keys(notes).length) await save("appStoreReviewDetails", review, notes);

  console.log("\nOnly the owner can set:");
  console.log(`  Contact for App Review: ${empty.length ? `empty: ${empty.join(", ")}` : "set"}`);
  console.log(`  Content rights: ${app.attributes.contentRightsDeclaration ?? "not answered"}`);
  const age = info && (await api("GET", `appInfos/${info.id}/ageRatingDeclaration`))?.data?.attributes;
  // Only for apps made for kids, games in South Korea, and a page of one's own: an empty one is an answer.
  const optional = ["kidsAgeBand", "gracRatingClassificationNumber", "developerAgeRatingInfoUrl"];
  const open = Object.keys(age ?? {}).filter((key) => age[key] === null && !optional.includes(key));
  console.log(`  Age rating: ${open.length ? `not answered: ${open.join(", ")}` : "answered"}`);
  const price = (await api("GET", `apps/${app.id}/appPriceSchedule`))?.data;
  console.log(`  Price: ${price ? "set" : "not set"}`);
  const countries = (await api("GET", `apps/${app.id}/appAvailabilityV2`))?.data;
  console.log(`  Countries: ${countries ? "set" : "not set"}`);
  console.log("  App Privacy and EU trader status: cannot be read here");
}

/** Sends the prepared version to App Review. Apple refuses it if anything is missing, and says what. */
async function submit(app, version, wanted) {
  if (version?.attributes.versionString !== wanted) throw new Error(`Version ${wanted} is not ready to submit; run apply first`);
  if (!(await api("GET", `appStoreVersions/${version.id}/build`))?.data) throw new Error("No build is attached; run apply first");
  const open = (await api("GET", `reviewSubmissions?filter[app]=${app.id}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW`)).data[0];
  const id = open?.id ?? (await save("reviewSubmissions", null, { platform: "IOS" }, { app: ref("apps", app.id) }));
  if (!(await api("GET", `reviewSubmissions/${id}/items`)).data.length)
    await save("reviewSubmissionItems", null, undefined,
      { reviewSubmission: ref("reviewSubmissions", id), appStoreVersion: ref("appStoreVersions", version.id) });
  await api("PATCH", `reviewSubmissions/${id}`, { type: "reviewSubmissions", id, attributes: { submitted: true } });
  console.log(`Version ${wanted} is submitted for App Review`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main(process.argv[2]).catch((error) => {
    console.error(`::error::${error.message}`);
    process.exit(1);
  });
}
