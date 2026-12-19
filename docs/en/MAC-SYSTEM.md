# How Whisperless integrates with macOS

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../MAC-SYSTEM.md)

For everyday dictation, put the caret in the destination field and hold **Control–Option–2**. The recording strip follows the active app. An app icon identifies the current application, but the field still has to pass a separate check before Whisperless writes anything.

The Mac adapters handle audio capture, global shortcuts and insertion locally. The [speech and text providers](ANBIETER.md) you choose determine which audio and text can leave the device.

## Start with the menu bar

Choose the waveform to open the native menu. Its header shows the current activity and today's totals. Locking the Mac hides both. Pausing statistics or enabling private mode hides the figures. The menu also lets you change input devices, processing time, shortcut gestures and private mode, view current keys and select a project when available. A shortcut's individual gesture survives a change to the default.

If you leave setup to open another setting, choose **Einrichtung fortsetzen** from the menu or sidebar to resume. **Bereit** (ready) requires completed or explicitly skipped setup, microphone access, an available input, configured recognition and at least one successfully registered shortcut. Confirm actual recognition with **Allgemein → Einrichtung öffnen → Dein erstes Diktat**.

### Recover an unfinished dictation

The menu lists [temporary drafts](DATEN.md) by state and remaining time without showing the text. Each action checks the current state again.

| Menu item | What to do |
| --- | --- |
| **Diktat bereit** | Open the draft, click the intended field and confirm **Hier einfügen**. |
| **Einfügen nicht bestätigt** | Inspect the field first. A write was already requested and the text may be there. Whisperless never repeats that request automatically. |
| **Prüfung fortsetzen** | Return to the open **Diktat prüfen** editor. **Zurück** retains edits until expiry. **Ziel wählen** confirms the edited version for target selection. |

Other drafts wait in the menu while you review one. Their clocks keep running. Under **Tastenkürzel → Diktat bereithalten**, choose 30 or 90 seconds, three minutes or five minutes. The default is 90 seconds. Up to five unopened drafts can wait. An additional draft displaces the oldest waiting one.

**Allgemein → Diktate → Einfügefenster anzeigen** opens the destination picker automatically when needed. It starts off. With the picker open, a click or app switch refreshes the proposed field. Events within 80 ms are grouped. Confirm the new destination explicitly. The picker returns to the menu after 14 seconds. A late error can stay visible for another 14 seconds. Reopening it or receiving an error never extends the draft's lifetime.

**Unsichere Korrekturen prüfen** controls uncertain rewrites separately. When this is off, Whisperless uses the original wording, potentially with local formatting. A storage error remains visible and does not by itself force text review.

## Grant only the access you need

Open **Berechtigungen** from the sidebar, a warning in **Übersicht** or **Zugriff einrichten …** in the menu. **Erlauben** requests access. **Verwalten** opens the corresponding system settings.

| Control | Purpose |
| --- | --- |
| **Mikrofon** | Capture speech. The system prompt appears after an explicit request. |
| **Text einfügen** | Inspect the focused field and insert text through macOS Accessibility. This permission can allow more than text insertion. Grant it only to an app you trust. |
| **Eingabeüberwachung** | Optional Input Monitoring for individual modifier keys where required. A regular registered combination can avoid this requirement. |

Whisperless does not need Full Disk Access. Make permission changes yourself in **System Settings → Privacy & Security**. The floating guide identifies the appropriate section. It closes when access is granted, when you leave the page or after two minutes.

The visible permissions page refreshes every two seconds. Whisperless checks again when the window gains focus or the menu opens. After leaving a visible setup, permissions, settings or overview screen, a two-second poll can continue for up to two minutes. Closing the main window stops that poll. Losing insertion access clears temporary conversation links.

### If insertion stays blocked

1. In **Berechtigungen**, open **Text einfügen**. Look for Accessibility (**Bedienungshilfen**). For macOS 27.2 the guide uses **Gerätesteuerung und Datenzugriff** (device control and data access).
2. If the entry is missing, use **Im Finder zeigen** to locate the running copy. Use the installed app in Applications. Through macOS 27.2, the guide can offer that local app as a drag item. Add it to the system list by dragging or with **+** where available.
3. If the switch is on but Whisperless still reports no access, save drafts, quit via **Whisperless beenden** and reopen the installed copy. A [locally signed update](BUILD.md) can change the app's identity. If necessary and supported, remove only the trusted Whisperless entry with **−**, re-add the same installed copy with **+** and confirm on the Mac.
4. Where macOS offers target-specific access, limit permission to the intended app and inspect the selection with the information button. The guide for macOS 27.3 and later points to **Datenschutz & Sicherheit → Umgehen von Schutzfunktionen für System und Apps** and **Apps auswählen**. The exact controls depend on the installed system.
5. When macOS reports access, the menu offers **Einfügen testen …** for an empty field. Confirm the named destination and remove the sample text afterward. This action uses no microphone, speech model, conversation context or history. A focus change invalidates the previous approval. Individual apps can still refuse a write.

