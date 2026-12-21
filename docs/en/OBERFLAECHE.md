# Use Spokello on the desktop

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../OBERFLAECHE.md)

To dictate on a Mac, place the cursor in a text field, hold **Control–Option–2**, speak, then release the keys. Check the result before sending it. To save a thought without opening another app, enable **Quick note** and use **Control–Option–4** instead.

Look for the seven white bars in the menu bar. During dictation, the Mac recording strip shows the microphone level and the icon of the app that will receive your text.

## Set up your Mac

Move through setup with **Continue** and **Back**. Choose **Skip** to go straight to Overview. Reopen the guide from **General → Open setup**.

1. **Dictate with a shortcut**. Press the displayed combination or click the pictured keys. The feedback identifies the shortcut and its gesture. The microphone stays off. Expand **Shortcuts and controls** to change the keys.
2. **Permissions**. Allow the microphone for recording and Accessibility for inserting text into other apps. Expand **Microphone and languages** to choose a device and spoken languages. **System default** follows the current system input. Refresh the list after connecting a new device.
3. **Choose speech recognition**. Choose **API** for a [cloud provider](ANBIETER.md) or **Local · Open source** for a [downloadable model](LOKAL.md). A successful account check confirms access. Use actual dictation to check recognition. Cloud processing may incur charges.
4. **Your first dictation**. Hold **Hold to speak**, read “Do you have time for coffee tomorrow?” or say your own sentence, then release. The result appears below the example and stays in setup. The chosen recognition service still processes your audio.
5. **In your menu bar**. Review text and audio retention. Set **Private mode** and **Open at login** (launch at login) as needed. Choose **Open Spokello**. After closing the window, use the waveform in the menu bar to reopen it or change settings.

## Choose what happens to your voice

| Control | Effect |
| --- | --- |
| **Audio & Language → Test level** | Displays local microphone levels for up to 12 seconds. The app neither stores nor sends audio. |
| **General → Recording bar → Preview** | Shows the recording strip for three seconds with simulated levels. The microphone stays off. |
| **Permissions** | Shows microphone, Accessibility and optional Input Monitoring access. Returning to the window refreshes the status. The visible page also refreshes periodically. |
| **Providers** | Manages provider access and downloaded models. |
| **Audio & Language → Task** | Configures dictation, notes and meetings independently. Notes and meetings can use **Same as dictation** to follow dictation settings. |

The [dictionary](WOERTERBUCH.md) lets you add and test your preferred spellings. A voluntary typing test can adjust the comparison speed for estimated time saved. History shows the delivery result and the original wording where available.

A local speech model transcribes the completed recording on your Mac. A cloud route set to **After dictation** sends audio after you finish. Press **Esc** during recording to cancel before transmission. **Live** sends audio while you speak on supported OpenAI routes. Canceling cannot recall transmitted audio. Meetings use completed recordings.

Private mode pauses automatic storage, statistics, context and learning. It leaves your selected recognition route in place. If audio must stay on your device, select a local route. Check the separate text processing choice before requesting a correction or summary. See [data and retention](DATEN.md).

## Dictate from any app on the Mac

**Overview** shows today's or all-time figures, the last seven days, active shortcuts and as many recent dictations as fit in the window. Follow a permission warning to the relevant setting. **History** opens the full history.

Under **Shortcuts**, choose **Hold** to hold and release, **Toggle** to press once to start and again to stop, or **Hybrid** to hold or double-tap for hands-free recording. Press again to end a hands-free recording. **Esc** cancels. A dictation lasts up to eight minutes.

| Default keys | Control | Available in |
| --- | --- | --- |
| ⌃ ⌥ 2 | **Dictate** | Standard |
| ⌃ ⌥ 1 | **Verbatim** (preserve wording) | **Advanced** |
| ⌃ ⌥ 2 | **Smart correction** (correct and format) | **Advanced** |
| ⌃ ⌥ 3 | **AI prompt** (organize a prompt) | **Advanced** |
| ⌃ ⌥ 4 | **Quick note** (save to the inbox) | Both, initially off |

Switching **Advanced** on or off preserves your bindings. Without a text model, the correction and prompt modes use local formatting. For single modifier keys, see [Mac shortcuts and permissions](MAC-SYSTEM.md).

