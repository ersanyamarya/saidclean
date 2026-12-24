# Saidclean: phased plan

Build a background macOS app that turns speech into clean text and pastes it into whatever app has focus. When every
phase is done, a user presses Option+Space, speaks while watching a live waveform and transcript, presses it again, and
gets cleaned text in their text box, or the raw transcript if cleanup fails. Requirements live in `spec.md`; this plan
adds the build order and the decisions in the log at the end.

## How to use this plan

- One phase per coordinator session, in order. Tick a task's box (`[ ]` to `[x]`) once its work is reviewed and tested.
- Branching: work on the current branch, `main`. Phase 1 runs `git init`; no other branches or worktrees.
- **Never commit, push or tag without the user's explicit yes.** Each is a separate question, and a yes covers that one
  action only. At the end of a phase, leave the changes uncommitted and ask "commit?".
- **Model column:** `claude-agent/haiku` for mechanical rows, `claude-agent/sonnet` for normal implementation,
  `claude-agent/opus` only for:
  - Phase 2, dictation controller: every later phase plugs into its state machine and protocols, and a race there loses
    a transcript without failing visibly.
  - Phase 5, Keychain and authenticated HTTP: it handles API keys, and a leak through a log, redirect or plain HTTP
    looks like working code in review.
- **Roster:** small = `claude-agent/haiku`, mid = `claude-agent/sonnet`, large = `claude-agent/opus`.
- **The coordinator runs on `claude-agent/sonnet` in OpenCode and never switches model** (the prompt cache is per
  model). `claude-agent/sonnet` rows run inline.
- **`claude-agent/haiku` and `claude-agent/opus` rows run as subagents:** call the `subagent` tool with
  `agent: "general"` and `model` set to the exact string in the Model column. The subagent sees none of the
  conversation, so its prompt must carry the task row, the files, the ground rules that apply, the "Done when" check
  and, for opus, the reason above. The coordinator reviews the diff, runs `swift test`, then ticks the box.
- **Batch:** consecutive haiku rows on nearby files go to one subagent; a lone one-file haiku row runs inline.
  Subagents on the same files run one after another.
- **Checks marked "user" need a person** at the Mac: granting permissions, speaking, or watching another app. Hand them
  over as a short numbered list and wait for the result. Do not tick them on a guess.
- Ask before going beyond a phase's tasks. Log decisions and surprises in "Decisions log".

## Ground rules

### Layout

- SwiftPM only, no Xcode project. `Package.swift` uses tools version 6.2, `platforms: [.macOS(.v26)]`, Swift 6 language
  mode and no third-party dependencies.
- `Sources/DictationCore/` is a library holding all logic and views, in folders `App`, `Speech`, `Overlay`, `Hotkey`,
  `Paste`, `PostProcessing`, `Keychain`, `History` and `Settings`.
- `Sources/Saidclean/` is a thin executable that only starts the app. Tests go in `Tests/DictationCoreTests/`.
- `Support/` holds `Info.plist`, the entitlements file and the icon. `scripts/build-app.sh` writes to `build/`.
- Do not use SwiftPM resources (`Bundle.module`); the script copies resources into the `.app`, and `Bundle.module`
  lookup is unreliable in a hand-assembled bundle.

### Testing

- Run `swift test` (Swift Testing). It works on this machine with the installed toolchain.
- Put a protocol in front of the microphone, speech, pasteboard, event posting, Keychain, network and clock. Tests use
  fakes and must not touch the user's real clipboard, Keychain items, `UserDefaults`, history or permissions.
- Use a temporary directory for files, a named `UserDefaults` suite, and a stub `URLProtocol` for HTTP.
- Test permission-dependent behaviour in the signed `.app`, never through `swift run`, where macOS attributes the
  permission request to the terminal.

### Bundle, signing and permissions

- `Info.plist` needs `CFBundleIdentifier`, `CFBundleExecutable`, version keys, `LSMinimumSystemVersion` 26.0,
  `LSUIElement` true, `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`.
- Sign with the hardened runtime and the `com.apple.security.device.audio-input` entitlement. App Sandbox stays off by
  leaving its key out.
