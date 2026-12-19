# Release notes

## [0.1.0-alpha.9 · 19 December 2026](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9)

Desktop release for Apple silicon, Windows x64 and Linux x86_64. Android remains on Alpha 8.

- The overview fits the available window height. The Mac app refreshes permission status automatically and can copy each finished dictation to the clipboard.
- Search history, move between months, edit a transcript, star or archive entries, and turn an entry into a note.
- Record a quick note with a dedicated shortcut. Organize notes by project and month and choose local or cloud summaries.
- Start a meeting manually or authorize a single upcoming call on supported Macs. Review key points, decisions and tasks after recording.
- Select recognition and text processing per task. The desktop catalog includes six featured Whisper models, additional weight variants and Hugging Face search. Packaged Windows and Linux clients include a local CPU helper.

## [0.1.0-alpha.8 · 17 December 2026](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.8)

- Added the shared GTK 4 desktop client, a Windows per-user installer and Linux packages for Arch and Omarchy, Debian and Fedora.
- Integrated shortcuts on supported Hyprland sessions and added project-based notes on the desktop.
- Introduced signed update catalogs, separate from the checksums used for manual downloads. The Android build uses its own APK and installer flow.

## 0.1.0-alpha.6 · 16 December 2026

- Added a single default Mac dictation shortcut and a draft for cases where the insertion target is uncertain.
- Introduced local Whisper model downloads, six speech API providers and Mac meeting recording with optional app audio.
- Added Linux command-line packages and the Android client for Android 12 and later.

## 0.1.0-alpha.5 · 16 December 2026

- The Mac recording indicator follows the active app during recording and processing.
- Added an optional menu-based insertion method for supported editors.

## 0.1.0-alpha.4 · 16 December 2026

- Compared the editor’s field value with the reported text range before insertion.
- Kept an unconfirmed draft visible and reduced duplicate insertions.

## 0.1.0-alpha.3 · 16 December 2026

- Improved field detection for multiline Mac editors that omit accessibility labels.
- Made insertion checks available during setup.

## 0.1.0-alpha.2 · 16 December 2026

- Added destination feedback to the recording bar and refined confirmation in empty text fields.

## 0.1.0-alpha.1 · 15 December 2026

- Introduced the Apple silicon app, menu bar controls, custom shortcuts and optional launch at login.
- Included a command-line client for Arch Linux.