The recording strip shows the destination app. **General → Dictations → Insert in the original text field** is on by default. The first field remains the destination when you switch apps. When Spokello can confirm the target field, it inserts the text there. If the destination changes or writing is uncertain, open the draft from the menu bar. **General → Show insertion window** opens the destination picker when needed while the target app is in front. [Mac integration](MAC-SYSTEM.md) explains how selection, focus and application-specific limits affect insertion.

**General → Copy automatically** replaces your clipboard after a regular dictation. It starts off. Setup dictation, repeat transcriptions, direct notes, results held for review, detected secrets and private mode are excluded. Other apps can read clipboard contents.

## Use the GTK app on Windows and Linux

Enable **General → Run in the background** to keep Spokello running without a window. **Start at login** controls launch at login separately. Open the app again to show the window. **Quit Spokello** quits the background process too.

Select your microphone and per-task routes in **Audio & Language**, and manage credentials and local models in **Providers**. Enable **Shortcuts → Quick note** for **Ctrl+Alt+4**. **General → Copy automatically** controls automatic clipboard copies of regular dictations.

The GTK app checks session and field for shortcut dictation. Linux checks caret and text length without reading the draft. On Windows, **Insert in the original text field** keeps the initial destination across app switches. Spokello checks it again at release, compares text in supported standard controls and verifies the result. A clearly identified, empty chat composer may also support UI Automation. If verification fails, review the draft in **Overview**. [Insertion and recovery](UEBERGABE.md)

On Hyprland, complete setup in the window first. Then use `whisperless-gtk --background` to start hidden. Choose one launch mechanism. The in-app setting requires a session that honors XDG autostart. See [Arch and Hyprland](ARCH-PAKET.md), [Linux](LINUX.md) and [Windows](WINDOWS.md).

## Find and reuse dictations

**Overview → Copy last dictation** retrieves the latest eligible text. Up to three eligible texts appear below as space permits. Each copy button retrieves the full current text of its row. Archived, deleted and failed dictations are skipped. Durations under an hour include any remaining seconds. Select **AI apps** to filter confirmed insertions by destination. See [recovery and diagnostics](UEBERGABE.md#when-a-live-dictation-fails) for failed attempts.

1. In **History**, use **⌘F** on Mac or **Ctrl+F** in GTK. Search the edited text, original transcript or app name.
2. Select **Newest first** or **Oldest first** for newest or oldest first. Star an entry to keep it at the top. The right-hand month strip follows scrolling. Select a month under its year to jump there.
3. Select the shortened text to see **Details**. Use the pencil to edit it and **Copy** to copy the current version. **Save as note** creates an independent note.
4. On Mac, choose **… → Archive**. In GTK, use the archive icon. Open the archive to restore an entry to history. Favorites and archived entries still follow the [retention period](DATEN.md).

## Write and summarize notes

In **Notes**, search and filter by project on the left. Edit the title and text on the right. Both wrap to fit the window, with internal scrolling for long content. The date reflects the last edit. On Mac, the sort menu also selects a month. In GTK, the month picker and sort control sit above the list.

| Action | Mac | Windows and Linux |
| --- | --- | --- |
| New note | ⌘N | Ctrl+N |
| Search | ⌘F | Ctrl+F |
| Save now | ⌘S | Ctrl+S |

Use **Quick note** to capture a separate note or dictate at the caret in the open note body. On Mac, you can also replace selected text. Undo stays within the current note after switching. On Windows and Linux, place the caret in the body with no selection. If focus, note, text or caret changes, review the draft in **Overview**. If you switch views before a queued shortcut takes effect, you may need to start dictation again.

In standard and corrected modes, the editor can add a space at a word boundary. Dictate “world” before the period in `Hello.` to get `Hello world.` in the editor. The editor keeps existing spacing within words, before the suffix in `a.txt` and inside `5.50`. Raw and prompt modes add no automatic spaces.

Choose **Summarize** for the selection or the whole note. Under **Audio & Language → Notes**, choose local bullet points or a connected text model. Local processing extracts sentences and possible tasks. A text model also enables **AI prompt**. Check the outgoing text and destination before sending. Review the draft, then choose **Copy**, **Append** or **As new note** (save separately).

GTK also offers local summaries and text models. [Meetings](MEETINGS.md) have their own list, analysis options and a separate action to save a note. For the visual conventions behind these controls, see the [design guide](DESIGN.md).