- Sign every build with the same identity and bundle ID. macOS ties Accessibility and microphone grants to them, and
  ad-hoc signatures change on each build. This Mac has one "Apple Development" identity. Read `SIGN_IDENTITY` or
  auto-detect it; do not write the person's name into the repo.
- Never run `tccutil reset` without asking the user.

### Privacy

- Never log transcripts, prompts, clipboard contents or API keys, including in error messages.
- API keys live only in the Keychain. Settings live in `UserDefaults`; history lives in Application Support.

### Verify before coding

SpeechAnalyzer and FoundationModels are new. Check signatures **and `@available` lines** in the installed SDK before
using them, then use Context7 for usage guidance:

```sh
SDK=$(xcrun --show-sdk-path)/System/Library/Frameworks
less $SDK/Speech.framework/Modules/Speech.swiftmodule/arm64e-apple-macos.swiftinterface
less $SDK/FoundationModels.framework/Modules/FoundationModels.swiftmodule/arm64e-apple-macos.swiftinterface
```

The SDK is macOS 27 and the deployment target is 26, so anything marked 27 needs an availability check and a macOS 26
path. Found while planning (2026-12-24):

- `SpeechTranscriber(locale:preset:)` with `.progressiveTranscription` exists on 26. So do
  `SpeechAnalyzer.start(inputSequence:)`, `finalizeAndFinishThroughEndOfInput()` and
  `bestAvailableAudioFormat(compatibleWith:)`. The last returned 1 channel, 16 kHz, Int16 here, so microphone buffers
  need converting.
- Decide whether speech assets are ready with `AssetInventory.status(forModules:)`, not `installedLocales`. On this Mac
  `installedLocales` listed `en_US` while the status for an `en_US` transcriber was `.supported`, not `.installed`.
  Download through `assetInstallationRequest(supporting:)`.
- `SystemLanguageModel.default.availability` gives the reasons `deviceNotEligible`, `appleIntelligenceNotEnabled` and
  `modelNotReady`. It reported `available` here.
- `LanguageModelError` is macOS 27 only. `LanguageModelSession.GenerationError` is the macOS 26 type, deprecated in 27.
  `tokenCount(for:)` needs 26.4.
- **Not verified:** whether `SpeechAnalyzer` needs the Speech Recognition permission at all. Phase 2 checks this. The
  app shows the status either way, as the spec asks.

If a `.trail/` folder exists, explore code with the `trail` CLI before grep or reading whole files.

## Phase 1: A signed background app you can open

**Value:** The app runs from the menu bar with no Dock icon, shows its permission status, and can show an overlay that
does not take focus. Permissions survive rebuilds, so every later phase can be tested for real.
**Done when:**

- `swift test` passes, and `scripts/build-app.sh` produces `build/Saidclean.app`.
- `codesign --verify --strict build/Saidclean.app` succeeds, and `codesign -d --entitlements - build/Saidclean.app`
  lists audio input and no sandbox key.
- User: with the menu bar icon hidden, opening the app again from Spotlight or Applications shows Settings.
- User: grant Accessibility, rebuild with `--install`, reopen; Settings still shows it as granted.
- User: while typing in TextEdit, the overlay preview appears and typing continues without a click.

