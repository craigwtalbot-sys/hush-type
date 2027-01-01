<p align="center"><img src="docs/images/icon.png" width="112" alt="Hush Type icon"></p>

<h1 align="center">Hush Type</h1>

<p align="center">Private dictation for Mac. Press Fn, talk, and clean text lands where your cursor is.</p>

Hush Type is a menu bar app that turns speech into text on your own Mac. It runs the open Qwen3-ASR speech model locally, so your voice isn't sent to a cloud service, and there's no account or subscription.

<p align="center"><img src="docs/images/demo.gif" width="400" alt="Demo: a spoken reply with filler words and a changed day is pasted into a message thread as clean text"></p>

<p align="center"><em>Staged demo with a sample voice and thread. The transcript and cleanup come from the app.</em></p>

![Hush Type dashboard showing words dictated over the last seven days](docs/images/overview.png)

*Screenshots use sample data.*

## What it does

- **Types where you're working.** Dictation is pasted at your cursor, and your clipboard is restored afterward.
- **Cleans up as it goes.** It drops "um" and "uh", trims false starts, and handles corrections like "Thursday, actually Friday".
- **Adapts to the app you're in.** Formatting changes for email, chat, documents, code and CRM notes.
- **Learns your words.** Add names and terms to a personal dictionary. It can also pick up spelling corrections you make right after dictating.
- **Takes voice commands.** Say "new paragraph", "scratch that" or "make that a bullet list".
- **Shows its work.** History keeps your last ten dictations, with the original transcript beside the final text.

![History view comparing the original transcript with the final text](docs/images/history.png)

## How to use it

| Action | What happens |
| --- | --- |
| Hold Fn and speak, then release | Records while you hold the key |
| Tap Fn, speak, tap Fn again | Records hands-free |
| Press Esc | Cancels the recording |

Each recording can run up to two minutes.

These commands work when you say them on their own, right after a dictation:

| Say | Result |
| --- | --- |
| "scratch that" or "undo last dictation" | Removes the last dictation |
| "capitalize that" | Capitalizes the first letter |
| "make that a bullet list" | Turns it into bullets |
| "copy that" | Copies the last dictation |

Say "new paragraph" or "new line" at any point while you're dictating.

## Privacy

- Transcription runs on your Mac through a local connection. Nothing goes to a transcription service.
- Optional AI polish uses Apple's on-device model.
- Audio is deleted once a dictation is saved. Failed recordings are kept for up to 24 hours so you can retry them.
- History and your dictionary stay on your Mac. You can clear history at any time.
- While "Learn from corrections" is on, the app checks the text it just inserted for up to two minutes to spot spelling fixes. It skips password fields, and you can turn it off in Preferences.

Once text is pasted into another app, that app's own syncing and privacy rules apply.

## Requirements

- A Mac with Apple silicon
- macOS 27.3 or later (the only version tested so far)
- About 1 GB of space for the speech model
- Microphone and Accessibility permissions

## Install

There's no ready-made download yet. For now, you can build it from source.

<details>
<summary><strong>Build from source</strong></summary>

These steps are for people comfortable with Terminal. They haven't been tested on a second Mac yet, so please open an issue if something breaks.

1. Install the Xcode command line tools and the speech engine:

   ```bash
   xcode-select --install
   brew install llama.cpp
   ```

2. Download `Qwen3-ASR-0.6B-Q8_0.gguf` and `mmproj-Qwen3-ASR-0.6B-Q8_0.gguf` from [ggml-org/Qwen3-ASR-0.6B-GGUF](https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF). Hush Type was developed with a different conversion of the same model, so results may vary.

3. Put both files in this folder:

   ```
   ~/Library/Application Support/app.enjoy.desktop/dictation-models/qwen3-asr-0.6b/
   ```

   To use another location, change `base` near the top of `main.swift`.

4. Create a code signing certificate in Keychain Access (Certificate Assistant > Create a Certificate > Code Signing) and trust it for code signing. Then find its 40-character ID:

   ```bash
   security find-identity -v -p codesigning
   ```

5. Replace the `identity` value in the `build` script with your ID, then run:

   ```bash
   ./build
   ```

6. Move `build-output/Hush Type.app` to `~/Applications` and open it. Allow Microphone and Accessibility when asked.

After the first install, `./build install` updates the app in place.

</details>

## Good to know

- Hush Type takes over the Fn key while it's running. Quitting from the menu sets Fn back to Apple Dictation.
- Some apps don't let other apps read or edit their text fields. Voice edits and learning may not work there.
- Speech models make mistakes. Check names and numbers before you send anything.

## Built with

- [Qwen3-ASR 0.6B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) for speech recognition (Apache 2.0)
- [llama.cpp](https://github.com/ggml-org/llama.cpp) to run the model locally (MIT)
- Swift, SwiftUI and Apple's Foundation Models framework

Hush Type is an independent project and isn't affiliated with Apple or Qwen.

Created by Craig Talbot with help from AI coding tools. Version history and maintenance notes are in [docs/MAINTAINING.md](docs/MAINTAINING.md).

## License

[MIT](LICENSE). The speech model and engine have their own licenses, listed above.
