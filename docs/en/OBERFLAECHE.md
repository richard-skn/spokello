# Use Whisperless on the desktop

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../OBERFLAECHE.md)

To dictate on a Mac, place the cursor in a text field, hold **Control–Option–2**, speak, then release the keys. Check the result before sending it. To save a thought without opening another app, enable **Schnelle Notiz** (quick note) and use **Control–Option–4** instead.

Look for the seven white bars in the menu bar. During dictation, the Mac recording strip shows the microphone level and the icon of the app that will receive your text.

## Set up your Mac

Move through setup with **Weiter** (next) and **Zurück** (back). **Überspringen** skips to the overview. Reopen the guide from **Allgemein → Einrichtung öffnen**.

1. **Diktieren per Tastendruck**. Press the displayed combination or click the pictured keys. The feedback identifies the shortcut and its gesture. The microphone stays off. Expand **Tastenkürzel und Bedienung** to change the keys.
2. **Berechtigungen**. Allow the microphone for recording and Accessibility for inserting text into other apps. Expand **Mikrofon und Sprachen** to choose a device and spoken languages. **Systemstandard** follows the current system input. Refresh the list after connecting a new device.
3. **Spracherkennung wählen**. Choose **API** for a [cloud provider](ANBIETER.md) or **Lokal · Open Source** for a [downloadable model](LOKAL.md). A successful account check confirms access. Use actual dictation to check recognition. Cloud processing may incur charges.
4. **Dein erstes Diktat**. Hold **Zum Sprechen halten**, read “Hast du morgen Zeit für einen Kaffee?” or say your own sentence, then release. The result appears below the example and stays in setup. The chosen recognition service still processes your audio.
5. **In deiner Menüleiste**. Review text and audio retention. Set **Privatmodus** (private mode) and **Beim Anmelden starten** (launch at login) as needed. Choose **Whisperless öffnen**. After closing the window, use the waveform in the menu bar to reopen it or change settings.

## Choose what happens to your voice

| Control | Effect |
| --- | --- |
| **Audio & Sprache → Pegel testen** | Displays local microphone levels for up to 12 seconds. The app neither stores nor sends audio. |
| **Allgemein → Aufnahmeleiste → Vorschau** | Shows the recording strip for three seconds with simulated levels. The microphone stays off. |
| **Berechtigungen** | Shows microphone, Accessibility and optional Input Monitoring access. Returning to the window refreshes the status. The visible page also refreshes periodically. |
| **Anbieter** | Manages provider access and downloaded models. |
| **Audio & Sprache → Aufgabe** | Configures dictation, notes and meetings independently. Notes and meetings can use **Wie bei Diktaten** to follow dictation settings. |

A local speech model transcribes the completed recording on your Mac. A cloud route set to **Nach dem Diktat** sends audio after you finish. Press **Esc** during recording to cancel before transmission. **Live** sends audio while you speak on supported OpenAI routes. Canceling cannot recall transmitted audio. Meetings use completed recordings.

Private mode pauses automatic storage, statistics, context and learning. It leaves your selected recognition route in place. If audio must stay on your device, select a local route. Check the separate text processing choice before requesting a correction or summary. See [data and retention](DATEN.md).

## Dictate from any app on the Mac

**Übersicht** shows today's or all-time figures, the last seven days, active shortcuts and as many recent dictations as fit in the window. Follow a permission warning to the relevant setting. **Verlauf** opens the full history.

Under **Tastenkürzel**, choose **Halten** to hold and release, **Umschalten** to press once to start and again to stop, or **Kombiniert** to hold or double-tap for hands-free recording. Press again to end a hands-free recording. **Esc** cancels. A dictation lasts up to eight minutes.

