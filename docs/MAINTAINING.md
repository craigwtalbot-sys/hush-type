# Maintaining Hush Type

Hush Type is a standalone menu bar app. Tap Fn to start and stop, or hold Fn while speaking. Esc cancels. The waveform menu opens the dashboard, copies your last dictation or opens History. History holds ten recent dictations and a Clear History action. Recovery appears only for failed recordings.

## Build on this Mac

Use the primary source directory in ~/development/Hush Type. Run `./build` to verify a signed build or `./build install` to install an update between dictations. Keep the existing app identifier and the same Keychain identity. The installer checks both signatures before replacing the app and keeps the last build in build-output/previous.zip.

The certificate named Qwen Dictation Local Signing is trusted for code signing in the current user's login Keychain. Its private key was imported as non-exportable. Signing.cer is the public certificate only. Keep the identity in that Keychain. The certificate expires December 28, 2036 UTC. A new key, a different Mac, or a reset of macOS privacy permissions may require a fresh approval. Keychain may independently ask for permission to sign.

## Local dependencies

The login agent at ~/Library/LaunchAgents/local.craigtalbot.QwenDictation.plist opens ~/Applications/Hush Type.app. The app runs /opt/homebrew/bin/llama-server with the two Qwen GGUF files in ~/Library/Application Support/app.enjoy.desktop/dictation-models/qwen3-asr-0.6b/. ChatGPT and Enjoy can stay closed. Leave the model files in place.

History stays under ~/Library/Application Support/local.craigtalbot.QwenDictation. The status file in ~/Library/Caches/local.craigtalbot.QwenDictation reports the last state. No history or signing secrets are included in this source archive.

## Version 1.1

Dashboard Overview shows the all-time, today and dictation totals. The initial count includes the saved history available at upgrade. Totals count recognized words even if a paste fails. Clearing recent transcripts leaves only the separate aggregate counters and dates. Previously evicted transcripts cannot be counted.

Breaks on pauses defaults to a blank line after about three seconds of quiet within one recording. Choose a single line, a different delay, or Off in Preferences. Local audio segments are transcribed separately, and the whole recording is retried if a segment fails. Background noise can affect pause recognition.

During a paste the app checks text immediately before the cursor, when supported. It prepends a space to a new dictation if needed. It keeps the history copy independent of that leading space. Apps that hide cursor information may require manual adjustment. Empty results dismiss quietly.

## Version 1.2

Personal spelling rules live in ~/Library/Application Support/local.craigtalbot.QwenDictation/Dictionary.txt. Use Edit Personal Dictionary and save the plain text. The first form on each line is preferred. Separate variants with |. No dictionary or transcript data is included in this source zip.

Smart Corrections uses local patterns for explicit corrections of days, months, numbers, colors, listed names and terms. A spoken restart with “scratch that” can discard a sentence in the same utterance. It does not edit older messages. Disable this option in Preferences when quoting such phrases.

Sentence endings defaults to Continue unfinished thoughts. Typical trailing connectors and unfinished phrases lose the final period. In the same field, Hush Type tries to continue in lowercase within three minutes if the cursor still follows that fragment. An alternate mode leaves all final periods off. Breaks on pauses now defaults to three seconds. A line ending in a detected unfinished thought is joined across a break.

Word count estimates net time saved since this update as timed words divided by the selected typing speed, less time from Fn press through local transcription. Negative totals display zero. The initial baseline is 40 words per minute. The estimate omits typing edits and includes recognized text even if paste fails. Previous counts remain but older sessions have no recorded duration and are excluded from the estimate.

## Versions 1.3 and 1.4

Learn from Corrections is enabled by default. For up to two minutes after a verified paste, Hush Type checks the inserted range in the same focused, nonsecure field. After about three seconds of stable text it compares spelling and nearby words. A likely correction is added to Dictionary.txt with a comment. It also applies to alternate spellings. Use Undo Last Learned Correction to remove the latest learned entry, or Edit Personal Dictionary to review any of them. Disable Learn from Corrections to stop observing changes. Learning stops on another dictation, a change of app or field, an unrelated rewrite, or moving outside the insertion. Editors that hide the selection, character count or exact text range may prevent learning. Corrections are local dictionary rules, not model training. Manually typed text outside that range is not saved as training data.

