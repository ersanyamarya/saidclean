# Saidclean

![Saidclean](docs/brand/lockup.svg)

Saidclean is a macOS menu bar app for dictation. Press a hotkey, speak, press it again, and the cleaned text is pasted
where your cursor was. Fillers and self-corrections are removed. If cleanup fails or times out, the raw transcript is
pasted instead.

- Speech is transcribed with Apple's Speech framework (`SpeechAnalyzer`). No Whisper or other model is downloaded by the app.
- Cleanup uses Apple's on-device model by default. You can switch to an OpenAI-compatible server (including Ollama) or Anthropic.
- Every dictation is saved to a local history with the raw and cleaned text.

## Requirements

- macOS 26 or later. The app has no Dock icon (`LSUIElement`).
- Xcode with the Swift 6.2 toolchain (`Package.swift` uses `swift-tools-version: 6.2`).
- An "Apple Development" code-signing identity in your keychain. Ad-hoc signing is not supported.
- Apple Intelligence turned on, if you want the default on-device cleanup. Without it, the raw transcript is pasted and Settings says why.

## Build and install

Run these from the project root:

```sh
scripts/build-app.sh            # builds, assembles and signs build/Saidclean.app
scripts/build-app.sh --install  # also quits the running app and copies it to ~/Applications/Saidclean.app
```

Run the tests with `swift test`.

To regenerate the app icon and menu bar icon in `Support/` after changing the mark or colors in `docs/brand/`, run
`scripts/icons/make-icons.sh`. It uses `sips`, `iconutil` and `plutil`.

## Signing identity

The build script signs every build with one "Apple Development" identity. The bundle ID stays `com.sanyamarya.saidclean`.
Signing with the same identity every time keeps your permission grants.

- If the keychain has exactly one "Apple Development" identity, the script uses it.
- If it has more than one, or none, the script stops. Pick one and set it:

  ```sh
  security find-identity -v -p codesigning
  SIGN_IDENTITY="<name or SHA-1 hash>" scripts/build-app.sh --install
  ```

- `SIGN_IDENTITY=-` (ad-hoc) is refused.

## First run

1. Open Saidclean from `~/Applications` or Spotlight.
2. Onboarding opens on first launch. It covers permissions, speech model download (with progress and retry), the
   hotkey, cleanup status, and a test dictation. You can skip it and reopen it from Settings.
3. Hide the menu bar icon from General if you want. Opening the app again from Spotlight or Applications then opens Settings.

Default hotkey: Option+Space. Toggle mode is the default. Hold-to-talk is available in General.

Press Esc while listening or processing to cancel. Nothing is pasted or copied, and the words heard so far are kept in
History. Saidclean takes Esc from other apps only while a dictation is running.

The overlay grows out of the notch by default, or hangs from the top edge on a screen without one. General also offers
the bottom of the screen and near the pointer.

## Custom words

Add names and terms in Settings → Words. While the list has words, Saidclean uses Apple's dictation engine
(`DictationTranscriber`), which takes them as hints and needs its own speech files. Near-misses are then corrected, for
words made of A-Z and numbers only.

## Permissions

Each permission is listed in Settings → Permissions, with a request button and a link to its System Settings pane.

| Permission | Why |
|---|---|
| Microphone | Records your voice for dictation. Audio is used only to turn speech into text. |
| Speech Recognition | Requested by the Permissions tab. The app does not check it before dictating. Whether `SpeechAnalyzer` needs it is not confirmed. |
| Accessibility | Lets the app post Cmd+V into the app that has focus. Without it, the text stays on the clipboard and the overlay says "Press Cmd+V to paste". |

## Entitlements

`Support/Saidclean.entitlements` contains one key:

- `com.apple.security.device.audio-input`: lets the hardened-runtime app use the microphone.

The app is signed with the hardened runtime.

## Why App Sandbox is off