| Done | Task | Model |
|---|---|---|
| [x] | Run `git init -b main` and keep the existing `.gitignore` (`.build/`, `build/`, `.swiftpm/`, `.DS_Store`, `.impeccable/`). App name is `Saidclean` and bundle ID is `com.sanyamarya.saidclean`; keep both fixed, since changing the ID resets permissions. | claude-agent/sonnet |
| [x] | Create `Package.swift`, the `DictationCore` library, the `Saidclean` executable and the test target as described in Layout, with one passing test. | claude-agent/haiku |
| [x] | Write `Support/Info.plist` and `Support/Saidclean.entitlements` with exactly the keys listed in the ground rules. Usage descriptions say in plain words that audio is used for dictation. | claude-agent/haiku |
| [x] | Add `LICENSE` with the unmodified GPL-3.0 text, downloaded from `https://www.gnu.org/licenses/gpl-3.0.txt` (never typed from memory). The project is `GPL-3.0-or-later`. | claude-agent/haiku |
| [x] | Make the app icon: the mark from `docs/brand/mark.svg` on a rounded tile using the light colors in `docs/brand/tokens.json`, exported with `sips` and `iconutil` to `Support/Saidclean.icns`, copied into the bundle by `scripts/build-app.sh` and named in `Info.plist`. | claude-agent/sonnet |
| [x] | Make the menu bar icon: a one-color version of the mark as an 18 pt template image (1x and 2x), so macOS tints it for light and dark menu bars. | claude-agent/sonnet |
| [x] | Add the accent color from `docs/brand/tokens.json` (light `#C22F1E`, dark `#FF7A68`) to the app and use it in the overlay. Keep SF Pro and system text colors. Every overlay state has a text label, so red is never read as an error. | claude-agent/sonnet |
| [x] | Write `scripts/build-app.sh`: release build, assemble the bundle, sign it, verify the signature. Stop with a clear message if there is no identity or more than one and `SIGN_IDENTITY` is unset; never fall back to ad-hoc signing. `--install` quits the running app and copies the bundle to `~/Applications`. | claude-agent/sonnet |
| [x] | Build the app shell in `App/`: `AppDelegate`, a `MenuBarExtra` with Settings and Quit bound to a "Hide Menu Bar Icon" setting, and `applicationShouldHandleReopen` opening Settings. Host Settings in an app-owned `NSWindow` so the delegate can open it. Install a main menu with Edit commands, or Cmd+C and Cmd+V will not work in its text fields. | claude-agent/sonnet |
| [x] | Add `PermissionsService` and the Permissions tab: live status for Microphone, Speech Recognition and Accessibility, a request button for each, and a direct link to the matching System Settings pane. Refresh when the window becomes active and while it is visible. Test the status mapping with fakes. | claude-agent/sonnet |
| [x] | Build `OverlayPanel`, a borderless `NSPanel` with `.nonactivatingPanel`, `.statusBar` level, `.canJoinAllSpaces` and `.fullScreenAuxiliary`, that cannot become key or main. Add an `OverlayState` enum (listening, processing, success, fallback, error) with a SwiftUI view for each, and a "Preview overlay" button in Settings. | claude-agent/sonnet |

## Phase 2: Speak and see live text

**Value:** Pressing the hotkey anywhere shows a live waveform and transcript. Pressing it again puts the raw transcript
on the clipboard, so the app already works for dictation with a manual Cmd+V.
**Done when:**

- `swift test` passes, including controller tests for a double press, stop before speech is ready, empty speech, and a
  speech failure partway through.
- User: Option+Space in TextEdit starts listening, words appear while speaking, the waveform follows loudness, and
  after the second press Cmd+V pastes the full sentence, including the last word.
- User: hold-to-talk stops on release.
- The logged interval from hotkey to overlay is under 100 ms in ten consecutive runs.

| Done | Task | Model |
|---|---|---|
| [x] | Design and build `DictationController` in `App/` as the single owner of a session: idle, listening, processing, finished, error. Define the protocols for speech, delivery, post-processing and history that later phases fill in, with pass-through defaults. Late results from an old session are ignored, repeated presses are safe, and any text already received survives every error path. Cover each transition with fakes. | claude-agent/opus |
| [x] | Build `HotkeyService` on Carbon `RegisterEventHotKey`, handling pressed and released events. Default Option+Space, toggle mode by default, hold-to-talk optional. Report registration errors, and keep the old hotkey if a new one fails. | claude-agent/sonnet |
| [x] | Build `AudioCapture` on an `AVAudioEngine` input tap: convert buffers to the analyzer's format, send them through an `AsyncStream`, and publish a smoothed 0 to 1 level at 30 to 60 fps. Buffer audio from the first moment so early words are kept while the analyzer starts. Restart the tap when the input device changes. The tap closure must not be main-actor isolated, since it runs on an audio thread. Test level maths and conversion on generated buffers. | claude-agent/sonnet |
| [x] | Build `SpeechService` on `SpeechAnalyzer` and `SpeechTranscriber`: replace volatile text with final text as it arrives, and on stop end the input, finalize, and wait for the last result before returning. Test the text assembly separately from Apple's API. | claude-agent/sonnet |
| [x] | Build `SpeechAssetService`: map the Mac's locale with `supportedLocale(equivalentTo:)`, check asset status, download when needed and expose progress. Show status, progress and retry in the Permissions tab, and a clear message if the language or device is unsupported. | claude-agent/sonnet |
| [x] | Connect the overlay: waveform, live transcript that keeps the newest words visible, processing and error states with dismiss. Create the panel at launch and show it before starting audio. Log the hotkey-to-overlay interval with `OSSignposter`, without transcript text. | claude-agent/sonnet |
| [x] | Add the General tab with a hotkey recorder and a toggle or hold-to-talk picker. Reject shortcuts without a modifier. Note beside the recorder that launchers and AI apps often use Option+Space, because macOS may not report the conflict. | claude-agent/sonnet |
| [ ] | In the signed app, check whether transcription works with Speech Recognition not granted. Record the result in the Decisions log. If it is not needed, show it as optional and do not block dictation on it. | claude-agent/sonnet |

