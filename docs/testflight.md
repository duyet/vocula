# TestFlight

The `TestFlight` workflow archives the iPhone and iPad app and the Mac app, and uploads both to App Store Connect. It runs only when someone starts it. Both use the bundle id `net.duyet.vocula`, so one app record covers them. The version comes from `MARKETING_VERSION` in `app/project.yml`; the build number is `<run number>.<run attempt>`, so it rises with every run.

Without all four secrets the run still archives and checks the apps, says which secrets are missing, and succeeds without uploading.

## Set up once

You need a paid Apple Developer Program membership.

### 1. The app record

Create it by hand: the App Store Connect API cannot.

1. Register the bundle id `net.duyet.vocula` under [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), if it is not there yet.
2. In [App Store Connect](https://appstoreconnect.apple.com), choose **Apps**, **+**, **New App**: platforms iOS and macOS, that bundle id, and any SKU such as `vocula-ios`. If the record already exists with iOS only, open it and add the macOS platform.

Another app already uses the name "Vocula", so the record may need a name such as **Vocula Voice**. The name under the icon stays "Vocula".

### 2. An API key

In App Store Connect, open **Users and Access**, **Integrations**, **App Store Connect API**, and create a team key with the **Admin** role. Cloud signing needs Admin to create the distribution certificate. Download the `.p8` file (Apple offers it once) and note the Key ID and the Issuer ID.

No certificate or `.p12` is needed: Xcode signs with the distribution certificate that Apple manages in the cloud.

### 3. Secrets, in an environment only `main` can use

The key has the Admin role, so it is not a plain repository secret: a workflow on any pushed branch could read one. Create the `testflight` environment first and allow only `main`:

```bash
gh api -X PUT repos/duyet/vocula/environments/testflight --input - <<'JSON'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
gh api -X POST repos/duyet/vocula/environments/testflight/deployment-branch-policies -f name=main
```

The team ID is shown under **Membership details** in your developer account.

```bash
gh secret set APPLE_TEAM_ID -R duyet/vocula --env testflight
gh secret set ASC_KEY_ID -R duyet/vocula --env testflight
gh secret set ASC_ISSUER_ID -R duyet/vocula --env testflight
gh secret set ASC_KEY_P8 -R duyet/vocula --env testflight < /path/to/AuthKey_XXXXXXXXXX.p8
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

The iPhone and iPad app works without a Mac, in the built-in voice. Speaking in the person's own voice needs a Mac running Vocula. For external testing, say so in the review notes, explain how to pair, and expect that a reviewer may ask for a video of it working.

## Test information

External testers need a description of the app. Paste this into **Test Information**:

> Type something, hear it, change how it sounds and export it. Vocula works on its own with the voice built into your iPhone or iPad, and keeps the lines you record on the device. To hear your own voice, pair a Mac running Vocula on the same network, in Settings: it copies your voice there, over an encrypted connection.

## The Mac app

Bundle id: `net.duyet.vocula`, the same as the iPhone and iPad app and the download from GitHub Releases.

**The sandbox that TestFlight requires stops the Mac app from starting the Python engine and from opening your voices without permission, so this build works only when the engine is installed and already running.** The download from GitHub Releases is not sandboxed and still starts the engine itself.

On first start the app shows two steps and moves on by itself when both are done:

1. **Start the engine.** Install it once, then run it in Terminal and keep that window open:

   ```bash
   uv tool install --python 3.12 "git+https://github.com/duyet/vocula#subdirectory=engine"
   ~/.local/bin/vocula-service
   ```

2. **Allow the data folder.** Press **Choose the folder…**, then **Allow**. The app only reads `~/Library/Application Support/Vocula`, and remembers it with a read-only bookmark.

Checked so far on a locally signed copy: the two first-run steps, loading voices and models, and reading takes from the folder. Not yet checked on a signed build: the folder panel itself, the microphone, new speech, hearing playback, the hot key, Finder and copy-path, starting a download and turning on iPhone access. The table says what each is expected to do.

| In the sandboxed app | |
|---|---|
| Voices, takes, speech, getting and removing models, iPhone access | Work: the engine does them |
| Playing takes and speech, **Show in Finder**, **Copy file path** | Work once the folder is allowed |
| The ⌃⌥R hot key | Works |
| **Copy Claude Code setup** | Gives the path of a release install; it cannot look for a source checkout |
| Starting or restarting the engine | Does not work |

Keep only one of the two Mac apps installed: they share a name and that bundle id.

**Testers:** internal testing is the realistic path. In our judgement external testing is likely to be refused: Beta App Review would have to install a Python engine from Terminal and download several gigabytes before the app does anything. The way out is to put the engine inside the app, which has not been done.

`app/archive-mac.sh` builds and checks the archive. CI runs it for every pull request and launches the result.

## What the app declares

- **Encryption:** `ITSAppUsesNonExemptEncryption` is false. The app uses the system's TLS and hashes the Mac's certificate; both are exempt.
- **Privacy manifest** (`app/Resources/PrivacyInfo.xcprivacy`): no tracking and no data collected by the developer; recordings and text go only to the owner's own Mac. The one required-reason API is `UserDefaults`, for the chosen language. Answer the App Privacy questions in App Store Connect the same way: **Data Not Collected**.

## What testers sent

Anyone can read the logs and artifacts of this public repository, so comments, screenshots and crash logs are encrypted for the holder of the key to `app/store/feedback.pub`, without the tester's email. That key stays outside the repository.

```bash
gh workflow run app-store.yml -R duyet/vocula --ref main -f mode=feedback
gh run download RUN_ID -R duyet/vocula -n feedback
node app/store/feedback.mjs open feedback.sealed KEY.pem FOLDER
```
