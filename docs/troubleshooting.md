# Troubleshooting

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
