<p align="center">
  <img src="docs/whisperless.svg" alt="Whisperless" width="100%">
</p>

<p align="center">
  <strong>Dictate where you type. Save a thought. Recap a meeting.</strong><br>
  Whisperless runs on macOS, Windows and Linux. Use Whisper for offline dictation or connect a speech-to-text API.
</p>

<p align="center">
  <a href="https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9.dmg"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/macos.svg"><img src="docs/readme/macos.svg" width="32%" alt="Download for macOS 14 or later on Apple silicon · DMG"></picture></a>
  <a href="https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-windows-x86_64.exe"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/windows.svg"><img src="docs/readme/windows.svg" width="32%" alt="Download for Windows 10 or 11 on x64 · EXE"></picture></a>
  <a href="https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-Linux.zip"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/linux.svg"><img src="docs/readme/linux.svg" width="32%" alt="Download for Linux on x86_64 · ZIP for Arch, Omarchy, Debian 13 and Fedora 44"></picture></a>
</p>

<p align="center">
  <a href="https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9"><strong>All downloads</strong></a> ·
  <a href="docs/GETTING-STARTED.md">Setup</a> ·
  <a href="docs/GETTING-STARTED.md#updates">Updates</a> ·
  <a href="docs/INSTALLATION.md" lang="de">Anleitung auf Deutsch</a>
</p>

https://github.com/user-attachments/assets/4598bbd2-0f82-4285-9fb1-3c020c5338d9

<p align="center">
  <strong>23-second Mac demo</strong> · Unmute for narration · <a href="docs/FILM.md#transcript">Transcript</a>
</p>

Click in a message, hold <kbd>Control</kbd>&nbsp;<kbd>Option</kbd>&nbsp;<kbd>2</kbd> on your Mac and speak. Release the keys to insert the text at your cursor. You decide when to send it. In [Shortcuts](docs/GETTING-STARTED.md#choose-your-shortcuts), change the keys for dictation or assign a separate shortcut to capture a note.

## From voice notes to meeting transcripts

<p align="center">
  <a href="docs/GETTING-STARTED.md#notes"><picture><source media="(max-width: 970px)" width="554" srcset="docs/readme/notes.svg"><img src="docs/readme/notes.svg" width="49%" alt="Notes · An interview checklist alongside projects and a favorite dictation"></picture></a>
  <a href="docs/GETTING-STARTED.md#meetings"><picture><source media="(max-width: 970px)" width="554" srcset="docs/readme/meetings.svg"><img src="docs/readme/meetings.svg" width="49%" alt="Meetings · Saved calls from FaceTime, Teams and Zoom"></picture></a>
</p>

- **[History](docs/GETTING-STARTED.md#dictate-into-an-app)** — Find a dictation by app or text. Edit it, copy it, star it or save it as a note.
- **[Notes](docs/GETTING-STARTED.md#notes)** — Group ideas by project. Summarize a passage or the entire note.
- **[Meetings](docs/GETTING-STARTED.md#meetings)** — With everyone’s consent, record a conversation and review the transcript for key points, decisions and tasks.

## Choose where your words go

Pick speech and text processing separately for dictation, notes and meetings. For example, dictate a message with a cloud API and keep meeting audio and analysis on your computer.

| Method | Options |
| --- | --- |
| [On your device](docs/en/LOKAL.md) | Whisper Tiny, Base, Small, Medium, Large v3 Turbo and Large v3 through the open-source [whisper.cpp](https://github.com/ggml-org/whisper.cpp) engine. |
| [Speech APIs](docs/en/ANBIETER.md#speech-recognition) | OpenAI, Groq, Mistral, Deepgram, ElevenLabs and xAI. OpenAI also supports live transcription in Whisperless. |
| [Text processing](docs/en/ANBIETER.md#text-processing) | Local formatting and extracts, or an optional model from OpenAI (including GPT-6.3 Astra), Groq or Mistral. |

For **offline voice typing without an API key**, [choose a local Whisper model](docs/en/LOKAL.md#choose-a-first-model) or search [Hugging Face](docs/en/LOKAL.md#search-hugging-face) in the app. Download the model, assign it to dictation and choose local text processing to keep transcripts on your device. Cloud services use your own keys and may charge for usage.

## Built with Rust

The [Rust workspace](crates) handles speech processing, local SQLite storage and signed updates. The Mac app uses SwiftUI and AppKit. Windows and Linux share a native GTK 4 interface written in Rust.

[Documentation](docs/README.md) · [Architecture](docs/INSIDE.md) · [Data and privacy](docs/en/DATEN.md) · [Build from source](docs/INSIDE.md#build-from-source) · [Changelog](CHANGELOG.md)

---

© 2026 Richard Sarksan. [Free for personal use](LICENSE). Professional and commercial use requires prior permission.
