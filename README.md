<p align="center">
  <img src="docs/spokello.svg" alt="Spokello" width="100%">
</p>

<p align="center">
  <strong>Dictate where you type. Save a thought. Recap a meeting.</strong><br>
  Voice typing for macOS, Windows and Linux. Run Whisper on your device or connect a speech API.
</p>

<p align="center">
  <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.dmg"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/macos.svg"><img src="docs/readme/macos.svg" width="32%" alt="Download for macOS 14 or later on Apple silicon · DMG"></picture></a>
  <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-windows-x86_64.exe"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/windows.svg"><img src="docs/readme/windows.svg" width="32%" alt="Download for Windows 10 or 11 on x64 · EXE"></picture></a>
  <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip"><picture><source media="(max-width: 528px)" width="286" srcset="docs/readme/linux.svg"><img src="docs/readme/linux.svg" width="32%" alt="Download for Linux on x86_64 · ZIP for Arch, Omarchy, Debian 13 and Fedora 44"></picture></a>
</p>

<p align="center">
  <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk">Android APK · 0.1.2</a> ·
  <a href="https://github.com/richard-skn/spokello/releases/tag/v0.1.2"><strong>Desktop downloads · v0.1.2</strong></a> ·
  <a href="docs/GETTING-STARTED.md">Setup</a> ·
  <a href="docs/INSTALLATION.md" lang="de">Deutsch</a>
</p>

<p align="center">
  <strong>Coming from Whisperless?</strong> <a href="docs/GETTING-STARTED.md#updates">Install 0.1.2 manually</a> to keep your data and switch to stable updates.
  <br><strong>Linux 0.1.1 or earlier</strong> · <a href="docs/en/LINUX.md#package-names-in-012">Install the renamed package once</a> using your package manager.
</p>

https://github.com/user-attachments/assets/d6a6e5fe-e8f2-4189-b5cc-aca2f27fefd5

<p align="center">
  <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.0/Spokello.mp4"><strong>Download Mac demo</strong> (MP4 · 23 s)</a> · <a href="https://github.com/richard-skn/spokello/releases/download/v0.1.0/Spokello.vtt">English captions</a> · <a href="docs/FILM.md#transcript">Transcript</a>
</p>

## Offline voice typing without an API key

1. [Download a local Whisper model](docs/en/LOKAL.md#choose-a-first-model) and select it for dictation. Try **Tiny** (32 MB) for a quick test or **Small** (190 MB) for everyday use.
2. Click in a text field. The default shortcut is <kbd>Control</kbd>&nbsp;<kbd>Option</kbd>&nbsp;<kbd>2</kbd> on Mac and <kbd>Ctrl</kbd>&nbsp;<kbd>Alt</kbd>&nbsp;<kbd>2</kbd> on Windows and Linux.
3. In **Hold** mode, press the keys, speak and release. Check the text at your cursor before sending it.

You can [change the shortcut](docs/GETTING-STARTED.md#choose-your-shortcuts) or assign a separate one for quick notes. If the shortcut doesn’t work, check the setup for [macOS](docs/en/MAC-SYSTEM.md), [Windows](docs/en/WINDOWS.md#set-up-dictation) or [Linux](docs/en/LINUX.md#set-up-the-desktop-app).

## Teach Spokello a name

Open **Dictionary**, choose a project or **General**, then enter <strong>Spokello</strong> as the preferred spelling. Add <code>Spokelo, Spo kello</code> as recognized forms. Check the result in the test field before you dictate. [Import a word list or review suggestions from an MCP client](docs/en/WOERTERBUCH.md).

## From voice notes to meeting transcripts

<p align="center">
  <a href="docs/GETTING-STARTED.md#notes"><picture><source media="(max-width: 970px)" width="554" srcset="docs/readme/notes.svg"><img src="docs/readme/notes.svg" width="49%" alt="Notes · An interview checklist alongside projects and a favorite dictation"></picture></a>
  <a href="docs/GETTING-STARTED.md#meetings"><picture><source media="(max-width: 970px)" width="554" srcset="docs/readme/meetings.svg"><img src="docs/readme/meetings.svg" width="49%" alt="Meetings · Three saved meetings and controls for checking call detection"></picture></a>
</p>

- **[History](docs/GETTING-STARTED.md#dictate-into-an-app)** — Find a dictation by app or text. Edit it, copy it, star it or save it as a note.
- **[Notes](docs/GETTING-STARTED.md#notes)** — Group ideas by project. Summarize a passage or the entire note.
- **[Meetings](docs/GETTING-STARTED.md#meetings)** — With everyone’s consent, record a conversation and review the transcript for key points, decisions and tasks.

## Speech recognition and text processing

Pick speech and text processing separately for dictation, notes and meetings. For example, dictate a message with a cloud API and keep meeting audio and analysis on your computer.

| Method | Options |
| --- | --- |
| [On your device](docs/en/LOKAL.md) | Whisper Tiny, Base, Small, Medium, Large v3 Turbo and Large v3 through the open-source [whisper.cpp](https://github.com/ggml-org/whisper.cpp) engine. |
| [Speech APIs](docs/en/ANBIETER.md#speech-recognition) | OpenAI, Groq, Mistral, Deepgram, ElevenLabs and xAI. OpenAI also supports live transcription in Spokello. |
| [Text processing](docs/en/ANBIETER.md#text-processing) | Local formatting and extracts, or an optional model from OpenAI, Anthropic, Groq or Mistral. |

You can also [search Hugging Face](docs/en/LOKAL.md#search-hugging-face) in the app. To keep a meeting transcript on your device, choose local processing for **both** transcription and summaries. Cloud services use your own keys and may charge for usage.

The [Android app](docs/en/ANDROID.md) lets you dictate into a draft, edit it and copy or share the result.

## Auf Deutsch diktieren

Für die [Spracheingabe ohne Internet](docs/LOKAL.md) lädst du nach der [Installation](docs/INSTALLATION.md) unter **Anbieter** ein Whisper-Modell herunter. Wähle es für **Diktate** aus. Für [Notizen](docs/OBERFLAECHE.md) und [Meeting-Transkripte](docs/MEETINGS.md) kannst du jeweils ein anderes Modell wählen.

## Built with Rust

The [Rust workspace](crates) handles speech processing, local SQLite storage and signed updates. The Mac app uses SwiftUI and AppKit. Windows and Linux share a native GTK 4 interface written in Rust.

[Documentation](docs/README.md) · [Architecture](docs/INSIDE.md) · [Data and privacy](docs/en/DATEN.md) · [Build from source](docs/INSIDE.md#build-from-source) · [Changelog](CHANGELOG.md)

---

© 2026 Richard Sarksan. [Free for personal use](LICENSE). Professional and commercial use requires prior permission.
