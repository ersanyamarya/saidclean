# Project Spec: Native macOS Background Dictation App

## 1. Overview & Target Environment
Build a native macOS background utility in **Swift** and **SwiftUI** that turns speech into clean, ready-to-send text in any active application.
- **Minimum OS:** macOS 26 (Tahoe) or later (required for native `SpeechAnalyzer` / `FoundationModels`).
- **UI Footprint:** Background agent with no Dock icon (`LSUIElement = true`). Includes a minimal, optional menu bar icon (`MenuBarExtra`) for Settings, History, and Quit, with a **"Hide Menu Bar Icon"** toggle in Settings. When hidden, re-launching the app from Spotlight or Applications opens the Settings window (`applicationShouldHandleReopen`).
- **Architecture:** MVVM / clean modular services (`Audio/Speech`, `PostProcessing`, `Hotkey`, `Paste`, `Keychain`, `History`).

## 2. Core User Flow
1. **Trigger:** User presses a configurable global hotkey (e.g., `Option+Space` in toggle mode or hold-to-talk mode).
2. **Capture:** A small, floating, non-activating overlay appears near the cursor or screen bottom-center showing a **live audio waveform** (reflecting real-time voice intensity) and the **live transcript** as the user speaks, without stealing keyboard focus from the target text box.
3. **Stop & Process:** User presses the hotkey again (or releases the key). Speech capture stops, and the overlay switches to a "Processing…" indicator.
4. **Cleanup:** The app sends the raw transcript + editable system cleanup prompt to the selected post-processing provider.
5. **Output & Fallback:**
   - On success (within timeout): paste the cleaned text into the originally focused text box and leave a copy on the system clipboard.
   - On failure or timeout (default: `5.0s`, configurable): paste the **raw transcript** instead so nothing is ever lost, and briefly show a non-blocking indicator (e.g., "Used raw transcript").
6. **Record:** Save both raw and cleaned transcripts (plus timestamp, provider, and status) into local history.

## 3. Functional Requirements

### 3.1 Speech-to-Text & Audio Metering (`SpeechAnalyzer`)
- Use Apple's native **Speech** framework (`SpeechAnalyzer` / `SpeechTranscriber`, macOS 26+). No external Whisper/CoreML model downloads.
- Stream partial transcription results in real time to the floating overlay.
- Tap the microphone audio stream (e.g., via `AVAudioEngine` input tap / RMS power metering) to compute normalized voice intensity (`0.0...1.0`) at ~30–60 fps to drive the live waveform.
- Handle microphone permission (`NSMicrophoneUsageDescription`) and speech recognition permission (`NSSpeechRecognitionUsageDescription`) gracefully with clear onboarding status in Settings.

### 3.2 Floating Overlay (`NSPanel`)
- Implemented as a borderless, floating `NSPanel` using `.nonactivatingPanel` style mask so it **never** steals focus from the active app.
- Must render above regular windows (`.floating` or `.statusBar` level) and work across Spaces / full-screen apps (`.canJoinAllSpaces`, `.fullScreenAuxiliary`).
- States:
  - `Listening`: Real-time voice-intensity waveform + live streaming transcript.
  - `Processing`: Compact spinner + "Processing…" label.
  - `Success / Fallback`: Brief non-blocking confirmation or fallback toast, auto-dismisses.
  - `Error`: Clear message (e.g., missing permission) with quick dismiss.

### 3.3 Global Hotkey & Pasting
- **Global Hotkey:** Register a system-wide shortcut (e.g., `CGEventTap` or `Carbon` `RegisterEventHotKey` / lightweight hotkey package). Support toggle-to-talk as the default.
- **Target App Focus & Paste:**
  - Record the frontmost app (`NSWorkspace.shared.frontmostApplication`) when recording starts.
  - On completion, write the final text to `NSPasteboard.general`, verify the target app is still active (re-activate only if needed), and synthesize `Cmd+V` via `CGEvent`.
  - Provide a toggle in Settings for **"Leave copy on clipboard"** (default: `true`).
  - Handle Accessibility permission (`AXIsProcessTrustedWithOptions`) with a clear prompt and direct button to open `System Settings > Privacy & Security > Accessibility`.
  - Test paste reliability across native apps (Notes, TextEdit), Electron apps (Slack, VS Code), browsers (Chrome, Safari), and terminals.

