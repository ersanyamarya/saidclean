# Changelog

## 0.4.0

### Added

- More shortcuts in Settings → General, each with its own workflow.
- "Add selection": a shortcut can paste the selected text, unchanged, under what you said. No AI model reads it. It
  pastes into the app in front when you stop. ⌥⇧Space does this to start with.

## 0.3.0

### Added

- Workflow modes: a second prompt rewrites your cleaned text before it is pasted. Pick the mode in the menu bar.
- Five built-in workflows: Prompt booster, Email writer, To-do list, Translate to German and Make it shorter.
- A Settings → Workflows tab to edit them or add your own, each with its own provider and model.
- History keeps the workflow result next to the raw and cleaned text.

### Known limits

- The prompt booster gives weak results on Apple's on-device model: it can do what you asked instead of improving the
  request, or invent details. Choose a larger model for it.

## 0.2.0

### Added

- A new default cleanup prompt that turns spoken lists into numbered lists and puts quotation marks around quoted words.
- A choice of cleanup prompt in Settings → Prompt: Lists and quotes, Standard (the 0.1.0 prompt) or your own. If you had
  edited the prompt, your text stays in use.

### Changed

- Custom words show as compact pills with a remove button.

### Known limits

- With the new prompt, Apple's on-device model can sometimes obey a dictated command, translate text or keep a filler.
  It is also a little slower. Switch to Standard if that matters to you.

## 0.1.0

First release. Needs a Mac with Apple silicon and macOS 26 or later.

### Added

- Dictate into any app: press Option+Space, speak, press it again, and the text is pasted where your cursor was. You can
  change the shortcut or use hold-to-talk.
- Cleanup that removes fillers and applies your self-corrections. If it fails or takes too long, the raw transcript is
  pasted.
- Four cleanup providers: Apple on-device (default), Ollama, OpenAI-compatible servers and Anthropic.
- An overlay that grows out of the notch and shows your words live. It can also sit at the bottom of the screen or near
  the pointer.
- Esc cancels a dictation without pasting anything.
- Custom words, so names and terms are spelled your way.
- A local history with the raw and cleaned text of your last 100 dictations.
- A setup guide, a menu bar panel and launch at login.
