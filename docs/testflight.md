# TestFlight

The `TestFlight` workflow archives the iPhone and iPad app and uploads it to App Store Connect. It runs only when someone starts it. Bundle id: `net.duyet.vocula.ios`. The version comes from `MARKETING_VERSION` in `app/project.yml`; the build number is `<run number>.<run attempt>`, so it rises with every run.

Without all four secrets the run still archives and checks the app, says which secrets are missing, and succeeds without uploading.

## Set up once

You need a paid Apple Developer Program membership.

### 1. The app record

Create it by hand: the App Store Connect API cannot.

1. Register the bundle id `net.duyet.vocula.ios` under [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), if it is not there yet.
2. In [App Store Connect](https://appstoreconnect.apple.com), choose **Apps**, **+**, **New App**: platform iOS, that bundle id, and any SKU such as `vocula-ios`.

Another app already uses the name "Vocula", so the record may need a name such as **Vocula Voice**. The name under the icon stays "Vocula".

### 2. An API key

In App Store Connect, open **Users and Access**, **Integrations**, **App Store Connect API**, and create a team key with the **Admin** role. Cloud signing needs Admin to create the distribution certificate. Download the `.p8` file (Apple offers it once) and note the Key ID and the Issuer ID.

No certificate or `.p12` is needed: Xcode signs with the distribution certificate that Apple manages in the cloud.

### 3. Repository secrets

The team ID is shown under **Membership details** in your developer account.

```bash
gh secret set APPLE_TEAM_ID -R duyet/vocula
gh secret set ASC_KEY_ID -R duyet/vocula
gh secret set ASC_ISSUER_ID -R duyet/vocula
gh secret set ASC_KEY_P8 -R duyet/vocula < /path/to/AuthKey_XXXXXXXXXX.p8
```

The first three prompt for the value, which keeps it out of your shell history. `ASC_KEY_P8` is the text of the `.p8` file as it is, not base64.

## Upload a build

```bash
gh workflow run testflight.yml -R duyet/vocula --ref main
gh run watch -R duyet/vocula
```

GitHub offers a workflow started by hand only once its file is on the default branch.

Apple then processes the build for some minutes before it appears under the app's **TestFlight** tab.

## Testers

| | Internal | External |
|---|---|---|
| Who | Up to 100 people with a role on your App Store Connect team | Up to 10,000 people, by email or public link |
| Apple review | None | The first build of a version goes through Beta App Review |
| Available | When processing ends | After approval |
| Also needs | A group under **Internal Testing** | A group under **External Testing**, test information, a contact and a privacy policy URL |

Builds expire after 90 days.

The app is useless without a Mac running Vocula. For external testing, say so in the review notes, explain how to pair, and expect that a reviewer may ask for a video of it working.

## Test information

External testers need a description of the app. Paste this into **Test Information**:

> Clone your voice locally. Vocula clones your voice on your own Mac. This app records lines and plays speech on your iPhone or iPad, over an encrypted connection to that Mac, where your voices are stored. It needs a Mac running Vocula on the same network.

## What the app declares

- **Encryption:** `ITSAppUsesNonExemptEncryption` is false. The app uses the system's TLS and hashes the Mac's certificate; both are exempt.
- **Privacy manifest** (`app/Resources/PrivacyInfo.xcprivacy`): no tracking and no data collected by the developer; recordings and text go only to the owner's own Mac. The one required-reason API is `UserDefaults`, for the chosen language. Answer the App Privacy questions in App Store Connect the same way: **Data Not Collected**.