The recording indicator uses untinted clear glass at 12% opacity under a separate waveform in the macOS label color. Recovery buttons and errors keep a stronger backdrop for readability.

## Version 1.5

Start sound plays once after the microphone starts recording. Tink is the default at 30% of playback volume. Select Pop, Glass, or Off in Preferences. Choosing a sound previews it when idle. The app uses built-in macOS sounds and leaves system volume unchanged.

## Version 1.6

The recording pill and copy button share a clear backdrop at 22% opacity with a fine contrasting rim. The waveform is unchanged. Soft finish sound plays the built-in Pop sound at 15% volume after the microphone stops. It has an independent toggle. Esc cancellation remains silent.

## Version 1.7

A rounded macOS background blur layer softens text behind the recording and copy controls. The waveform, outline and copy icon remain sharp.

## Version 2.0

Choose Open Dashboard from the waveform menu for the monochrome dashboard. Overview shows the last seven days, spoken words per minute, all-time words and estimated time saved. Activity before this version is limited to available history and previously tracked counters. Speed measures words over elapsed recording time, including pauses. Estimates use your selected typing speed.

Automatic local polish is on by default under Preferences → Writing and requires Instant cleanup. When pause breaks are enabled, a preview can start after about 1.35 seconds of quiet following at least two seconds of recording. Paragraph timing remains independent. A confirmed sentence prefix can use a ready edit. An instant local rule trims clusters of hesitation and false starts before a clear restart, even without a pause. Only validated edits ready at the end of recognition are used. Unfinished thoughts, numbers and many technical strings are skipped. No AI task is awaited before paste. For short or continuous dictations, expect the regular instant cleanup. Background suggestions for eligible lines are copy-only and saved with the entry until History is cleared or the entry ages out of the last ten. Starting another recording cancels pending History work. Manual Polish remains available for a less constrained review.

Instant cleanup uses local text rules for filler phrases, false starts and corrections. In History, Polish sends a selected transcript to Apple's built-in on-device language model for a separate preview. Check the result before copying it. It never replaces text in the destination automatically. No cloud fallback is configured. Hush Type uses the local Qwen model over a Unix socket. The clipboard is marked for this Mac. Apps you paste into can still sync or transmit the resulting text independently.

Automatic formatting uses the frontmost app and, for supported browsers, its window title. Choose a profile manually when a site cannot be identified. Developer mode preserves technical spans, Slack removes the final period from short messages, Email separates greetings and sign-offs, Documents adds sentence punctuation and HubSpot separates labeled notes. Settings also control sensitivity, visual feedback, sounds, cleanup, learning and pause timing.

Speak “new paragraph” or “new line” while dictating. Start a list with “make this a bullet list” followed by items. To act on the last verified paste, dictate “scratch that”, “undo last dictation”, “capitalize that” or “make that a bullet list” by itself. Keep the cursor directly after the original text. Editors must support direct accessibility edits. Unsupported or changed fields are left alone. “Copy that” copies the latest transcript. Turn voice commands off to dictate literal commands.

Recording starts on demand. The app creates the recorder ahead of time and keeps Qwen running. During recordings with pauses it processes completed audio segments in the background. Only identical audio chunks are reused. A short utterance with no internal pause runs as one recognition pass after release. No live partial text is inserted.

Audio awaiting recognition is held in the private Hush Type cache. Successfully saved dictations release their audio. A failed recording can be retried and copied from Recover audio or History. A retry never inserts into a different app automatically. Discard failed recordings in Preferences. The cache is checked for files older than 24 hours at startup and periodically while running. A Mac asleep or an app that is closed cannot perform the expiry check until it runs again. As with any cache, interrupted recordings and files removed by the OS may not be recoverable.

The build compiles main.swift, Dashboard.swift, Engine.swift and Speech.swift and bundles Hush.icns. Icon.swift is the separate source for the icon.


## History comparisons in 2.3

History stores the original Qwen transcript before filler removal alongside the final formatted text, the AI draft when used, and any subsequent copy-only suggestion. The transcript reflects what Qwen recognized. The model can omit words. Earlier versions saved only final text. The timing label indicates whether a transcription or AI attempt began during recording. AI edit used means an accepted change entered the formatting pipeline. A later AI review never edits the destination. Clearing History removes saved versions together. Successful recordings are still deleted after saving.
