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
| Camera | Only looks for the pairing code, when you choose to scan one. No picture is kept | To pair a Mac |

Live word highlighting uses Apple's on-device speech recognition. Pairing a Mac is optional. Without one, the device's built-in voice speaks, and no text or recording leaves the device. Recordings made before pairing stay on the device until you choose to move them, and like your clips they are left out of iCloud backups. None of this is sent to the developer or to any other company. The Mac downloads the speech model from Hugging Face, which sends none of your recordings or text.

When the app starts, and when you come back to it, it asks Apple's App Store which purchases exist and which of them you own. Buying and restoring a purchase go to Apple too. Apple answers under its own privacy policy, and none of these requests holds your text or recordings.

## Keeping and deleting

- Delete a take or a voice in the app to remove its recordings from the device, or from your Mac if you paired one. Without a Mac, deleting the app deletes them too.
- Delete a clip in the list of your clips to remove it from the device. Deleting a voice deletes its clips there too. Clips made on a Mac also stay in `~/Library/Application Support/Vocula/outputs` on that Mac until you delete them there.
- **Unpair** removes the pairing and the clips that the Mac made from your device. Unpair before deleting the app, because iOS can keep Keychain items after an app is removed.
- Turning off **iPhone access** on the Mac disconnects every paired device.

## Your consent

Recording needs your permission to use the microphone, and you can withdraw it in Settings. Record only your own voice, or one whose owner agreed.

## Questions

Open an issue at <https://github.com/duyet/vocula/issues>.
