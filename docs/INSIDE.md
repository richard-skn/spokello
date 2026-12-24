[Documentation](README.md) · [Getting started](GETTING-STARTED.md) · [Project](../README.md) · [Deutsch](TECHNIK.md)

# Inside Spokello

A dictated reply belongs in the text field you are editing. A quick note belongs in your inbox. A conversation needs a transcript you can revisit. Spokello shares one recognition engine across these workflows and lets you choose where each one runs.

## From speech to text

1. The desktop app captures the destination and settings when you start a recording. The [Mac app](../macOS/App/Dictation.swift) uses AVFoundation. The [GTK app](../linux/src/audio.rs) uses PipeWire on Linux and WinMM on Windows.
2. The [Rust engine](../crates/core/src/engine.rs) routes audio to the selected speech model. A local model runs through whisper.cpp. A cloud provider receives audio. Live recognition can start while you are still speaking.
3. Spokello can structure the result locally or send text to a separately selected model for correction. Review names, numbers and changes in meaning.
4. The app checks the target again before insertion. If the target is uncertain, review the result. History, when enabled, lets you find, edit and copy previous dictations.

## Where your data goes

| Choice | What happens |
| --- | --- |
| Local recognition | Model downloads contact Hugging Face. Once a model is installed, local speech recognition works offline. |
| Cloud recognition | The chosen speech provider receives audio and the configured recognition hints. Service charges and provider terms apply. |
| Cloud editing or analysis | The text model can receive the selected text or transcript. A cloud summary can receive a locally transcribed note or meeting. |
| History and notes | [SQLite](../crates/library) stores local content, projects and optional counters. The database is protected by file permissions and has no separate database encryption. A saved note is independent of its original history item. |
| Private mode | Changes local retention. Check the selected providers separately to control whether data leaves your device. |
| Clipboard | If insertion fails or cannot be verified, Spokello copies eligible dictation text automatically. Copies after successful insertion are optional. Other apps can read clipboard contents. |

Provider credentials use the system store on each desktop. See [data, retention and deletion](en/DATEN.md) for the differences between deleting a history entry, a saved note and a recording.

Before recording a meeting, obtain consent from everyone involved. Mac capture uses the microphone. On macOS 15.2 or later you can also include one app’s audio, including other tabs and notifications from that app. Manual capture on Linux or Windows can include system output. Check the source before recording.

## Desktop architecture

| Component | Responsibility | Source |
| --- | --- | --- |
| Mac client | SwiftUI views, AppKit windows and menus, global shortcuts and text insertion. Swift calls Rust through a C interface. | [Views](../macOS/UI) · [System integration](../macOS/System) · [Bridge](../macOS/Bridge.h) |
| Windows and Linux client | A shared Rust and GTK 4 application with separate adapters for input, capture and installation. | [GTK project](../linux/Cargo.toml) · [Desktop code](../linux/src) |
| Rust core | Coordinates recordings, applies formatting and routes each task to the selected providers. | [Engine](../crates/core/src/engine.rs) · [Model catalog](../crates/core/src/models.rs) |
| Recognition and text | Runs a local whisper.cpp helper or contacts the selected provider. Speech recognition and optional text analysis are separate operations. | [Speech library](../crates/speech) · [Provider map](../crates/speech/src/providers.rs) |
| Local library | Stores dictations, projects, notes and preferences in SQLite. | [Library](../crates/library) |
| Distribution | Checks the publisher signature, build, package metadata and file digest before handing off to a platform installer. | [Updater](../crates/core/src/update.rs) · [Release guide](en/UPDATES.md) |

[Follow one recording through the code](en/TECHNIK.md) · [Explore the local model catalog](en/LOKAL.md) · [Compare APIs](en/ANBIETER.md)

## Build from source

Use the pinned [Rust toolchain](../rust-toolchain.toml) and the checked-in Cargo lockfiles. From the repository root on an Apple silicon Mac with Apple Command Line Tools installed, run

```sh
./scripts/build.sh debug
```

The output is `dist/debug/Spokello.app`. This creates a local copy in the checkout. The first build may download dependencies, the local recognition engine and its build tools. You do not need a cloud account to build the app.

- [Build and package the Mac app](en/BUILD.md)
- [Build the Windows desktop client](en/WINDOWS.md)
- [Build for Linux](en/LINUX.md), including [Arch and Omarchy](en/ARCH-PAKET.md)
- [Inspect dependencies and third-party notices](en/ABHAENGIGKEITEN.md)

Android has a [separate Java client](en/ANDROID.md) and a different release schedule. Its recognition and update options differ from the desktop apps.

## Credits

Spokello © 2026 Richard Sarksan. The [original German license](../LICENSE) permits private, nonprofessional, noncommercial use. Business use, including internal use by a company, requires prior permission. Third-party components retain their own licenses.

[Tux](https://www.kernel.org/doc/Documentation/logo.txt) was created by Larry Ewing using the GIMP. The Linux download uses [the original artwork](https://www.kernel.org/doc/Documentation/logo.gif). [Linux®](https://www.linuxfoundation.org/legal/the-linux-mark) is the registered trademark of Linus Torvalds in the U.S. and other countries.

[Back to Spokello](../README.md) · [Quick start](GETTING-STARTED.md)
