# Privacy, permissions and data

With the default provider, nothing you say leaves your Mac. With a cloud provider, the raw transcript and the cleanup
prompt are sent to it. See [Providers](providers.md).

A workflow mode sends the cleaned text and the workflow's prompt to the provider chosen for that workflow, which can
differ from the cleanup provider.

## Permissions

Each permission is listed in Settings → Permissions, with a request button and a link to its System Settings pane.

| Permission | Why |
|---|---|
| Microphone | Records your voice for dictation. Audio is used only to turn speech into text. |
| Speech Recognition | Requested by the Permissions tab. The app does not check it before dictating. Whether `SpeechAnalyzer` needs it is not confirmed. |
| Accessibility | Lets the app post Cmd+V into the app that has focus. Without it, the text stays on the clipboard and the overlay says "Press Cmd+V to paste". |

## Where data is stored

| Data | Location |
|---|---|
| Dictation history | `~/Library/Application Support/com.sanyamarya.saidclean/history.json`. The folder is readable only by you (mode 700), and so is the file (mode 600). Writes are atomic. The last 100 entries are kept by default; the limit is set in Settings. |
| Unreadable history file | Moved aside to `history-unreadable-<UUID>.json` in the same folder, instead of being overwritten. Clear History removes these too. |
| API keys | Login Keychain, service `com.sanyamarya.saidclean.api-key`, one item per provider. |
| Settings | `UserDefaults` for the app's bundle ID. This holds the hotkey, provider, base URLs, models, cleanup prompt, timeout, custom words, overlay position, clipboard and history settings. It never holds API keys. |

To clear everything: Clear History in the History tab, delete the API key items in Keychain Access, and remove the
`UserDefaults` domain with `defaults delete com.sanyamarya.saidclean`.

## Entitlements

`Support/Saidclean.entitlements` contains one key:

- `com.apple.security.device.audio-input`: lets the hardened-runtime app use the microphone.

The app is signed with the hardened runtime.

## Why App Sandbox is off

The App Sandbox key is not in the entitlements file, so the sandbox is off. The app is built for direct use on your Mac,
not for the Mac App Store. It posts Cmd+V into other apps with `CGEvent` and registers a global hotkey, and the project
spec names both as the reason to leave the sandbox off.