## Select a microphone

Under **Audio & Sprache**, **Systemstandard** follows the current macOS input. Selecting a specific device stores its unique identifier without changing the system default. The list updates on connection and disconnection. If the chosen device is missing, use the sidebar status to return to the picker. Configure speech routes for dictation, notes and meetings separately. Each provider uses its own [credential entry](DATEN.md).

**Pegel testen** shows local input for up to 12 seconds. It sends no samples to the dictation engine. A late permission response cannot restart the meter after locking, closing or changing pages. A silent signal with a level of zero is a valid input. No arriving data is a different condition.

The [microphone adapter](../../macOS/System/MacMicrophone.swift) requires system permission and the app's `NSMicrophoneUsageDescription`. It starts and stops `AVCaptureSession` on a serial queue. `AVCaptureAudioDataOutput` supplies validated, headerless 24 kHz mono PCM with signed 16-bit little-endian samples. Received sample power drives at most 30 level updates per second.

- Initialization can continue after the start request. A lack of samples for six seconds during startup or two seconds during capture produces an error.
- The adapter watches for disconnection, interruptions, runtime failures and unexpected stops. For the system default it also listens for Core Audio input changes. It verifies the source before starting, every 500 ms and when stopping, even without that listener. A fixed selection does not follow a new system default.
- During capture the app checks microphone permission alongside the device and again before handing over the final block. Revocation cancels recording. Reprocessing an existing permitted recording needs no live microphone.
- Stopping drains outstanding valid blocks before returning. Missing data, a source change or an unresolved packet error prevents final processing. Canceling drops pending blocks. Both close the session and remove observers. Previously transmitted live audio cannot be recalled.

Only delivered samples and reported state changes can be checked. Under heavy load, AVFoundation may drop late blocks without a detectable interruption. If word endings disappear, check the selected device and system load.

[Meetings](MEETINGS.md) use the same microphone. From macOS 15.2 a single app's output can be added. Its identity stays fixed when focus moves. The display stays awake during recording only. Locking, sleeping or switching users discards the unsaved meeting.

## Configure global shortcuts

The default **Diktieren** shortcut selects a writing style locally, such as a short message or a structured request. The model does not receive app identifiers or window titles as instructions. **Tastenkürzel → Erweitert** exposes **Originalgetreu**, **Intelligent korrigiert** and **KI-Prompt** individually. Existing bindings remain available. Assigning a disabled shortcut can enable it directly.

| Gesture | Operation |
| --- | --- |
| **Halten** | Hold to speak and release to finish. |
| **Umschalten** | Press once to begin and once to end. |
| **Kombiniert** | Hold normally or double-tap for hands-free recording, then press to finish. |

The [shortcut adapter](../../macOS/System/MacHotkeys.swift) checks normal combinations against known system assignments and requests exclusive registration. A changed set takes effect only after all new registrations succeed. Repeated key-down events without a release are ignored.

Until initial setup is completed or skipped, a shortcut returns to setup without opening the microphone. Reopening setup later and closing its window allows normal dictation to continue. The first exercise only recognizes gestures. The spoken exercise needs its window active. Switching pages or losing focus cancels that recording and resets the gesture. Regular dictation continues across app changes.

### Single Option keys and Fn

Left or right Option and Fn use passive event monitors with the necessary system permission. A hold waits 150 ms to distinguish a single key from a combination or click. A short tap is reported on release. The original input passes through, so the Globe key may also trigger its system action. Use a combination with Control or Command if that interferes.

A combination cancels the pending single-key start. If the hold was already reported, cancellation applies only to that binding. A dictation started by another binding can continue. Release all involved modifiers before the next single tap, including when both Option keys were down.

### Cancel with Escape

Escape is registered only while cancellation is available. While holding **⌃⌥1**, for instance, **⌃⌥Esc** can cancel without releasing the modifiers. Reserved system shortcuts such as **⌘⌥Esc** remain reserved. If exclusive Escape registration fails, a passive monitor may allow the target app to receive Escape as well. Secure keyboard entry and system shortcuts can prevent delivery.

On sleep, lock or user switch, the adapter clears held keys, pending single-key starts and temporary Escape bindings. A delayed release cannot end a new dictation. Normal global bindings stay registered.

## Login, closing and locking

**Beim Anmelden starten** registers the main app through macOS login services only after you opt in. If approval is required, choose **Anmeldeobjekte** in System Settings. A recognized login launch starts in the menu bar with the main window closed. **⌘Q** quits the app.

