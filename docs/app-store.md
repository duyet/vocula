# App Store submission

Checked against the [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/). Approval is Apple's decision; this lowers the known risks.

## Handled in the code

| Guideline | Risk | Handling |
|---|---|---|
| 4.2.3(i) works without another app | The app was only a companion to the Mac | Works without a Mac from the first start: built-in voice, recordings, effects and export. Pairing is optional, in Settings |
| 2.1 reviewer can test it | Review has no paired Mac | Nothing to pair for most of the app, plus a video of the Mac flow (below) |
| 5.1.1(i) privacy policy | None existed | `PRIVACY.md`, linked in the app |
| Privacy manifest, app icon, export compliance | Upload warnings or rejection | Added |
| 2.4.1 runs on iPad | iPhone only | Universal app, all iPad orientations |

## The page

Only the iPhone and iPad app goes to the App Store. The Mac app cannot: the store's sandbox stops it from starting its engine, and review refuses an app that needs something installed from Terminal first.

The texts are in [`app/store/listing.json`](../app/store/listing.json) and the pictures in `app/store/screenshots`. The `App Store` workflow works on the page, from `main` only:

```bash
gh workflow run app-store.yml -R duyet/vocula --ref main -f mode=check   # only reads
gh workflow run app-store.yml -R duyet/vocula --ref main -f mode=apply   # texts, pictures and the newest build
gh workflow run app-store.yml -R duyet/vocula --ref main -f mode=submit  # sends it to App Review
```

Upload the build with the [TestFlight](testflight.md) workflow first. To make the pictures again, download the `screenshots` artifact of a CI run and give its `sizes` folder to `app/store/frames.mjs`.

## Only the owner can do

These are statements in the owner's name, or cannot be set from outside, so the workflow only reports them. In [App Store Connect](https://appstoreconnect.apple.com), open the app:

| Where | What | What fits the app |
|---|---|---|
| The version's page, **App Review Information** | Name, phone and email of a contact. Run `apply` again afterwards: the review notes can only be saved with them | Yours |
| **App Information**, Content Rights | Whether it has third-party content | No |
| **App Information**, Age Rating | The questions | None or No to all |
| **App Privacy** | Privacy policy address, then the questions, then **Publish** | The address in `listing.json`; Data Not Collected |
| **Pricing and Availability** | Price and countries | Free |
| **Business**, or the banner it shows | EU trader status, and any new agreement | Yours |

## Purchases

The app asks for these two products by their ids, and has no limit until App Store Connect offers them. They are made once, by hand, under **Monetization**. Apple takes the first purchases only from the website, together with a version: on the version's page, add both under **In-App Purchases and Subscriptions** before submitting.

| | Lifetime | Weekly |
|---|---|---|
| Where | In-App Purchases, type Non-Consumable | Subscriptions, in a new group named Unlimited clips |
| Reference name | Lifetime | Weekly |
| Product ID | `net.duyet.vocula.lifetime` | `net.duyet.vocula.weekly` |
| Duration | | 1 week |
| Price, United States | $19.00 | $2.00 |
| Display name, English (U.S.) | Vocula Lifetime | Vocula Weekly |
| Description | Unlimited clips, paid once | Unlimited clips, renewed every week |
| Review screenshot | The `alone-3-limit` picture of a CI run | The same |

Selling needs the **Paid Apps** agreement with bank and tax details, under **Business**. Only the owner can sign it. Until it is active the products do not load, so the app stays without a limit.

The UI tests buy from Xcode's test store, described in `app/UITests/Vocula.storekit`. Keep its ids and prices equal to the table.

Before submitting, try the TestFlight build on a real iPhone: record a line, scan a Mac's code, apply an effect and share the clip. The simulator has no microphone or camera, so nobody has tried those.
