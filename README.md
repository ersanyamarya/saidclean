# Saidclean

**Clean up what you said. A 1 MB dictation app, powered by Apple's AI.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-dark.png">
  <img src="docs/images/hero-light.png" alt="Said: hey Anneliese um the invoice is due on the fifth no sorry the fifteenth can you check it. Clean: Hey Anneliese, the invoice is due on the fifteenth. Can you check it?">
</picture>

Saidclean is a menu bar dictation app for macOS. Press a shortcut, speak, and press it again. Your words are pasted where
your cursor was, without the "um"s and with your self-corrections applied.

- **Private by default.** Speech and cleanup run on your Mac. Text goes to a cloud model only if you choose one.
- **Never loses your words.** If cleanup fails or takes too long, you get the raw transcript instead.
- **Bring your own model.** Use Apple's on-device model, Ollama, an OpenAI-compatible server or Anthropic.
- **Learns your names.** Add people, products and terms so they are spelled your way.
- **Free and open source.** GPL-3.0-or-later, with no subscription.

## See it work

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overlay-dark.png">
  <img src="docs/images/overlay-light.png" alt="The overlay under the notch in three states: Listening with live words, Processing with esc to cancel, and Done with the text pasted">
</picture>

The overlay grows out of the notch, or hangs from the top edge on a screen without one. You can move it to the bottom of
the screen or near the pointer. It never takes focus from the app you are typing in.

## What happens to your words

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/flow-dark.png">
  <img src="docs/images/flow-light.png" alt="Diagram: a shortcut starts Apple speech to text, then cleanup, then paste, all on your Mac. A cloud provider is optional. If cleanup fails the raw text is pasted, and if pasting is blocked the text stays on the clipboard. Raw and cleaned text are saved in History.">
</picture>

## Install

1. Download `Saidclean-<version>.dmg` from the [latest release](https://github.com/ersanyamarya/saidclean/releases/latest).
2. Open it and drag Saidclean into Applications.
3. Open Saidclean from Applications.

You need a Mac with Apple silicon and macOS 26 or later. The default cleanup also needs Apple Intelligence turned on.
Without it, you get the raw transcript.

A setup guide opens on first launch and covers permissions, Apple's speech files, the shortcut and a test dictation. To
build the app yourself instead, see [Building](docs/building.md).

## Use it

| To | Do this |
|---|---|
| Start and stop | Press **Option+Space**. You can change the shortcut, or switch to hold-to-talk, in Settings → General. |
| Add the selected text | Select it, press **Option+Shift+Space**, speak, click where it should go and press again. It is pasted unchanged under your words, and no AI model reads it. |
| Use a workflow without changing Mode | Settings → General → More shortcuts. |
| Cancel | Press **Esc** while listening or processing. Nothing is pasted, and the words heard so far stay in History. |
| Copy an earlier dictation | Click the menu bar icon, or open Settings → History. |
| Open Settings with the icon hidden | Open Saidclean again from Spotlight or Applications. |

### Lists and quotes

Say "I need three things, first milk, second eggs, third bread" and you get a numbered list. Quoted words get quotation
marks. In Settings → Prompt you can switch to the shorter Standard prompt or write your own. The small on-device model
doesn't get every case right.

### Workflow modes

A workflow rewrites your cleaned text before it is pasted. Pick one as the **Mode** in the menu bar:

| Mode | What you get |
|---|---|
| Prompt booster | Your rough request as a clearer prompt for an AI model |
| Email writer | A subject line and a polite email |
| To-do list | One action per line |
| Translate to German | Your words in German |
| Make it shorter | The main points only |

Edit them or add your own in Settings → Workflows, each with its own provider and model. Apple's on-device model is too weak
for the prompt booster, so choose a larger model for that one. See [Workflows](docs/workflows.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/workflows-dark.png">
  <img src="docs/images/workflows-light.png" alt="The Workflows tab with the prompt booster's name, provider and prompt" width="640">
</picture>

### History keeps both versions

Every dictation is saved on your Mac with the raw and the cleaned text, so you can always go back to what you said.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/history-dark.png">
  <img src="docs/images/history-light.png" alt="The History tab with raw and cleaned text side by side" width="640">
</picture>

### Custom words

Add names and terms in Settings → Words, one at a time or as a comma-separated list.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/words-dark.png">
  <img src="docs/images/words-light.png" alt="The Words tab with a list of custom words" width="640">
</picture>

While the list has words, Saidclean uses Apple's dictation engine (`DictationTranscriber`), which takes them as hints and
needs its own speech files. Near-misses are then corrected, for words made of A-Z and numbers only.

### Menu bar panel

Switch provider or copy a recent dictation without opening Settings.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-dark.png">
  <img src="docs/images/menu-light.png" alt="The menu bar panel with the provider picker and recent dictations" width="400">
</picture>

The screenshots use sample data.

## More

- [Providers](docs/providers.md): setup for each one, API keys and timeouts
- [Privacy, permissions and data](docs/privacy.md): what is stored, where, and how to delete it
- [Troubleshooting](docs/troubleshooting.md): shortcut, permission, paste and cleanup problems
- [Building](docs/building.md): building from source, signing, the installer and images

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

Copyright (C) 2026 Sanyam Arya