The App Sandbox key is not in the entitlements file, so the sandbox is off. The app is built for direct use on your Mac,
not for the Mac App Store. It posts Cmd+V into other apps with `CGEvent` and registers a global hotkey, and the project
spec names both as the reason to leave the sandbox off.

## Providers

Choose the provider in Settings → Provider.

**Apple on-device (default).** No key and no setup beyond Apple Intelligence. Nothing is sent off the Mac.

**Ollama.** Saidclean looks for a server at `http://localhost:11434` and lists its models. No key. Start it with
`ollama serve` and get a model with `ollama pull llama3.2`.

**OpenAI-compatible.** Works with OpenAI, Ollama, LM Studio, OpenRouter, vLLM and similar servers.

- Base URL: default `https://api.openai.com/v1`. A base URL with or without `/v1` is accepted.
- Model: type the model name, or press Find Models to list the server's `/v1/models`.
- API key: optional. Local servers need none.
- Ollama: base URL `http://localhost:11434`, no key, and a model you have pulled (for example `llama3.2`).

**Anthropic.**

- Base URL: default `https://api.anthropic.com`.
- Model: default `claude-haiku-5-5`.
- API key: required.

Use Test Connection to run a short sentence through the selected provider. It reports the time taken or the error (bad key,
unknown model, unreachable, timed out).

**Cloud providers receive your transcript.** With OpenAI-compatible or Anthropic selected, the raw transcript and the
cleanup prompt are sent to the base URL you set. Choose the on-device provider if the text must stay on the Mac.

Other provider rules:

- The timeout is 5 seconds by default and can be set from 2 to 15 seconds. After the timeout, the raw transcript is pasted.
- API keys are sent only over HTTPS, or to a server on this Mac (`localhost`, `127.0.0.0/8`, `::1`). A key is tied to the
  scheme, host and port it was saved for.
- Redirects are not followed.
- The app allows plain HTTP to local servers only (`NSAllowsLocalNetworking`), not in general.

## Where data is stored

| Data | Location |
|---|---|
| Dictation history | `~/Library/Application Support/com.sanyamarya.saidclean/history.json`. The folder is readable only by you (mode 700), and so is the file (mode 600). Writes are atomic. The last 100 entries are kept by default; the limit is set in Settings. |
| Unreadable history file | Moved aside to `history-unreadable-<UUID>.json` in the same folder, instead of being overwritten. Clear History removes these too. |
| API keys | Login Keychain, service `com.sanyamarya.saidclean.api-key`, one item per provider. |
| Settings | `UserDefaults` for the app's bundle ID. This holds the hotkey, provider, base URLs, models, cleanup prompt, timeout, overlay position, clipboard and history settings. It never holds API keys. |

To clear everything: Clear History in the History tab, delete the API key items in Keychain Access, and remove the
`UserDefaults` domain with `defaults delete com.sanyamarya.saidclean`.

## Troubleshooting

**The hotkey does not work or is taken.** Another app owns the shortcut. Saidclean reports the registration error and keeps
the previous hotkey. Pick another one in General. macOS may not report the conflict, and launchers and AI apps often use
Option+Space.

**Permissions reset after a rebuild.** macOS ties Microphone and Accessibility grants to the app's signature and bundle ID.
A build signed with a different identity, or a changed bundle ID, looks like a new app. Build with the same identity
(`SIGN_IDENTITY`), then grant the permissions again in System Settings. Saidclean does not reset permissions itself.

**Permission prompts or grants go to the terminal.** Test permission-dependent behavior in the built app
(`build/Saidclean.app` or `~/Applications/Saidclean.app`), not with `swift run`. macOS attributes `swift run` to the terminal.

**Text is not pasted.** Check Accessibility. If the target app closed, or pasting was blocked, the text stays on the
clipboard and the overlay says "Press Cmd+V to paste".

**Cleanup did not run.** The overlay says "Used raw transcript" and Settings shows the reason, such as Apple Intelligence off,
a timeout, or a provider error. The raw text is in History.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

Copyright (C) 2026 Sanyam Arya
