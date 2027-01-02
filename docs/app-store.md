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

## You still have to

1. Join the Apple Developer Program.
2. Merge to `main`, so the privacy policy link works.
3. Run the app on a real iPhone and iPad: pair, record, speak, apply each effect, export, and do the same without a Mac.
4. In Xcode: `cd app && xcodegen generate`, open the project, pick your team, Product > Archive, upload.
5. In App Store Connect:
   - Privacy policy URL: `https://github.com/duyet/vocula/blob/main/PRIVACY.md`
   - Support URL: `https://github.com/duyet/vocula/issues`
   - App Privacy: "Data Not Collected"
   - Answer the age rating questions; check that the name "Vocula" is free
   - Screenshots: the `screenshots` artifact of a CI run on GitHub (6.9-inch iPhone and 13-inch iPad). They show the app without a Mac; add one or two taken while paired with a Mac.
6. Record a short video of Mac setup, pairing and speaking, and link it in the review notes.

## Review notes to paste

> Vocula lets people make speech in their own voice. No account or purchase is needed.
> The app works on its own: tap any line on the first screen to hear it in the built-in voice, apply an effect and export it. Tap the voice's name at the top for voices, recordings and Settings. Recorded lines are kept on the device.
> With the free, open-source Vocula Mac app (https://github.com/duyet/vocula), the iPhone can pair over the local network (Settings, Advanced, Use a Mac) and then speaks in the user's own voice, cloned on that Mac. Nothing is sent to us or to third parties. Creating a voice requires confirming it is your own or that the speaker agreed. Video of the full flow: [link]