### 3.4 Post-Processing Providers
- Define a single protocol:
  ```swift
  protocol TranscriptPostProcessor {
      func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String
  }
  ```
- **Default Provider (Zero Config):** Apple's on-device model (`FoundationModels` / Apple Intelligence on macOS 26+) so the app works immediately out of the box with no API key.
- **Cloud / Local HTTP Providers:**
  - **OpenAI-compatible endpoint** (covers OpenAI, Ollama, LM Studio, OpenRouter, vLLM, and any custom `baseURL` + `model` + optional `apiKey`).
  - **Anthropic Messages API** adapter (`x-api-key`, `anthropic-version`, `/v1/messages`).
- **Editable Cleanup Prompt:** User-editable system prompt stored in `UserDefaults` / `@AppStorage`, with a "Reset to Default" button.
  - Default prompt behavior: fix self-corrections (e.g., "Tuesday, no wait, Wednesday" → "Wednesday"), remove filler words ("um", "uh", "like"), fix punctuation/capitalization, format spoken lists cleanly, and return **only** the cleaned text with no conversational wrapper.

### 3.5 Security & Local Storage
- **API Keys:** Store all API keys exclusively in the **macOS Keychain** (`Security` framework — `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate`, `SecItemDelete`). Never persist keys in `UserDefaults`, plists, or plain files.
- **History:** Store a short rolling local history (e.g., last 50–100 entries, configurable) using `SwiftData` or a simple local JSON file in `Application Support`.
  - Fields: `id`, `timestamp`, `rawTranscript`, `cleanedTranscript`, `providerName`, `didFallbackToRaw`, `errorMessage?`.
  - History UI shows raw and cleaned versions side by side with one-click Copy buttons and a "Clear History" action.

### 3.6 Menu Bar (Optional) & Settings UI
- **Menu Bar Popover (shown unless hidden in Settings):** Quick status, active provider switcher, recent 3–5 history entries with copy buttons, Settings…, and Quit.
- **Settings Window (Tabs):**
  1. **General:** Global hotkey picker, launch at login (`SMAppService`), **Hide Menu Bar Icon** toggle, leave copy on clipboard toggle, overlay position.
  2. **Provider:** Provider selector (On-Device / OpenAI-Compatible / Anthropic), Base URL, Model name, API Key input (saved to Keychain), Timeout slider (`2–15s`), "Test Connection" button.
  3. **Prompt:** Editable cleanup prompt text editor + "Reset to Default".
  4. **History:** Full side-by-side raw vs. cleaned history list + clear button.
  5. **Permissions:** Live status checks & buttons for Microphone, Speech Recognition, and Accessibility.

## 4. Non-Functional Requirements & Guardrails
- **Latency:** Dictation overlay must appear in `< 100ms` after hotkey press.
- **Zero Data Loss:** Never drop a transcript—always fall back to raw text on timeout, network error, invalid API key, or empty LLM response.
- **App Sandbox:** If targeting direct distribution (not Mac App Store), disable App Sandbox if needed for `CGEvent` posting and global hotkeys; document required entitlements clearly.

## 5. Suggested Build Milestones
1. **Milestone 1 (Skeleton):** Background agent setup (`LSUIElement`), optional menu bar icon + Spotlight-to-Settings reopen handler, permissions checklist UI, and non-activating `NSPanel` overlay.
2. **Milestone 2 (Speech & Waveform):** Global hotkey + `SpeechAnalyzer` live transcription + mic RMS audio metering driving the live waveform in the overlay.
3. **Milestone 3 (Paste):** Clipboard write + `CGEvent` `Cmd+V` auto-paste with raw fallback.
4. **Milestone 4 (Post-Processing):** Protocol + On-Device default + OpenAI-compatible HTTP client + Anthropic adapter + editable prompt + timeout handling.
5. **Milestone 5 (Storage & Polish):** Keychain manager, local side-by-side history view, and connection test button.