| Default keys | Control | Available in |
| --- | --- | --- |
| ⌃ ⌥ 2 | **Diktieren** (dictate) | Standard |
| ⌃ ⌥ 1 | **Originalgetreu** (preserve wording) | **Erweitert** |
| ⌃ ⌥ 2 | **Intelligent korrigiert** (correct and format) | **Erweitert** |
| ⌃ ⌥ 3 | **KI-Prompt** (organize a prompt) | **Erweitert** |
| ⌃ ⌥ 4 | **Schnelle Notiz** (save to the inbox) | Both, initially off |

Switching **Erweitert** on or off preserves your bindings. Without a text model, the correction and prompt modes use local formatting. For single modifier keys, see [Mac shortcuts and permissions](MAC-SYSTEM.md).

The recording strip follows the active app. When Whisperless can confirm the target field, it inserts the text there. If the destination changes or writing is uncertain, open the draft from the menu bar. **Allgemein → Einfügefenster anzeigen** opens the destination picker when needed. [Mac integration](MAC-SYSTEM.md) explains how selection, focus and application-specific limits affect insertion.

**Allgemein → Automatisch kopieren** replaces your clipboard after a regular dictation. It starts off. Setup dictation, repeat transcriptions, direct notes, results held for review and private mode are excluded. Other apps can read clipboard contents.

## Use the GTK app on Windows and Linux

Enable **Allgemein → Im Hintergrund aktiv** to keep Whisperless running without a window. **Bei Anmeldung starten** controls launch at login separately. Open the app again to show the window. **Whisperless beenden** quits the background process too.

Select your microphone and per-task routes in **Audio & Sprache**, and manage credentials and local models in **Anbieter**. Enable **Tastenkürzel → Schnelle Notiz** for **Ctrl+Alt+4**. **Allgemein → Automatisch kopieren** controls automatic clipboard copies of regular dictations.

After global-shortcut dictation, the GTK app records the external field, caret position and text length at the end of recording. It does this without reading the field's contents. A detected change of session, window, field or editing state sends the result to **Übersicht** for review. A change preserving both length and caret position can go undetected.

On Hyprland, complete setup in the window first. Then use `whisperless-gtk --background` to start hidden. Choose one launch mechanism. The in-app setting requires a session that honors XDG autostart. See [Arch and Hyprland](ARCH-PAKET.md), [Linux](LINUX.md) and [Windows](WINDOWS.md).

## Find and reuse dictations

1. In **Verlauf**, use **⌘F** on Mac or **Ctrl+F** in GTK. Search the edited text, original transcript or app name.
2. Select **Neueste zuerst** or **Älteste zuerst** for newest or oldest first. Star an entry to keep it at the top. The right-hand month strip follows scrolling. Select a month under its year to jump there.
3. Select the shortened text to see **Details**. Use the pencil to edit it and **Kopieren** to copy the current version. **Als Notiz sichern** creates an independent note.
4. On Mac, choose **… → Archivieren**. In GTK, use the archive icon. Open the archive to restore an entry to history. Favorites and archived entries still follow the [retention period](DATEN.md).

## Write and summarize notes

In **Notizen**, search and filter by project on the left. Edit the title and text on the right. The date reflects the last edit. On Mac, the sort menu also selects a month. In GTK, the month picker and sort control sit above the list.

| Action | Mac | Windows and Linux |
| --- | --- | --- |
| New note | ⌘N | Ctrl+N |
| Search | ⌘F | Ctrl+F |
| Save now | ⌘S | Ctrl+S |

On Mac, dictate at the note editor's caret or select text to replace it. If the editor changes while processing, review the result before applying it.

Choose **Zusammenfassen** for the selection or the whole note. Under **Audio & Sprache → Notizen**, choose local bullet points or a connected text model. Local processing extracts sentences and possible tasks. A text model also enables **KI-Prompt**. Check the outgoing text and destination before sending. Review the draft, then choose **Kopieren** (copy), **Anhängen** (append) or **Als neue Notiz** (save separately).

GTK also offers local summaries and text models. [Meetings](MEETINGS.md) have their own list, analysis options and a separate action to save a note. For the visual conventions behind these controls, see the [design guide](DESIGN.md).