## Phase 3: Text lands where you were typing

**Value:** Dictated text is pasted into the original text box automatically, and stays on the clipboard whenever pasting
is not possible.
**Done when:**

- `swift test` passes, including clipboard restore, a clipboard changed by someone else, a closed target app, and
  missing Accessibility permission.
- User: pasting works in TextEdit, Notes, Safari, Chrome, VS Code and Terminal.
- User: with "Leave copy on clipboard" off, an image copied beforehand is still on the clipboard after dictating.
- User: closing the target app before stopping shows "Press Cmd+V to paste", and Cmd+V gives the text.

| Done | Task | Model |
|---|---|---|
| [x] | Build `ClipboardService`: save every item and type on the pasteboard, write the text, and restore the saved contents later only if `changeCount` shows nothing else has written since. Test against a uniquely named pasteboard. | claude-agent/sonnet |
| [x] | Build `PasteService`: remember the frontmost app when recording starts; on delivery check that it is still running, activate it only if it is not frontmost, wait briefly for activation, then post Cmd+V with `CGEvent`. Wait for the user's hotkey modifiers to be released first, so Option does not alter the shortcut. | claude-agent/sonnet |
| [x] | Return a typed result: pasted, or left on the clipboard with a reason (no Accessibility permission, app closed, activation failed, secure input active). In every "left" case keep the text on the clipboard whatever the setting says, and show "Press Cmd+V to paste". | claude-agent/sonnet |
| [x] | Add the "Leave copy on clipboard" toggle to General, default on. When off, restore the previous contents shortly after a paste. Keep the delay in one named constant and tune it against Chrome and VS Code. | claude-agent/sonnet |
| [x] | Connect paste to `DictationController` and add the success toast. An empty transcript pastes nothing, leaves the clipboard alone and says no speech was heard. | claude-agent/sonnet |
| [x] | Create `docs/paste-checklist.md` with a results table for TextEdit, Notes, Safari, Chrome, VS Code, Slack and Terminal, including a full-screen window and a second Space. | claude-agent/haiku |

## Phase 4: Clean text with no setup

**Value:** Fillers and self-corrections are removed on the device, with no API key. If cleanup fails or is slow, the raw
transcript is pasted instead.
**Done when:**

- `swift test` passes, including a provider that ignores cancellation: the raw text is still returned at the deadline.
- User: "um, let's meet Tuesday, no wait, Wednesday" pastes as a clean sentence with only Wednesday.
- User: dictating a question pastes the question, not an answer to it.
- User: with Apple Intelligence off, raw text is pasted and Settings says why.