Closing a window first saves pending note changes. A failed save keeps the window open. Otherwise Whisperless discards the window contents and stops the local meter, setup recording and preview. Menu-bar actions, ordinary dictation and time-limited destination selection remain available. The hidden window retains no history or note list. Menu updates load settings, totals and projects as needed. Reopening reloads the lists and can restore a note selection. An older dictation cannot automatically populate the rebuilt editor even if text and caret match.

On a lock or user switch, Whisperless covers the interface and dialogs and hides protected content and navigation from Accessibility. Unsaved note edits remain in the app until you return. Temporary dictation drafts and incomplete credential input are discarded.

## How Whisperless confirms a text field

[Target capture](../../macOS/System/MacTextTarget.swift) checks the active external window and focused editor using permitted Accessibility (AX) calls. It rejects recognized password fields, secure input, consoles and unsupported destinations. It records a local draft checksum and the selection. Automatic insertion excludes ambiguous ranges and drafts over 32,768 UTF-16 code units.

1. **During recording and processing**, Whisperless follows the active app. A background check runs roughly every 220 ms, including inside one app. Only one such check per dictation can be outstanding. If the editor is unchanged, the focus check does not reread its text. A new field gets a fresh selection and checksum without taking new conversation context. Late replies after cancellation, locking or completion are ignored.
2. **Before writing**, the app checks the current process and field again. It never falls back to a background field. An original selection may be replaced in an unchanged target. A selection in a new field or previously dispatched context for another recipient requires confirmation.
3. **At the write boundary**, it compares the process IDs of field and window, the AX objects, web document, selection, draft, field role, identifier, DOM identifier, placeholder, description and title. A change of recipient in a reused editor invalidates the old destination even after confirmation. A change that leaves every reported property identical can go undetected.
4. **After a write**, Whisperless checks the complete expected content. Existing matching text at the caret alone is insufficient. A delayed editor update can leave insertion unconfirmed. Check the result yourself before trying again.

### Field and selection checks

Whisperless reads enabled, editable, protected and focused state before reading identifying labels. It batches independent attributes when supported and validates each returned value. It retrieves an ambiguous placeholder response separately or falls back to individual queries when batch access is unavailable. Results are not carried forward as evidence for a later write.

Unsupported optional attributes may be absent. Protection errors, timeouts and contradictory replies block insertion. Some empty AppKit text areas advertise `AXIdentifier` and `AXDescription` but return `AXError.failure` without values. Whisperless treats only these two missing labels on `AXTextArea` as unset. This exception never applies to protection, selection or establishing that a field is absent.

If an editor supplies a list of selected ranges, it must contain one range matching the primary selection. The full `AXValue` must agree with the reported UTF-16 length. An empty field must explicitly return empty text. For a nonempty value, a second readable text range must match if supplied. A conflicting value of the same length still fails. If `AXValue` is absent, only a readable range matching a positive reported length is accepted.

The adapter asks whether an attribute is writable at runtime. Normally it replaces the selection using `AXSelectedText`. A whole-value write is permitted only for an empty or fully selected field. Direct AX writes require no clipboard or simulated keystrokes. Reading and writing are separate system calls. A change between them or consistently stale editor values can still escape detection.

The [recording strip](DESIGN.md) keeps showing levels or processing feedback while focus changes. VoiceOver distinguishes **Ziel** (confirmed target) from **Zielfeld offen** (field unresolved). A question mark means no app could be identified. Notes have their own icon. With multiple screens and a visible strip, window bounds are requested once per recognized target for local placement. They never grant permission to insert.

## ChatGPT, Codex and Claude

The Mac clients have additional focus checks. If the app exposes a group or web area, Whisperless follows only an explicit focus link. Focused static text can lead directly to its parent editor. If the app explicitly reports no focused element, its active window may name one. In each case, the multiline editor must belong to the same process and window and confirm focus. Whisperless neither scans other windows nor moves the focus itself.

Before opening a live connection it checks for a change of app since capture began. An eligible Electron app may be asked to expose its accessibility tree through `AXManualAccessibility`, including after a last-minute focus change. Once successful, the request is not repeated for consecutive queries to that process. This cannot grant macOS permission.

A generic window title alone does not force confirmation for these verified multiline chat fields. A missing primary selection can mean a caret at the beginning only with confirmed focus, an explicitly empty value and a reported length of zero. Any supplied selection list must also agree. Other ambiguous chat windows still require confirmation.

### Menu paste and clipboard behavior

**Allgemein → Diktate → Einsetzen über das App-Menü** starts on. For these chat fields, Whisperless first tries the verified app's Paste menu item. Private mode and app exclusions disable this route. This is independent of **Automatisch kopieren**.

