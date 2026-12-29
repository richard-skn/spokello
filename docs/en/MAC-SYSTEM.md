# How Spokello integrates with macOS

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../MAC-SYSTEM.md)

For everyday dictation, put the caret in the destination field and hold **Control–Option–2**. The recording strip follows the active app. An app icon identifies the current application, but the field still has to pass a separate check before Spokello writes anything.

The Mac adapters handle audio capture, global shortcuts and insertion locally. The [speech and text providers](ANBIETER.md) you choose determine which audio and text can leave the device.

## Start with the menu bar

Choose the waveform to open the native menu. Its header shows the current activity and today's totals. Locking the Mac hides both. Pausing statistics or enabling private mode hides the figures. The menu also lets you change input devices, processing time, shortcut gestures and private mode, view current keys and select a project when available. A shortcut's individual gesture survives a change to the default.

Release a standalone Option or Fn key before clicking. Until the app detects the release, a click may count as a chord and discard the recording. During dictation, **Stop recording** processes the audio as if you had released the shortcut. **Cancel dictation** discards the current input. **Cancel processing** prevents insertion of a pending result. It cannot retract previously sent audio or undo a completed history write. These commands only affect the dictation for which you opened the menu.

If you leave setup to open another setting, choose **Continue setup** from the menu or sidebar to resume. **Ready** requires completed or explicitly skipped setup, microphone access, an available input, configured recognition and at least one successfully registered shortcut. Confirm actual recognition with **General → Open setup → Your first dictation**.

### Recover an unfinished dictation

The menu lists [temporary drafts](DATEN.md) by state and remaining time without showing the text. Each action checks the current state again.

| Menu item | What to do |
| --- | --- |
| **Dictation ready** | Open the draft, click the intended field and confirm **Insert here**. |
| **Insertion unconfirmed** | Inspect the field first. A write was already requested and the text may be there. Spokello never repeats that request automatically. |
| **Continue review** | Return to the open **Review dictation** editor. **Back** retains edits until expiry. **Choose destination** confirms the edited version for target selection. |

Other drafts wait in the menu while you review one. Their clocks keep running. Under **Shortcuts → Keep dictation ready**, choose 30 or 90 seconds, three minutes or five minutes. The default is 90 seconds. Up to five unopened drafts can wait. An additional draft displaces the oldest waiting one.

**General → Dictations → Insert in the original text field** is on by default, including after an upgrade. Position the caret before starting. You can then work in another app or a second window of the same app. Spokello rechecks the original window, field, text and selection. A direct [Accessibility write](https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue) leaves the other app in front. With **Paste via app menu**, Spokello may briefly activate the original window. If you have not clicked or typed in the meantime, it then tries to restore the window you were using. If the first window is hidden, minimized or cannot be verified, the draft stays in the menu bar.

**General → Dictations → Show insertion window** opens the destination picker when needed, except while another window is in front and the original field is pinned. It starts off. With the picker open, a click or app switch refreshes the proposed field. Events within 80 ms are grouped. Confirm the new destination explicitly. The picker returns to the menu after 14 seconds. A late error can stay visible for another 14 seconds. Reopening it or receiving an error never extends the draft's lifetime.

**Review uncertain corrections** controls uncertain rewrites separately. When this is off, Spokello uses the original wording, potentially with local formatting. A storage error remains visible and does not by itself force text review.

## Grant only the access you need

Choose **Set up dictation** during setup or at the top of **General → Permissions**. If a permission is missing, the same action is available in Overview and the menu bar. Spokello asks only for the access required by enabled shortcuts and skips existing grants. Confirm each request in macOS. Spokello never asks for your Mac password.

| Control | Purpose |
| --- | --- |
| **Microphone** | The first request is for recording. Denial stops setup. Trying again opens the microphone settings. Grant access there to continue automatically. |
| **Insert text** | Needed for an active shortcut that can insert into other apps. This can allow more than text insertion. Grant it only to an app you trust. |
| **Input Monitoring** | Only requested for notes-only configurations using individual modifier keys without insertion access. A normal shortcut such as ⌘X needs no monitoring. |

Setup advances when all required permissions are active. Cancel, leave the page, close the window or lock the screen to stop further requests. Existing grants remain in place. Each wait in System Settings lasts up to two minutes. **Manage** opens the settings after setup. Spokello does not need Full Disk Access.

