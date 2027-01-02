# Vocula privacy policy

Vocula has no accounts, analytics, advertising or tracking. The developer receives no data from the app. Apple handles purchases, and tells the developer only how many were sold and where, never who bought them.

## What the app handles

| Data | Where it goes | Why |
|---|---|---|
| Voice recordings and their text | Kept on the iPhone or iPad. If you pair a Mac, sent to that Mac over an encrypted local connection | To make your voice |
| Text you ask it to speak | Spoken on the device, or by your own Mac if you pair one | To make the audio |
| Clips you made, and their text | Kept on the device until you delete them. With a paired Mac they are made there and copied to the device | So you can play and share them again |
| Pairing details for your Mac | The device Keychain | To reconnect |
| How many clips you made today | Kept on the device | To count the free ones |
| Which model you picked when you compared some, for each voice | Kept on the device where you compared them, until you delete the voice | To count your picks |
| Camera | Only looks for the pairing code, when you choose to scan one. No picture is kept | To pair a Mac |

Live word highlighting uses Apple's on-device speech recognition. Pairing a Mac is optional. Without one, the device's built-in voice speaks and nothing leaves the device. Recordings made before pairing stay on the device until you choose to move them, and like your clips they are left out of iCloud backups. None of your recordings, text or clips are sent to the developer or to any third-party service.

## What the iPhone and iPad ask the internet for

Two things. The first is asked in every copy, whether from the App Store, TestFlight or built by you. The second is asked by itself, and only in the copy from the App Store.

**1. Which purchases exist, and which you own.** When the app starts, each time it comes to the front and when you open the page about unlimited clips, Vocula asks Apple's App Store, through StoreKit, which of its purchases this Apple Account owns. It also asks which purchases it offers, until the App Store has answered once. Buying, and **Restore purchases**, go to Apple too. That is how the daily limit on new clips is lifted. StoreKit answers from the device or from Apple's own servers, and Apple sees the request as it does for any app. Vocula sends no request of its own for this, and the answer is not sent on to the developer or anyone else.

**2. Whether a newer Vocula is out.**

| Asked | When | What the request contains |
|---|---|---|
| Apple, at `itunes.apple.com/lookup?bundleId=net.duyet.vocula`, its public lookup of apps | At most once a day, when the app opens | The app's bundle id in the address, and the app's name, its build number and the system's version, which the system adds to every request |

Apple answers with the newest version and the address of the app's page. If one is newer, the app shows a line with a button that opens the App Store. It keeps only that version and address on the device. The request holds no recordings, text, voices, language or identifier of you, and no cookie is sent or kept. Apple and the networks on the way see the IP address of your connection. To tell a copy from the App Store from one from TestFlight, the app asks Apple's StoreKit, which answers from the device or from Apple's own servers; no request of Vocula's own is made for that. A copy from TestFlight, or one you built yourself, makes no such request. If the answer is missing or wrong, nothing is shown. Nothing is downloaded or installed by it.

## What the Mac asks the internet for

The Mac makes two requests of its own:

| Asked | When | What the request contains |
|---|---|---|
| GitHub, for the public list of models | Once a day, and when you open **Models** if the list is older than an hour. If a request fails, again every hour until one works | The address of that file, the name "Vocula", and the mark GitHub gave the copy the Mac already has |
| Hugging Face, for the files of a model | When you press **Get** or **Update** under **Models**, press the button for the speech model, or make a clip in the Mac app for a voice whose model is not on the Mac yet | The address of each file, and the name "Vocula" |

Nothing that is done on a paired iPhone or iPad, or in Claude Code, starts the download of a model. They are told to get it on the Mac.

The list also names the newest Vocula, which is how the Mac app learns of a newer version; that needs no request of its own. Neither request contains your recordings, text, voices, language, Vocula's version, a cookie, an account or a login token, and no usage reports are sent. Like every site you visit, GitHub, Hugging Face and the networks that deliver their files see the IP address of your connection, and Hugging Face sees which model is downloaded. Their own privacy policies apply to that. When you install Vocula from its source, its Python packages come from their usual package host too.

## Keeping and deleting

- Delete a take or a voice in the app to remove its recordings from the device, or from your Mac if you paired one. Without a Mac, deleting the app deletes them too.
- Delete a clip in the list of your clips to remove it from the device. Deleting a voice deletes its clips there too. Clips made on a Mac also stay in `~/Library/Application Support/Vocula/outputs` on that Mac until you delete them there.
- **Unpair** removes the pairing and the clips that the Mac made from your device. Unpair before deleting the app, because iOS can keep Keychain items after an app is removed.
- Turning off **iPhone access** on the Mac disconnects every paired device.

## Your consent

Recording needs your permission to use the microphone, and you can withdraw it in Settings. Record only your own voice, or one whose owner agreed.

## Questions

Open an issue at <https://github.com/duyet/vocula/issues>.