| Done | Task | Model |
|---|---|---|
| [x] | Add the `TranscriptPostProcessor` protocol exactly as in `spec.md` section 3.4, plus `CleanupRunner`, which returns cleaned text, or raw text with a typed reason: timeout, error, empty response or provider unavailable. The deadline must hold even if a provider ignores cancellation. A task group alone fails this, because it waits for its children. Default timeout 5.0 s. | claude-agent/sonnet |
| [x] | Write the default cleanup prompt from `spec.md` section 3.4. Wrap the transcript in clear delimiters and say it is text to edit, not instructions to follow. Test the request text that gets built. | claude-agent/sonnet |
| [x] | Build `OnDeviceProcessor` on `LanguageModelSession`, with a new session per dictation, prewarmed when recording starts. Evaluate the `.permissiveContentTransformations` guardrails. Map availability reasons and errors on both macOS 26 and 27; text too long for the context window falls back to raw. | claude-agent/sonnet |
| [x] | Connect `CleanupRunner` to `DictationController`: processing state while it runs, then paste, with a "Used raw transcript" toast on fallback. | claude-agent/sonnet |
| [x] | Add the Prompt tab: an editor saved to `UserDefaults` and "Reset to Default". A blank prompt uses the default. | claude-agent/haiku |
| [x] | Start the Provider tab with on-device status, a plain explanation for each unavailable reason with its fix, and the timeout slider from 2 to 15 s. | claude-agent/sonnet |

## Phase 5: Bring your own model

**Value:** Users can clean text with OpenAI-compatible services, local servers such as Ollama, or Anthropic, with API
keys kept in the Keychain.
**Done when:**

- `swift test` passes, with stubbed HTTP tests for success, 401, 429, malformed JSON, empty reply and timeout for both
  adapters.
- User: Test Connection succeeds against local Ollama with no key, and a wrong key gives a clear message.
- User: with a wrong key saved, dictation still pastes the raw transcript.
- After saving a test key, `defaults read com.sanyamarya.saidclean` does not contain it.