The menu action requires confirmed field focus. If AX attributes are not directly writable, the editor must also report that it is enabled and editable. An explicit lack of focus blocks both routes. The Paste command must belong to the same process, carry the standard **⌘V** shortcut and be enabled before execution. It may become enabled only after text reaches the clipboard. A connection failure or unreadable field is insufficient.

The [menu adapter](../../macOS/System/MacMenuPaste.swift) briefly uses the local clipboard with `currentHostOnly`. It checks a random identifier and change counter before invoking the command and again before restoring prior contents. Protected or incompletely readable clipboard formats prevent this route. After approximately 400 ms, it attempts to restore the original contents if nothing else has changed. It also attempts restoration when locking or quitting normally.

**Other apps can read this temporary text.** A crash or forced quit can leave it behind. Before invoking Paste, an error can lead to a fully revalidated AX write. After dispatching any write, the app makes no automatic second attempt.

For direct AX input to an empty chat field, the writable whole value takes priority. A partially selected draft or a caret inside existing text never authorizes replacing the whole field. The app reads back after roughly 16 ms and, if needed, after 55 and 165 ms measured from the write. These are read-only checks. A matching prefix with a stale character count is insufficient. History and totals refresh after this check unless the app locks or quits.

After an unconfirmed write, selecting a target again compares its current content with the complete dictation. If it already contains the text, direct repetition in that field is blocked. Other empty fields remain available. Different formatting, partial text, late updates and manual copies can defeat this duplicate check.

## Terminal input always requires confirmation

Whisperless never automatically writes into a console. Terminal, iTerm2, Ghostty, kitty, Alacritty and WezTerm may offer a **single-line** paste when menu insertion is enabled and an unprotected input region is identifiable.

1. Open **Diktat bereit** in the menu bar and check the destination. If the proposed text differs from the recognized wording, review it first. **Original vergleichen** compares both versions and **Original übernehmen** restores the original when available.
2. **Zurück** keeps edits without approving them. **Ziel wählen** approves the displayed version for target selection.
3. **Hier einfügen** authorizes one Paste command for the same process, window and region. Whisperless briefly uses the clipboard. It never reads terminal contents or sends Return or any other keystroke. Inspect the line before running it.

Standard dictation in a recognized terminal uses the recognized wording without AI correction. For natural language, clear parallel requirements can be separated locally with a bullet on the same line. This never turns multiline input into an eligible command.

Multiple lines, control characters, invisible format characters and text exceeding 8,192 UTF-8 bytes are excluded. Terminal paste is unavailable during setup exercises, after an unconfirmed write, in private mode or for excluded apps. An individual terminal may lack an accessible menu or a sufficiently identifiable input region.

## Save a note when no text field exists

**Ohne Textfeld als Notiz** applies only to shortcuts configured for it. At the start, Whisperless requires a normal front window with positive evidence that focus is outside an editor. It accepts an explicit `AXError.noValue` for the focused element or a clearly focused button, checkbox, radio button or disclosure triangle outside an editor. This check needs no field contents.

Before saving, the app rechecks process, window, focus and a fingerprint of the title, document reference and control metadata. Protected or ambiguous fields, generic chat titles, missing permissions, unsupported focus queries and timeouts prevent automatic note creation. The dictation remains available for destination selection. A switch away and back to the identical state between the two checks can go unnoticed.

## Limit conversation context

**Datenschutz → Erkennung verbessern → Aktuelles Gespräch berücksichtigen** starts off. In private mode, for excluded apps or without active text correction, conversation context and document identification stay off. Safety checks of the focused draft still protect against writing to the wrong field.

When authorized, the Mac app can collect up to 960 characters around the selection. Recognized ChatGPT or Claude web conversations can include up to three visible fragments from an explicitly identified message list. After filtering, at most 480 characters are available as context to the relevant speech or text request. This can include other people's words. Whisperless takes no screenshots and does not scan other windows. See [provider routing](ANBIETER.md) and [data handling](DATEN.md).

Field identifiers help validate the editor and identify an eligible message list. Document fingerprints use the app and document reference. Web and chat interfaces exclude local startup files. Only direct HTTPS conversation paths under `chatgpt.com/c/`, `chat.openai.com/c/` or `claude.ai/chat/` with a conversation identifier qualify for web conversation identity. A conversation fingerprint alone cannot establish a customer project.

When the [dictation controller](../../macOS/App/Dictation.swift) detects a destination change, the core drops unsent hints and removes the previous app and project association from a pending save. It cannot withdraw sent context or rewrite a completed save. A new recipient after context was used requires confirmation. Setup dictation, repeat recognition and the built-in note editor never follow external focus. Verification of the inserted text does not teach the app subsequent corrections.
