# Vocula privacy policy

Vocula has no accounts, analytics, advertising or tracking. The developer receives no data from the app.

## What the app handles

| Data | Where it goes | Why |
|---|---|---|
| Voice recordings and their text | From the iPhone or iPad to your own Mac, over an encrypted local connection | To make your voice |
| Text you ask it to speak | To your own Mac | To make the audio |
| Generated audio | Made on your Mac, copied to your device to play and export | So you can use it |
| Pairing details for your Mac | The device Keychain | To reconnect |

Live word highlighting uses Apple's on-device speech recognition. Without a Mac, in the demo, recordings stay on the device and the system voice speaks. Nothing is sent to the developer or to any third-party service. The Mac downloads the speech model from Hugging Face, which sends none of your recordings or text.

## Keeping and deleting

- Delete a take or a voice in the app to remove its recordings from your Mac.
- Audio you generated stays in `~/Library/Application Support/Vocula/outputs` on your Mac until you delete it there.
- **Unpair** removes the pairing and the audio copied to your device. Unpair before deleting the app, because iOS can keep Keychain items after an app is removed.
- Turning off **iPhone access** on the Mac disconnects every paired device.

## Your consent

Recording needs your permission to use the microphone, and you can withdraw it in Settings. Record only your own voice, or one whose owner agreed.

## Questions

Open an issue at <https://github.com/duyet/vocula/issues>.