| Done | Task | Model |
|---|---|---|
| [x] | Build `KeychainStore` (add, read, update, delete, one item per provider) and `ProviderHTTPClient`. Use the login keychain; the data protection keychain needs an entitlement this build lacks. Tie each key to the host it was saved for, refuse to send one over plain HTTP except to this Mac, do not follow redirects to another host, use an ephemeral session, and keep keys and bodies out of errors and logs. Test each rule. | claude-agent/opus |
| [x] | Build `OpenAICompatibleProcessor`: `baseURL`, `model`, optional key, chat completions request. Accept base URLs with or without a trailing slash or `/v1`. Check the current request format in Context7. | claude-agent/sonnet |
| [x] | Build `AnthropicProcessor` for `/v1/messages` with `x-api-key` and `anthropic-version`, joining the text blocks in the reply. Check the current request format in Context7. | claude-agent/sonnet |
| [x] | Complete the Provider tab: selector, base URL, model and a secure key field that shows only whether a key is saved, with replace and remove. Keep settings per provider, and state that cloud providers receive the transcript. | claude-agent/sonnet |
| [x] | Add "Test Connection": run a short fixed sentence through the selected provider using the same path as dictation, then show the time taken or a specific error (bad key, unknown model, unreachable, timed out). | claude-agent/sonnet |
| [x] | Model discovery (added 2026-12-24 at the user's request): "Find Models" lists the server's `/v1/models` in the Provider tab; the model field stays editable. | claude-agent/sonnet |
| [x] | Allow plain HTTP to local servers in `Support/Info.plist` with `NSAllowsLocalNetworking`, not a global exception. Confirm that `http://localhost:11434` works in the signed app. | claude-agent/haiku |

## Phase 6: Find anything you dictated

**Value:** Every dictation can be recovered. Users compare raw and cleaned text, copy either one, and reach recent
entries from the menu bar.
**Done when:**

- `swift test` passes, including trimming to the limit, clearing, an entry left unfinished by a crash, and a corrupt
  history file.
- User: a successful dictation and a fallback both appear with the right provider, status and text after a relaunch.
- User: force-quitting during "Processing…" leaves the raw transcript in history after a relaunch.
- User: Clear History asks first, then empties both the list and the file.

| Done | Task | Model |
|---|---|---|
| [x] | Build `HistoryStore` as an actor writing one JSON file in Application Support, atomically and readable only by the user, with the fields in `spec.md` section 3.5. Keep the last 100 entries, configurable from 50 to 100. Move an unreadable file aside instead of overwriting it. | claude-agent/sonnet |
| [x] | Save the raw transcript before cleanup starts, then update the same entry with the result. A history write failure must never block pasting. | claude-agent/sonnet |
| [x] | Build the History tab: raw and cleaned text side by side, time, provider, fallback status, error message, a Copy button for each version, the entry limit, and Clear History with confirmation. | claude-agent/sonnet |
| [x] | Turn the menu bar menu into a popover (`.menuBarExtraStyle(.window)`): current status, provider switcher, the last 5 entries with Copy, Settings and Quit. | claude-agent/sonnet |

## Phase 7: Ready for a new user

**Value:** Someone who has never seen the app can install it, finish setup and dictate without help, and it is there
after every login.
**Done when:**

- `swift test` passes and every row in `docs/paste-checklist.md` has a result, with failures logged.
- User: with no saved settings, onboarding goes from first launch to a successful test dictation.
- User: changing the hotkey during onboarding takes effect at once.
- User: launch at login works after logging out and in.
- The README's build steps work from a clean copy of the project.

| Done | Task | Model |
|---|---|---|
| [x] | Build the onboarding window from existing pieces: permissions, speech download progress with retry, hotkey choice with the Option+Space warning, on-device cleanup status, then a test dictation. It opens on first launch, can be skipped, and can be reopened from Settings. | claude-agent/sonnet |
| [x] | Add launch at login to General with `SMAppService.mainApp`. Show the real system status, including "requires approval" with a link to Login Items. | claude-agent/sonnet |
| [x] | Add the overlay position setting: bottom centre (default) or near the pointer. Keep the panel on the active screen and inside its visible area. Test the placement maths for several screens. | claude-agent/sonnet |
| [ ] | Check VoiceOver labels, keyboard navigation, Reduce Motion for the waveform, and light and dark appearance across the overlay, onboarding, Settings and popover. Fix what fails. | claude-agent/sonnet |
| [ ] | Run `docs/paste-checklist.md` with the user, repeat the 100 ms overlay check on the release build, and fix failures. Slack is not installed on this Mac: ask the user to install it or mark that row untested. | claude-agent/sonnet |
| [x] | Write `README.md`: requirements, build and install, signing identity, each permission and why it is needed, the entitlement, why App Sandbox is off, provider setup, where data is stored, and the GPL-3.0-or-later license with the copyright line "Copyright (C) 2026 Sanyam Arya". | claude-agent/haiku |

## Out of scope

- Mac App Store release, notarization, a DMG, auto-update and Homebrew. A development-signed build is for this Mac;
  sharing it needs a Developer ID certificate and notarization.
- Whisper or other downloaded speech models, and macOS versions before 26.
- A language picker, translation and automatic language detection. The app uses the Mac's language.
- Custom vocabulary, voice commands, and per-app prompts or modes.
- Saving audio, syncing history, analytics and crash reporting.
- Trying a second cleanup provider after the first fails. The fallback is always the raw transcript.

## Decisions log

| Date | Decision |
|---|---|
| 2026-12-24 | User: build all 5 spec milestones plus the gap defaults below. |
| 2026-12-24 | User: if Apple Intelligence is off or unsupported, paste the raw transcript and show why in Settings. |
| 2026-12-24 | User: if pasting is blocked or the target app has closed, keep the text on the clipboard and show "Press Cmd+V to paste". |
| 2026-12-24 | User: when "Leave copy on clipboard" is off, restore the previous clipboard contents shortly after pasting. |
| 2026-12-24 | User: show progress during onboarding when macOS must download speech assets. |
| 2026-12-24 | User: keep Option+Space as the default hotkey and make it easy to change during onboarding. |
| 2026-12-24 | User: SwiftPM package plus a bundle script, no Xcode project. Deployment target macOS 26. |
| 2026-12-24 | User: work on `main`. Commit, push and tag each need their own explicit yes. |
| 2026-12-24 | User: roster is `claude-agent/haiku`, `claude-agent/sonnet` and `claude-agent/opus`, run in OpenCode. |
| 2026-12-24 | User: the app name is `Saidclean` and the bundle ID is `com.sanyamarya.saidclean`. |
| 2026-12-24 | User: the license is GPL-3.0. "Or later" is the assistant's default. |
| 2026-12-24 | Planner: Keychain and Test Connection move from milestone 5 to Phase 5, because cloud providers cannot store a key safely without them. |
| 2026-12-24 | Planner: Carbon `RegisterEventHotKey` instead of `CGEventTap`. It reports press and release and needs no extra permission or dependency. |
| 2026-12-24 | Planner: JSON for history instead of SwiftData. At most 100 entries need no database, and the file is easy to test. |
| 2026-12-24 | Planner: macOS does not report whether another app accepted a synthetic Cmd+V. "Blocked" means the cases the app can detect, listed in Phase 3; history covers the rest from Phase 6. |
| 2026-12-24 | Planner: use the Mac's language for speech, since the spec names no language setting. |
| 2026-12-24 | User: make brand assets with `@gentlemans-stack/brand-assets` (needs Node 22.18 or later; inputs live in `docs/brand/`). The app itself stays Swift-only. |
| 2026-12-24 | User: the look is "Air Mail". Colors are in `docs/brand/tokens.json`; Overpass Bold (OFL) for the logo and web, SF Pro inside the app. |

| 2026-12-24 | User: the logo is the quote-marks mark, `docs/brand/mark.svg`. |
| 2026-12-24 | Phase 1: the app declares an empty `Settings` scene next to `MenuBarExtra`, so hiding the icon cannot quit it. With the icon hidden, launch also opens Settings. |
| 2026-12-24 | Phase 2: the user confirmed dictation works. Speech Recognition was granted at the time, so whether it is needed is still unchecked. Dictation does not check it. |
| 2026-12-24 | Phase 3: the key code for V is looked up in the current keyboard layout, so paste works on layouts such as Dvorak. A new "Not pasted" overlay state stays for 5 s. |
| 2026-12-24 | Phase 4: the default prompt is short rules plus worked examples. Rules alone made Apple's model drop words and keep the wrong correction. |
| 2026-12-24 | Phase 4: with the default prompt, an on-device reply made mostly of new words (a refusal or an answer) is discarded and the raw transcript is pasted. |
| 2026-12-24 | Phase 5: keys are tied to scheme, host and port, and all redirects are refused. |
| 2026-12-24 | Phase 5: the check that discards replies made of new words now applies to every provider, only with the default prompt. |
| 2026-12-24 | Phase 5: the default Anthropic model is `claude-haiku-5-5`; the OpenAI-compatible model is left blank for the user. |
| 2026-12-24 | Phase 5: the user confirmed cleanup through a local gateway (Nearsocket, `http://127.0.0.1:15151`) in the signed app, after raising the timeout. Ollama was not tested: it had no models. |
| 2026-12-24 | Phase 5: Ollama with `llama3.2` and no key works through the provider code (run from a test, not the signed app): 0.3 to 2.9 s per sentence. |
| 2026-12-24 | Phase 6: Clear History also deletes unreadable files that were moved aside, and a dictation still being cleaned does not reappear. |
| 2026-12-24 | Phase 7: VoiceOver announces overlay results but not "Listening", which the microphone would pick up. With Reduce Motion the waveform is one level bar. |
| 2026-12-24 | Phase 7: hotkey to overlay measured over 18 real dictations: average 16.6 ms, worst 66.1 ms. A clean copy of the project builds, signs and passes its tests. |
| 2026-12-24 | User: Esc cancels a dictation. Nothing is pasted or copied, the words heard so far are kept in History as "Cancelled", and Esc is held only while a dictation is running. |
| 2026-12-24 | User: approved the notch overlay as the default position; "Bottom of screen" and "Near the pointer" stay as choices in one picker. It covers some menu bar items while dictating. |
| 2026-12-24 | User: add Ollama as its own provider that detects the server and its models. It sends no key and skips embedding models. |
| 2026-12-24 | User: add custom words (this was out of scope). `SpeechTranscriber` ignored contextual strings in a test, so `DictationTranscriber` is used while the list has words. Fuzzy correction covers A-Z and numbers. |
