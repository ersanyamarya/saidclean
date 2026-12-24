# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

People who write a lot (email, documents, chat) on a Mac. They dictate into whatever app has focus and expect it to
work with no setup.

## Product Purpose

Saidclean turns speech into clean, ready-to-send text in any app. Success is pressing a hotkey, speaking, and getting
usable text where the cursor already was.

## Positioning

- It never loses words: the raw transcript is the fallback whenever cleanup fails.
- Private by default: speech and cleanup stay on the Mac unless the user chooses a cloud provider.
- Free and open: GPL-3.0-or-later, bring your own model, no subscription.

## Operating Context

A background utility with no Dock icon. Most use is a small floating overlay above another app, on any Space or
full-screen window, that must never take keyboard focus. Settings, History and a menu bar popover are opened rarely.

## Capabilities and Constraints

- The platform value above is `ios` only so Apple design guidance applies. This is a macOS app: macOS 26 or later.
- Native Swift and SwiftUI. Requirements are in `spec.md`; build order is in `docs/dictation-plan.md`.
- No Whisper or other model downloads.

## Brand Commitments

- Name: Saidclean. Bundle ID: `com.sanyamarya.saidclean`.
- The identity starts fresh and follows no other project's look.
- Brand files are generated with `@gentlemans-stack/brand-assets` from `docs/brand/` (mark, two colors as token
  names, font files).

## Evidence on Hand

No screenshots, users, testimonials or benchmarks yet. Do not invent any.

## Product Principles

1. Never drop a transcript.
2. Stay out of the way: no focus stealing, no setup required.
3. Say plainly what happened, especially when cleanup was skipped.
4. Nothing leaves the Mac unless the user chose it.

## Accessibility & Inclusion

No product-specific standard confirmed. Follow macOS defaults: light and dark mode, Reduce Motion, Increase Contrast,
VoiceOver labels.
