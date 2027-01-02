// Makes the App Store pictures from the "screenshots" artifact of a CI run.
//
//   node frames.mjs <folder with the pictures in four sizes>
//
// Needs Playwright's Chromium; CHROME names another browser to use.
import { mkdirSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import playwright from "playwright-core";

const FRAMES = [
  ["playing", "blue", "Type it.\nHear it."],
  ["clip", "peach", "Now try it\nas a chipmunk."],
  ["teach", "mint", "Record\nyour own voice."],
  ["read", "sky", "Read it once.\nThat is enough."],
  ["speak-dark", "night", "No account.\nNo ads."],
];
const DEVICES = {
  iphone: { name: "iPhone-16-Pro-Max", width: 1320, height: 2868 },
  ipad: { name: "iPad-Pro-13-inch-M4-8GB", width: 2064, height: 2752 },
};

const here = new URL(".", import.meta.url);
const browser = await playwright.chromium.launch({ executablePath: process.env.CHROME });
for (const [device, { name, width, height }] of Object.entries(DEVICES)) {
  const page = await browser.newPage({ viewport: { width, height } });
  const folder = fileURLToPath(new URL(`screenshots/${device}/`, here));
  mkdirSync(folder, { recursive: true });
  for (const [index, [screen, look, words]] of FRAMES.entries()) {
    const url = new URL("frame.html", here);
    const picture = pathToFileURL(resolve(process.argv[2], `${name}-${screen}.png`)).href;
    url.search = new URLSearchParams({ device, look, words, screen: picture });
    await page.goto(url.href, { waitUntil: "networkidle" });
    await page.evaluate(() => Promise.all([document.fonts.ready, document.querySelector("img").decode()]));
    await page.screenshot({ path: `${folder}${index + 1}-${screen}.jpg`, type: "jpeg", quality: 92 });
  }
}
await browser.close();
