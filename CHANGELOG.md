# Release notes

## [Spokello 0.1.1 · 21 December 2026](https://github.com/richard-skn/spokello/releases/tag/v0.1.1)

Desktop update for Apple silicon, Windows x64 and Linux x86_64. Android stays on [0.1.0](docs/en/ANDROID.md).

- **Windows scaling.** The window and recording indicator now account for fractional scaling when you move between displays.
- **Dictation on Mac and Windows.** Start in a text field and switch apps. With the new setting enabled by default, Spokello can insert into the original field without bringing its window forward. If it cannot confirm the field or selection, review the draft before copying it. Windows also needs direct insertion enabled.
- **OpenAI connection.** Desktop dictation checks the connection at the start of each recording. Spokello buffers the first audio while checking and reports a failed connection early. Local Whisper works offline as before.

## [Spokello 0.1.0 · 20 December 2026](https://github.com/richard-skn/spokello/releases/tag/v0.1.0)

This is the first stable release of Spokello, previously called Whisperless. [Install this version manually](docs/en/UPDATES.md) to switch from the Alpha. Keep your data folders. On Mac, use the installer inside the disk image to replace the previous app.

- **Dictation.** Copy the last finished dictation from Overview, recover an unconfirmed insertion and check its status in History. The processing indicator keeps moving after you release the shortcut, with a still version for reduced motion. The Windows recording bar follows the target display.
- **[Dictionary](docs/en/WOERTERBUCH.md).** Save spellings for all dictations or just one project. Try a sentence, compare it with the original, import a list or review suggestions from an MCP client.
- **[Meetings](docs/en/MEETINGS.md).** Check why a call was detected. Optionally identify supported services in the active browser on Mac and Windows. Browser recording starts manually. Review proposed dates against the transcript before exporting a calendar draft.
- **[Text tools](docs/en/UEBERGABE.md).** Review edits, use an optional text provider including Anthropic, and share selected content through a local MCP helper. A diagnostic preview lets you inspect error codes before opening an issue.
- **Updates.** A signed catalog covers Mac, Windows, Arch, Debian, Fedora and Android. Stable builds skip prereleases. Existing data and credential identifiers are retained.

## [0.1.0-alpha.9 · 19 December 2026](https://github.com/richard-skn/spokello/releases/tag/v0.1.0-alpha.9)

Desktop release for Apple silicon, Windows x64 and Linux x86_64. Android remains on Alpha 8.

- The overview fits the available window height. The Mac app refreshes permission status automatically and can copy each finished dictation to the clipboard.
- Search history, move between months, edit a transcript, star or archive entries, and turn an entry into a note.
- Record a quick note with a dedicated shortcut. Organize notes by project and month and choose local or cloud summaries.
- Start a meeting manually or authorize a single upcoming call on supported Macs. Review key points, decisions and tasks after recording.
- Select recognition and text processing per task. The desktop catalog includes six featured Whisper models, additional weight variants and Hugging Face search. Packaged Windows and Linux clients include a local CPU helper.

## [0.1.0-alpha.8 · 17 December 2026](https://github.com/richard-skn/spokello/releases/tag/v0.1.0-alpha.8)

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
