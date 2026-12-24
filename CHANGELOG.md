# Changelog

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
