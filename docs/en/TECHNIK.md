# How the desktop apps work

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../TECHNIK.md)

A dictation, a note and a meeting can use different recognition models. They share an audio format and a speech library. The desktop app decides where to capture audio and how to deliver the result. The Rust core handles speech requests, text processing and local storage.

## Where the platform matters

| Platform | Capture and controls | Delivery |
| --- | --- | --- |
| [macOS](MAC-SYSTEM.md) | SwiftUI and AppKit manage the window, menu bar and global shortcuts. AVFoundation captures the microphone. A meeting can include audio from one app through ScreenCaptureKit. | Accessibility identifies and rechecks the focused field. A separate menu command can handle supported apps in the foreground. |
| [Linux](LINUX.md) | The GTK 4 client uses PipeWire. The desktop portal or Hyprland handles global shortcuts on supported sessions. | The [desktop adapter](../../linux/src/desktop/editable.rs) checks the focused editable control through AT-SPI. Desktop environments differ in what they expose. |
| [Windows](WINDOWS.md) | The same GTK interface uses native shortcuts and WinMM microphone input. Manual meetings can add WASAPI loopback audio. | The [Windows adapter](../../linux/src/windows.rs) checks Unicode and RichEdit fields and uniquely identifiable empty chat fields via UI Automation. Use [manual transfer](UEBERGABE.md) for uncertain destinations. |

The GTK client can include system output in a manual meeting. That may include other programs. Check the selected source before recording. [Meeting capture and analysis](MEETINGS.md) have separate controls.

## How the app calls the core

On macOS, the app links the Rust library directly. [Swift](../../macOS/App/Bridge.swift) calls a small [C interface](../../macOS/Bridge.h) in the same process. The interface needs no local web server.

- `sp_call` carries an operation and JSON parameters. Swift decodes the returned value or error and releases the Rust allocation with `sp_free`.
- `sp_append` borrows the recording ID and a block of PCM bytes for the duration of the call. The audio bypasses JSON. Desktop dictation uses mono, signed 16-bit little-endian samples at 24 kHz.
- `sp_samples` returns saved audio for playback. Swift builds a WAV in memory, then releases the samples with `sp_free_samples`.
- `sp_validate_key` accepts a provider credential and a model separately from ordinary settings.

The [GTK client](../../linux/src/capture.rs) and [Linux command line](ARCH-LINUX.md) call Rust directly. [Android](ANDROID.md) has its own implementation and release cycle.

## Following a dictation

1. **Start.** The [Mac controller](../../macOS/App/Dictation.swift) or GTK client selects the destination and model. The [engine](../../crates/core/src/engine.rs) assigns the active recording its own cancellation token. It reads the privacy settings before accepting audio. Only one dictation can own the recording slot at a time.
2. **Record.** The engine accepts blocks for the active recording ID. For new OpenAI dictations a worker runs the [startup check](ANBIETER.md#connection-check-at-the-start-of-dictation) while the engine buffers audio. Once OpenAI confirms a live session, the engine forwards the buffered audio once and streams the remaining blocks as they arrive. Partial words are provisional. Standard recognition waits for the end of the recording. When using a supported [local model](LOKAL.md), the helper can start during speech. It waits for the audio until recording ends.
3. **Recognize.** The [speech library](../../crates/speech/src/lib.rs) routes the audio to a local helper or the selected service. A missing or damaged local model causes an error. The engine never switches to a cloud provider to compensate.
4. **Refine.** The engine keeps the original transcript while applying [formatting rules](SPRACHE.md). The desktop apps apply [approved spellings](WOERTERBUCH.md) locally to the recognition result and any returned rewrite. The text model sees the recognized version without these substitutions. Automatic learning stays disabled. A separate text model can make an additional pass. The core checks the proposed result before accepting it. If the target changes, the engine removes its hints from subsequent requests. It cannot recall material already sent.
5. **Finish.** The engine checks whether the request is still current before saving the result. A canceled request cannot overwrite a later one, even if an earlier network reply arrives late. The desktop app checks the destination again before insertion. If the app cannot confirm an insertion, inspect the field before copying to avoid duplicates.

The [history view](OBERFLAECHE.md) and insertion are separate. A saved transcript can still be available when a destination rejects it. Retrying recognition uses the existing entry and needs either retained audio or an [unexpired recovery copy in memory](UEBERGABE.md).

Mac and Windows keep the original field for external dictation by default. The [Mac adapter](../../macOS/System/MacTextTarget.swift) retains the window and field AX objects. Windows uses one worker to check the original control at start, stop and write time. This also keeps a retained [UI Automation element](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-threading) in its original COM apartment. Direct writes leave the active window unchanged. For [menu paste on Mac](MAC-SYSTEM.md#menu-paste-and-clipboard-behavior), Spokello may briefly activate the original window and then recheck field focus. The [destination checks](UEBERGABE.md) apply independently of the speech model.

On Windows, the first check runs alongside capture setup. Field identity must be available by the first audio buffer and before release. An absent or late match leaves a draft. In the GTK note editor, shortcuts compare the key press time with the most recent change to the target and selection. A stale shortcut must never pick up a newly focused editor.

## What crosses the network

[Local Whisper](LOKAL.md) uses a separately downloaded model and the packaged `whisper-cli` helper. The app passes audio through a pipe. The helper does not need a listening server. Downloading a model and checking for app updates are independent network operations.

[Cloud speech](ANBIETER.md) uses fixed service endpoints. Depending on the model, the service can receive audio, language hints and permitted context. OpenAI live recognition uses a secure WebSocket. An optional rewrite, note summary or meeting analysis is a separate text request. Local dictation skips the online rewrite. You can still choose a cloud text model for notes and meetings after recognizing speech locally.

The [credential store](../../crates/core/src/vault.rs) uses the macOS Keychain, Linux Secret Service or Windows Credential Manager. The [SQLite library](../../crates/library/src/lib.rs) holds dictation history, notes, projects and optional counters. Private mode suppresses new history and statistics. You can still explicitly save a note. See [storage and deletion](DATEN.md) for the effects of each setting.

## From source to update

A [Mac build](BUILD.md) combines the Swift app, Rust library, recognition helper, [MCP helper](WOERTERBUCH.md) and notices. The [update client](../../crates/core/src/update.rs) checks a publisher-signed catalog from GitHub Releases. It verifies the catalog's validity period and the selected package's version, size and digest. Each desktop handles installation separately. The [Mac updater](../../macOS/App/Updates.swift) stages the verified bundle and checks the destination again at quit. See [updates](UPDATES.md) for supported packages and recovery steps.

[Interface design](DESIGN.md) · [Dependencies and licenses](ABHAENGIGKEITEN.md) · [Versioning](VERSIONIERUNG.md)