If insertion access is missing, three steps appear below the text insertion row. A small window keeps the same instructions visible when System Settings opens. Use **+** to select Spokello. **After an update?** explains how to check the selected apps and replace a stale entry. The guide closes silently when macOS reports the required access.

The visible permissions page refreshes every two seconds. Spokello checks again when the window gains focus or the menu opens. After leaving a visible setup, permissions, settings or overview screen, a two-second poll can continue for up to two minutes. Closing the main window stops that poll. Losing insertion access clears temporary conversation links.

### If insertion stays blocked

On macOS 27.3 and later, a build with 27.3 SDK support can request the specific app that blocked dictation. Spokello holds its identifier in memory only, and skips it in private mode or for excluded apps. Access to another app is insufficient. If Spokello is missing, click **+**. If a menu opens, choose the option to select an app. Open **Applications**, select **Spokello.app** and click **Add**. This also works without a **Recently Requested** entry. If prompted, click **Choose Apps** and select the apps in which you want to dictate. When only a destination is missing, the guide points to the info button next to the existing entry. Confirm the selection in macOS. With **Ask First**, macOS may ask again. [Apple explains per-app access](https://support.apple.com/en-us/149699).

The shortcut checks the original app silently. Missing permission for a pinned recipient stops capture and shows a permission hint before microphone startup. Workflows that can still use another destination, a copy, a note or the insertion panel continue. When access prevents final insertion, the dictation stays available as a draft.

1. In **General → Permissions**, choose **Set up dictation** or **Manage**. In **Privacy & Security**, look for **System & App Protection Override** on macOS 27.3 or later, **Device Control & Data Access** on 27.2 or **Accessibility** on earlier releases.
2. If the entry is missing, click **+** below the list. If a menu opens, choose the option to select an app. Select the running **Spokello.app** in **Applications** or the folder shown in the guide. Click **Add** and confirm the desired destinations in macOS.
3. If Spokello is listed but still reports no access, save drafts, quit via **Quit Spokello** and reopen the installed copy. A [locally signed update](BUILD.md) can change the app's identity. If necessary and supported, remove only the trusted Spokello entry with **−**, re-add the same installed copy with **+** and confirm on the Mac.
4. Where macOS offers target-specific access, limit permission to the intended app and inspect the selection with the information button. The guide for macOS 27.3 and later points to **Privacy & Security → System & App Protection Override** and **Choose apps**. The exact controls depend on the installed system.
5. When macOS reports access, the menu offers **Test insertion…** for an empty field. Confirm the named destination and remove the sample text afterward. This action uses no microphone, speech model, conversation context or history. A focus change invalidates the previous approval. Individual apps can still refuse a write.

## Select a microphone

Before opening the microphone, Spokello checks the selected recognition route, known credential expiry and the syntax of language hints. A remote session starts while early audio is being buffered. A syntactically valid language hint can still be rejected by the service.

The [voice check](../../macOS/System/MacSpeechCheck.swift) runs once on the first five seconds of dictation. Weak input prompts the user to check the microphone. For audible input, SoundAnalysis looks for speech or whispering. If neither is detected, a three-second message explains that recording continues. Recording continues. The check uses the existing in-memory audio without creating a file or sending another request. The selected model still handles language identification. Inconclusive checks stay silent.

Under **Audio & Language**, **System default** follows the current macOS input. Selecting a specific device stores its unique identifier without changing the system default. The list updates on connection and disconnection. If the chosen device is missing, use the sidebar status to return to the picker. Configure speech routes for dictation, notes and meetings separately. Each provider uses its own [credential entry](DATEN.md).

**Test level** shows local input for up to 12 seconds. It sends no samples to the dictation engine. A late permission response cannot restart the meter after locking, closing or changing pages. A silent signal with a level of zero is a valid input. No arriving data is a different condition.

The [microphone adapter](../../macOS/System/MacMicrophone.swift) requires system permission and the app's `NSMicrophoneUsageDescription`. It starts and stops `AVCaptureSession` on a serial queue. `AVCaptureAudioDataOutput` supplies validated, headerless 24 kHz mono PCM with signed 16-bit little-endian samples. Received sample power drives at most 30 level updates per second.

- Initialization can continue after the start request. A lack of samples for six seconds during startup or two seconds during capture produces an error.
- The adapter watches for disconnection, interruptions, runtime failures and unexpected stops. For the system default it also listens for Core Audio input changes. It verifies the source before starting, every 500 ms and when stopping, even without that listener. A fixed selection does not follow a new system default.
- During capture the app checks microphone permission alongside the device and again before handing over the final block. Revocation cancels recording. Reprocessing an existing permitted recording needs no live microphone.
- Stopping drains outstanding valid blocks before returning. Missing data, a source change or an unresolved packet error prevents final processing. Canceling drops pending blocks. If Spokello learns that microphone access was revoked, it closes the packet buffer even if device setup is still pending. Both close the session and remove observers. Previously transmitted live audio cannot be recalled.

Only delivered samples and reported state changes can be checked. Under heavy load, AVFoundation may drop late blocks without a detectable interruption. If word endings disappear, check the selected device and system load.

[Meetings](MEETINGS.md) use the same microphone. From macOS 15.2 a single app's output can be added. Its identity stays fixed when focus moves. The display stays awake during recording only. Locking, sleeping or switching users discards the unsaved meeting.

## Configure global shortcuts

The default **Dictate** shortcut selects a writing style locally, such as a short message or a structured request. The model does not receive app identifiers or window titles as instructions. **Shortcuts → Advanced** exposes **Verbatim**, **Smart correction** and **AI prompt** individually. Existing bindings remain available. Assigning a disabled shortcut can enable it directly.

| Gesture | Operation |
| --- | --- |
| **Hold** | Hold to speak and release to finish. |
| **Toggle** | Press once to begin and once to end. |
| **Hybrid** | Hold normally or double-tap for hands-free recording, then press to finish. |

The [shortcut adapter](../../macOS/System/MacHotkeys.swift) checks normal combinations against known system assignments and requests exclusive registration. A changed set takes effect only after all new registrations succeed. Repeated key-down events without a release are ignored.

Until initial setup is completed, a shortcut returns to setup without opening the microphone. **Set up later** pauses this process. If setup was completed before, closing it allows normal dictation to continue. The first exercise only recognizes gestures. The spoken exercise needs its window active. Switching pages or losing focus cancels that recording and resets the gesture. Regular dictation continues across app changes.

### Single Option keys and Fn

Left or right Option and Fn use passive event monitors with the necessary system permission. A hold waits 150 ms to distinguish a single key from a combination or click. A short tap is reported on release. The original input passes through, so the Globe key may also trigger its system action. Use a combination with Control or Command if that interferes. Double-tap timing uses the actual key-down and key-up timestamps so microphone startup delays do not count as held input. Losing both permissions to observe single modifiers also cancels any pending second tap.

A combination cancels the pending single-key start. If the hold was already reported, cancellation applies only to that binding while recording. Processing that has already started continues. A dictation started by another binding can continue. Release all involved modifiers before the next single tap, including when both Option keys were down.

### Cancel with Escape

Escape is registered only while cancellation is available. While holding **⌃⌥1**, for instance, **⌃⌥Esc** can cancel without releasing the modifiers. Reserved system shortcuts such as **⌘⌥Esc** remain reserved. If exclusive Escape registration fails, a passive monitor may allow the target app to receive Escape as well. Secure keyboard entry and system shortcuts can prevent delivery.

On sleep, wake, lock or user switch, the adapter clears held keys, pending single-key starts and temporary Escape bindings. A delayed release cannot end a new dictation. Normal global bindings stay registered.

## Login, closing and locking

**Open at login** registers the main app through macOS login services only after you opt in. If approval is required, choose **Login Items** in System Settings. A recognized login launch starts in the menu bar with the main window closed. **⌘Q** quits the app.

Closing a window first saves pending note changes. A failed save keeps the window open. Otherwise Spokello discards the window contents and stops the local meter, setup recording and preview. Menu-bar actions, ordinary dictation and time-limited destination selection remain available. The hidden window retains no history or note list. Menu updates load settings, totals and projects as needed. Reopening reloads the lists and can restore a note selection. An older dictation cannot automatically populate the rebuilt editor even if text and caret match.

On a lock or user switch, Spokello covers the interface and dialogs and hides protected content and navigation from Accessibility. Unsaved note edits remain in the app until you return. Temporary dictation drafts and incomplete credential input are discarded. When the app starts while the session is reported locked or inactive or all displays are asleep, it defers opening the library and starting services until the session resumes. It stays in the background. The extra lock flag in the initial session snapshot is optional and may vary across macOS versions.

## How Spokello confirms a text field

[Target capture](../../macOS/System/MacTextTarget.swift) checks the active external window and focused editor using permitted Accessibility (AX) calls. It rejects recognized password fields, secure input, consoles and unsupported destinations. It records a local draft checksum and the selection. Automatic insertion excludes ambiguous ranges and drafts over 32,768 UTF-16 code units.

1. **With the original-field option off**, Spokello follows the active app during recording. Releasing the shortcut pins the recipient. A later change of focus cannot authorize a different editor. A background check runs roughly every 220 ms, including inside one app. Only one such check per dictation can be outstanding. If the editor is unchanged, the focus check does not reread its text. A new field gets a fresh selection and checksum without taking new conversation context. Late replies after cancellation, locking or completion are ignored.
2. **Before writing**, the app checks the target process and field again. With the option on, only the original field can receive a background write. When another window of the same app is active, both windows must still be listed by that app. Spokello checks the original field without reading text from the second window. If an inactive app reports only the original window or no focus, Spokello rechecks the retained AX objects and their ownership. A different field in the original window, an error or a timeout blocks insertion. An original selection may be replaced in an unchanged target. A selection in a new field or previously dispatched context for another recipient requires confirmation.
3. **At the write boundary**, it compares the process IDs of field and window, the AX objects, web document, selection, draft, field role, identifier, DOM identifier, placeholder, description and title. A change of recipient in a reused editor invalidates the old destination even after confirmation. After checking the recipient, the adapter [reads text and selection together](https://developer.apple.com/documentation/applicationservices/1462051-axuielementcopymultipleattribute) where supported. A change in the [key or mouse press counters](https://developer.apple.com/documentation/coregraphics/cgeventsource/counterforeventtype%28_%3Aeventtype%3A%29) since release stops automatic insertion while the destination window is in front. This comparison needs no key values or coordinates. For a manual insertion it starts with the action. Releases and pointer motion alone do not count. The final check and the write are separate operations in another app. Identical reported properties or silent changes after the last reply can hide a switch. A late change in an initially empty field can still be overwritten.
4. **After a write**, Spokello checks the complete expected content. Existing matching text at the caret alone is insufficient. A delayed editor update can leave insertion unconfirmed. Check the result yourself before trying again.

### Field and selection checks

Spokello reads enabled, editable, protected and focused state before reading identifying labels. It batches independent attributes when supported and validates each returned value. It retrieves an ambiguous placeholder response separately or falls back to individual queries when batch access is unavailable. Results are not carried forward as evidence for a later write.

Unsupported optional attributes may be absent. Protection errors, timeouts and contradictory replies block insertion. Some AppKit editors advertise `AXIdentifier` and `AXDescription` but return `AXError.failure` without values. Spokello treats only these two missing labels on text, search and combo box controls as unset. This exception never applies to protection, selection or establishing that a field is absent.

If an editor supplies a list of selected ranges, it must contain exactly one range. It must agree with the primary selection if present. Otherwise the single range can supply the selection. The full `AXValue` must agree with the reported UTF-16 length. An empty field must explicitly return empty text. For a nonempty value, a second readable text range must match if supplied. A conflicting value of the same length still fails. If `AXValue` is absent, only a readable range matching a positive reported length is accepted.

The adapter asks whether an attribute is writable at runtime. It generally prefers `AXSelectedText` to insert at the caret. An empty field in the background may lose its caret, so a writable whole value takes priority there. A whole-value write is permitted only for an empty or fully selected field. Direct AX writes require no clipboard or simulated keystrokes. Reading and writing are separate system calls. A change between them or consistently stale editor values can still escape detection.

The [recording strip](DESIGN.md) keeps showing levels or processing feedback while focus changes. VoiceOver distinguishes **Destination** (confirmed target) from **no target field yet**. A question mark means no app could be identified. Notes have their own icon. With multiple screens and a visible strip, window bounds are refreshed for local placement even when the same target window moves. The strip repositions when a display is connected or removed or when macOS reports a work area change. With one display it stops polling window bounds. These measurements never grant permission to insert.

## Browsers and other editors

In Zen and other browsers, focus the address bar, a search box with suggestions or a web editor. Dictate and wait for insertion. A selection will be replaced. Submit the search or message yourself.

Spokello follows up to four explicit focus links in the same process and window. For static text it can check an editable ancestor or the direct parent. An indirectly identified editor must confirm focus. A group must also be enabled and explicitly editable. Controls outside web documents in recognized browsers provide no conversation context or document identity. An identified browser search or combo box alone can accept input despite a generic window title.

If the editor cannot report all text or selection details, choose **Dictation ready → Insert here** to authorize one menu paste. Spokello compares the information it can obtain again before inserting. Unreported changes cannot be detected. This path cannot provide context, run an insertion test or retry an unconfirmed draft. With no complete readback, **Insertion unconfirmed** remains available. Check the field. If no reliable target or command is available, choose **Copy** and paste manually with **⌘V**. This replaces the previous clipboard contents.

## ChatGPT, Codex and Claude

The Codex web editor can expose an empty paragraph as one line feed with the caret at offset zero. Spokello checks the exact original value and selection before writing. Only for this placeholder in `com.openai.codex` does it expect the first edit to replace the line feed. Other newlines and existing drafts remain subject to the usual checks.

The Mac clients have additional focus checks. If the app exposes a group or web area, Spokello follows only an explicit focus link. Focused static text can lead directly to its parent editor. If the app explicitly reports no focused element, its active window may name one. In each case, the multiline editor must belong to the same process and window and confirm focus. Spokello never scans for an alternative field. Even after it activates the original window, the editor itself must confirm focus.

When following focus, it checks for an app change before opening a live connection. An eligible Electron app may be asked to expose its accessibility tree through `AXManualAccessibility`, including after a last-minute focus change before release. Once successful, the request is not repeated for consecutive queries to that process. This cannot grant macOS permission.

A generic window title alone does not force confirmation for these verified multiline chat fields. If both selection attributes are absent at capture, Spokello requires confirmed focus, an explicitly empty value and a reported length of zero to infer a caret at the beginning. A direct background write can tolerate a missing selection only if the editor’s value and length still confirm an empty field. Other ambiguous chat windows still require confirmation.

### Menu paste and clipboard behavior

**General → Dictations → Paste via app menu** starts on. Spokello first tries the verified app's Paste command in these chat fields, recognized browsers including Zen and web editors. Other editors prefer direct AX insertion. Menu paste is available when direct insertion cannot replace just the selection or you explicitly retry an unconfirmed draft. Automatic insertion never borrows the clipboard for a result marked sensitive. Private mode and app exclusions disable this route. The temporary menu paste is independent of clipboard recovery and **Copy after successful insertion too**.

Some editors acknowledge a background write but leave the text unchanged. With a pinned destination, Spokello therefore prefers the Paste command in chat fields, browsers and web editors. It briefly waits for shortcut release. A new key press, click or an ongoing drag prevents the switch. When a different window of the same app is active, Spokello requests the exact window it captured. [macOS may decline activation](https://developer.apple.com/documentation/macos-release-notes/appkit-release-notes-for-macos-14).

If the editor hides its selection in the background, the text and length must still match. Before pasting, Spokello must confirm the same active window, field, document identity, text and selection. It checks focus for up to 550 ms. If the menu command is unavailable, Spokello can write directly only before any write attempt and after rechecking the active field. If confirmation is delayed, Spokello checks the field again without repeating the write. A new click or key press prevents any subsequent switch back.

The menu action requires confirmed field focus. If AX attributes are not directly writable, the editor must also report that it is enabled and editable. In the active destination window an explicit lack of focus blocks both routes. The Paste command must belong to the same process, carry the standard **⌘V** shortcut and be enabled before execution. It may become enabled only after text reaches the clipboard. A connection failure or contradictory field information blocks insertion.

The [menu adapter](../../macOS/System/MacMenuPaste.swift) briefly uses the local clipboard with `currentHostOnly`. It checks a random identifier and change counter before invoking the command and again before restoring prior contents. Protected or incompletely readable clipboard formats prevent this route. After approximately 400 ms, it attempts to restore the original contents if nothing else has changed. It also attempts restoration when locking or quitting normally.

**Other apps can read this temporary text.** A crash or forced quit can leave it behind. Before invoking Paste, an error can lead to a fully revalidated AX write. After dispatching any write, the app makes no automatic second attempt.

For direct AX input to an empty chat field **inside a web document**, the writable whole value takes priority. This accommodates editors that can ignore a write to an empty selection. A silent change after the last check can still be lost. A partially selected draft or a caret inside existing text never authorizes replacing the whole field.

If a regular dictation cannot be inserted or verified, Spokello tries to [copy the text to the clipboard](DATEN.md#drafts-and-clipboard). The clipboard icon confirms a successful copy without an error animation. [History](UEBERGABE.md) records whether insertion was verified separately. Check the field before using ⌘V. A newer copy takes priority. Spokello uses the change counter to distinguish its own temporary menu paste.

For a verifiable write, one background task reads the destination field immediately. If necessary, it checks again at 20, 50, 90, 140, 230, 360, 510, 640 and 810 ms from the start of verification. It skips missed checks, stops on confirmation and ignores replies after 950 ms. Under load the app may take longer to show the result. After a write, Spokello can still check the pinned field after a click or key press. New input in the active destination window requires a matching reported length and the entire expected value. An identical selection replacement cannot be confirmed in that case. A different destination or a protected field blocks confirmation. The entire result must match. A caret move or matching prefix alone cannot confirm a paste. No automatic second write follows. History and statistics refresh afterwards unless the app locks or quits.

After an unconfirmed write, selecting a target again compares its current content with the complete dictation. If it already contains the text, direct repetition in that field is blocked. Other empty fields remain available. Different formatting, partial text, late updates and manual copies can defeat this duplicate check.

## Terminal input always requires confirmation

Spokello never automatically writes into a recognized console. Terminal, iTerm2, Ghostty, kitty, Alacritty, WezTerm and Warp may offer a **single-line** paste when menu insertion is enabled and an unprotected input region is identifiable.

1. Open **Dictation ready** in the menu bar and check the destination. If the proposed text differs from the recognized wording, review it first. **Compare original** compares both versions and **Use original** restores the original when available.
2. **Back** keeps edits without approving them. **Choose destination** approves the displayed version for target selection.
3. **Insert here** authorizes one Paste command for the same process, window and region. Spokello briefly uses the clipboard. It never reads terminal contents or sends Return or any other keystroke. Inspect the line before running it.

The picker also recognizes explicitly labeled terminal inputs in other apps, including embedded xterm fields. It checks identifiers and labels, including the `xterm-helper-textarea` class. An unlabeled terminal can look like an ordinary text field. Check what the active command will do with pasted text, especially before pasting multiple lines manually.

Standard dictation in a recognized terminal app uses the recognized wording without AI correction. For natural language, clear parallel requirements can be separated locally with a bullet on the same line. This never turns multiline input into an eligible command.

Multiple lines, control characters, invisible format characters and text exceeding 8,192 UTF-8 bytes are excluded. Terminal paste is unavailable during setup exercises, after an unconfirmed write, in private mode or for excluded apps. An individual terminal may lack an accessible menu or a sufficiently identifiable input region.

## Save a note when no text field exists

**No field? Save as note** applies only to shortcuts configured for it. At the start, Spokello requires a normal front window with positive evidence that focus is outside an editor. It accepts an explicit `AXError.noValue` for the focused element or a clearly focused button, checkbox, radio button or disclosure triangle outside an editor. This check needs no field contents.

Before saving, the app rechecks process, window, focus and a fingerprint of the title, document reference and control metadata. Protected or ambiguous fields, generic chat titles, missing permissions, unsupported focus queries and timeouts prevent automatic note creation. The dictation remains available for destination selection. A switch away and back to the identical state between the two checks can go unnoticed.

## Limit conversation context

**Privacy → Improve recognition → Use the current conversation** starts off. In private mode, for excluded apps or without active text correction, the excerpt is disabled. Safety checks of the focused draft still protect against writing to the wrong field.

With permission, the selected text provider can receive up to 480 filtered characters around the selection. A separate spelling option can include up to six terms from visible messages in clearly identified ChatGPT or Claude web conversations within that limit. Those words may be someone else’s. The excerpt never travels in file or live speech requests. Spokello takes no screenshots and does not scan other windows. See [provider routing](ANBIETER.md) and [data handling](UEBERGABE.md).

Field identifiers help validate the editor and identify an eligible message list. Document fingerprints use the app and document reference. Web and chat interfaces exclude local startup files. Only direct HTTPS conversation paths under `chatgpt.com/c/`, `chat.openai.com/c/` or `claude.ai/chat/` with a conversation identifier qualify for web conversation identity. A conversation fingerprint alone cannot establish a customer project.

When the [dictation controller](../../macOS/App/Dictation.swift) detects a destination change, the core drops unsent hints and removes the previous app and project association from a pending save. It cannot withdraw sent context or rewrite a completed save. A new recipient after context was used requires confirmation. Setup dictation, repeat recognition and the built-in note editor never follow external focus. Verification of the inserted text does not teach the app subsequent corrections.
