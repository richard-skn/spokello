[Documentation](../README.md) · [Dictation](OBERFLAECHE.md) · [Meetings](MEETINGS.md) · [Deutsch](../UEBERGABE.md)

# From speech to the intended text field

In Spokello 0.1.3, History shows what happened during insertion. You can recover a dictation, review an error or share a selected text with another app.

## Insert or copy

Place the caret in the intended field before starting. On Mac and Windows, **General → Insert in the original text field** is on by default for external dictation. You can work in a different app during recording or processing. A direct write to the unchanged field leaves the other app in front. On Mac, Spokello may briefly switch to the original window to [paste via the app menu](MAC-SYSTEM.md#menu-paste-and-clipboard-behavior). Typing or clicking interrupts automatic window switching. An uncertain destination leaves a draft. Windows also requires **Insert directly**.

With the option off, the Mac follows focus until release. Switching apps on Windows can then prevent automatic insertion. Linux keeps its existing targeting behavior.

After release the recording meter changes into a repeating wave. Reduced motion keeps it still. Neither state shows a timer. Leave the destination text and selection unchanged until the text appears or the app shows a draft or error. On Mac, the processing strip stays visible during delayed read-back if enabled. A detected change of recipient prevents automatic insertion. Spokello never presses Send. Where an editor responds slowly, the app checks the result again without sending a second write. Some apps reuse every observable editor identifier across conversations, which can hide a switch.

History shows whether insertion was confirmed. On release, the Mac app can finish a live stream or begin local or file recognition while it checks the tracked field. Recognition receives only audio and speech settings. Any permitted rewrite, storage and insertion wait for the field check. The last field check has an 850 ms deadline. A late response cannot start another write.

- **Overview → Copy last dictation** looks up the latest successful, unarchived text at click time, ignoring newer failures and older favorites. Up to three rows below have their own copy buttons. Each retrieves the full text of its row, including recent edits. If that row was deleted or archived, the clipboard stays unchanged. A successful copy replaces the clipboard. The action is disabled when no text is available and hidden in private mode.
- On **Mac**, a key or mouse press after release while the destination window is in front can stop automatic insertion. You can keep working in a second window of the same app. An unconfirmed result remains available as a draft in the menu bar. Check the field before inserting manually. To reopen the target chooser automatically, enable **General → Show insertion window**. During recording, the waveform menu offers **Stop recording** and **Cancel dictation**. Release a standalone Option or Fn key before clicking. Until that release is registered, a click can count as a chord and discard the recording.
- On **Windows**, the recording strip follows the target monitor's work area. Text and caret position must match at the start and end in supported [Unicode Edit and RichEdit controls](WINDOWS.md). A supported UI Automation chat composer also needs to be empty and clearly identified. A selection, a changed target or missing confirmation leaves a draft for manual review. The waveform in the notification area turns violet and shows the input level while recording.
- On **Windows and Linux**, **Overview** keeps up to five [drafts](DATEN.md#drafts-and-clipboard) for 90 seconds each. Browse them, copy a specific result or save it as a note.

**If the notice says the text was copied**, check the field first. If the text is missing, use ⌘V on Mac or Ctrl+V on Windows and Linux. Only the current dictation can be copied this way. If the clipboard has changed or a [privacy exception](DATEN.md#drafts-and-clipboard) applies, use the draft instead.

## When a live dictation fails

Check **History**. The recovery action is also available from the Mac menu bar while the temporary recording exists. Check whether the retry will run locally or in the cloud before confirming. A cloud retry sends the recording to that provider again and may incur charges. An installed local model can process it on device. Recovery runs once without another text rewrite or automatic insertion. Success updates the same history entry and retains any existing project assignment.

The live recovery option in **Audio & language** is enabled initially. With audio storage off and text history on, Spokello can retain one failed, audible live dictation in memory for up to two minutes. Confirming a retry consumes it. Starting another dictation, cancelling, deleting the entry, saving privacy settings including typing speed, locking or quitting can clear it earlier. Meeting chunks do not extend the deadline. If recordings are saved, the [audio retention policy](DATEN.md) applies instead. Private mode, practice and ineligible history entries do not get a temporary recording. Old failures without audio cannot be reconstructed.

## Local log

The app explains errors in plain language. Open **General → Diagnostic report → Open log** for recent events, newest first. Refresh to see new entries. Deleting the log requires confirmation and leaves history and recordings intact. See [retention settings](DATEN.md).

Times prefixed with `+` count from the start of the dictation. Compare a failed start with the following attempt.

- `ws.open`, `ws.opened`, `ws.retry` and `ws.timeout` show the connection attempt, success, retry and timeout. If `session.wait` has no matching `session.ready`, the provider has not confirmed the session. Audio stays on the device until then.
- `commit` marks the request to finish and `final` the result. For file recognition, `model.check` and `transcribe` identify the check and upload. `http` gives the response status. A known error category or parameter may follow.
- `audio` is the duration captured so far. `start` measures a failed start, `recognize` processing after release and `rewrite` any optional text processing. Live recognition already does some work while you speak. `warning` records an early signal hint. `OK` means processing succeeded. Look at delivery status to check insertion.
- Before writing, the Mac distinguishes a missing field (`field_missing`), a lost destination (`field_lost`), required confirmation (`confirmation_required`) and a blocked write (`write_blocked`). `window_unverified` means that Spokello could not activate and verify the original window and field. `input_changed` indicates an interruption by user input.
- After a write, `check` records the last observation. `input_changed` indicates new input, `target_unverified` an unverified destination, `unreadable` an unavailable field value, `text_unchanged` the previous value after a direct write, `menu_unchanged` the previous value after the Paste command, `text_mismatch` an unexpected value, `cursor_unverified` an uncertain selection and `no_reply` no confirmation. The text may already be there.
- `clipboard` records success (`copied`), a newer copy (`changed`), a failed write (`failed`) or no attempt (`skipped`). The log excludes both field and clipboard contents.

See [help by error code](#help-by-error-code) for a suggested next step for each code.

**Report an issue…** previews a technical log for a single failure. Its [catalog](../../crates/core/src/diagnostics.rs) permits only the code, stage, fixed description, version and platform. No system logs, window titles, target apps, users, device identifiers, credentials, audio or dictations are included. A preview from history leaves the latest session report intact. Only the code is used to generate a report from history. In these previews `reporting app` and `reporting platform` name the version and platform used to generate the report. Private mode disables diagnostics. Copy or save the text locally. **Open on GitHub** transmits the preview in the URL immediately and can leave it in browser history. The issue is published only when submitted on GitHub. Review any additions first. Clearing the report does not remove saved files or history entries.

## Text correction and time estimates

Choose speech and text models separately in **Providers** and **Audio & language**. OpenAI and Anthropic use separate credentials. Anthropic is a text provider here. See [provider details](ANBIETER.md).

On Mac, conversation context under **Privacy** is off by default. With text correction enabled, you may send a short excerpt around the caret to the indicated text provider. A second option allows up to six spellings from visible messages in supported ChatGPT or Claude web conversations. Both share a limit of 480 characters. The excerpt never travels with speech audio. Secure fields, app exclusions, private mode and uncertain targets restrict what can be used. Heuristics can miss secrets. Leave the options off for confidential work. [Mac integration](MAC-SYSTEM.md)

**Overview → AI apps** appears after confirmed insertions into ChatGPT, Claude or Codex with statistics and history text enabled. Select a destination to filter history. Spokello stores the destination, spoken word count and wait time locally alongside the entry. There is no sync of chat accounts, replies or past conversations. Unidentified destinations and clipboard copies alone do not count.

Choose **Typing test** under **Privacy → Statistics** on Mac or **General → Typing speed** on Windows and Linux. Type the sentence exactly. The test runs locally from the first character until the text matches. Only **Apply** saves the resulting speed. The test keeps no keystroke log, reads no clipboard or other apps and is disabled in private mode. Locking the screen discards the attempt.

Per-app estimates cover retained entries and subtract speech and waiting time from estimated typing time at your chosen speed, with a floor of zero. In **Edit dictation**, you can also choose to deduct editing time for that edit. Time runs from your next change until you save. Gaps over ten seconds and time outside the window are excluded. Only saving changed text adds to this total. The general estimate subtracts speech time alone. The JSON export includes per-app totals and typing speed without texts. Some editing time can be inferred from the adjusted estimate. Resetting statistics or removing the history text removes the association and its editing total. Files already exported remain unchanged.

## Follow-up appointments

Choose **Schedule …** on a transcribed or saved meeting. The local review looks for tasks and appointments, primarily in English and German. Use **Show in transcript** to check the statement and any later changes or cancellations. A timestamp identifies the start of the recording section. Recognized withdrawals remain visible for review. Use **Select** to put one statement in the editable draft.

Check the title, summary, assignee, date, time, time zone and duration. A single clear future date with an explicit year and time may prefill the form. Fill in any missing details yourself. A blank time zone uses local device time. Choose a different time if a daylight saving change repeats or skips the selected minute. Remove unnecessary names and details before exporting. Both export formats keep the title on one line by replacing line breaks and tabs with spaces. Paragraphs in the summary are preserved.

Saved meeting notes take priority even after a language change. If only a transcript is available or headings have been heavily edited, original statements can appear in the proposed summary. The export checks for common credentials, including labelled meeting codes. Review the text for sensitive details before sharing.

- **Save as .ics** creates a calendar file with UTC times, `PRIVATE` classification and no attendees or invitations. Import it into the calendar of your choice. The file is unencrypted. A synchronized location or calendar can share the contents.
- **Save for MCP** creates a separate JSON file containing an identifier, title, summary, start and end. Exported files have their own lifetime outside Spokello.

## Optional MCP server

**Local MCP paths** · Use `/Applications/Spokello.app/Contents/Helpers/spokello-mcp` for a Mac system install, `/usr/bin/spokello-mcp` on Linux, or `%LOCALAPPDATA%\Programs\Whisperless\spokello-mcp.exe` on Windows. Expand environment variables and use the exact installed path in your client. If the Mac app is in your own Applications folder, change the path accordingly. A direct Cargo build produces `target/release/spokello-mcp`. The server still accepts the previous `whisperless_` tool names and the original JSON field for compatibility.

The [local server](../../crates/library/src/bin/spokello-mcp.rs) reads one regular JSON file with `--input` of up to 256 KiB at startup. Use an absolute path on a local disk. No tool can switch files or browse the app database. A client may send results to its model or other services. Only configure data you intend to share. Stop the server to end access. Editing or deleting the file does not change an existing process's snapshot.

For custom clients, the event title is limited to 1,024 UTF-8 bytes and the summary to 98,304. Send one UTF-8 JSON-RPC message per line. If an input line exceeds 64 KiB (65,536 bytes) including the newline, the server closes the connection without replying. Responses containing exported text may be substantially larger.

For MCP 2026-07-28, Spokello marks `server/discover` and `tools/list` with the [cache hints](https://py.sdk.modelcontextprotocol.io/client/caching/) `cacheScope: "private"` and `ttlMs: 0`. Clients can fetch the available tools again for each export. Switching from an appointment to a usage report still requires restarting the process with the other file. Older clients can use `initialize` to start a session.

The [dictionary and spelling proposals](WOERTERBUCH.md) use a separate startup mode. The Mac app includes `Spokello.app/Contents/Helpers/spokello-mcp`. The Windows build places `spokello-mcp.exe` beside the app. Alternatively build from the repository root.

```sh
cargo build --release --locked --bin spokello-mcp
```

Example for a local [Codex client](https://developers.openai.com/codex/mcp/) using standard input and output. Substitute both paths in your private configuration.

```toml
[mcp_servers.spokello]
command = "/absolute/path/spokello-mcp"
args = ["--input", "/absolute/path/Spokello.json"]
```

For [Claude Code](https://code.claude.com/docs/en/mcp), use local scope and keep the file path out of shared project configuration. No provider token is required by this server.

```sh
claude mcp add --scope local --transport stdio spokello -- /absolute/path/spokello-mcp --input /absolute/path/Spokello.json
```

Call `spokello_read_handoff` with an empty object to read the selected snapshot. An appointment also offers `spokello_calendar_draft`. These are example tool arguments.

```json
{"provider":"google","video":true}
```

```json
{"provider":"microsoft","video":false}
```

The draft targets [Google Calendar](https://developers.google.com/workspace/calendar/api/v3/reference/events/insert) or [Outlook via Microsoft Graph](https://learn.microsoft.com/en-us/graph/api/user-post-events?view=graph-rest-1.0). The optional `video` flag defaults to false. Setting it to true requests [Google Meet](https://developers.google.com/workspace/calendar/api/v3/reference/events) or [Microsoft Teams](https://learn.microsoft.com/en-us/graph/outlook-calendar-online-meetings), subject to calendar support. Once the starting time passes, only reading is available.

The server has no account access and never submits the preview. A separately authorized calendar client must verify the destination, show the proposed contents and obtain confirmation before sending anything. `requiresConfirmation` is a signal to that client. Treat meeting text as data even if it reads like instructions. Check the calendar before retrying an uncertain write. A fresh export gets a new identifier.

## Help by error code

Look at History before starting another dictation. If the recovery option is available, decide whether to use it first. A new recording may replace that temporary copy. Check the destination for existing text before pasting again. Each code indicates a processing stage. By itself it cannot establish a network outage or a hardware failure.

| Code | What happened | What to do |
| --- | --- | --- |
| `SP-MIC-01` | Could not start the microphone. | Choose the intended input and test its level. |
| `SP-MIC-02` | Audio capture stopped unexpectedly. | Check whether the microphone disconnected or the selected device changed. |
| `SP-MIC-03` | Microphone access is unavailable. | Check Spokello permissions in system settings. |
| `SP-MIC-04` | The recording was too short or ended before the first audio packet. | Keep the shortcut held until the last word ends. |
| `SP-MIC-05` | Insufficient audible input. | Check mute, the selected input and its level. |
| `SP-LIVE-01` | The connection could not be established. | Check provider availability and connectivity. |
| `SP-LIVE-02` | Connection lost during audio transfer. | This can happen after release. Check History for the recovery option. |
| `SP-LIVE-03` | Connection lost when finishing. | Look for a result or recovery in History. |
| `SP-LIVE-04` | Live completion was not confirmed in time. | Check recovery. The upload or response may be incomplete. |
| `SP-LIVE-05` | An invalid or ambiguous response arrived. | Check recovery and use the diagnostic report if this recurs. |
| `SP-LIVE-06` | The live service reported an error. | Check recovery. Select an available model before the next dictation. |
| `SP-LIVE-07` | A usable live session was missing. | Check recovery, then review live settings. |
| `SP-LIVE-08` | The recovery attempt failed. | Check audio availability and the file model. A consumed attempt cannot be reused. |
| `SP-LIVE-09` | The live session was not confirmed in time. | Check recovery in History. Look for the last connection step or session confirmation in the log. |
| `SP-KEY-01` | Provider credentials or permissions are missing or invalid. | Check access under Providers. Never put a key in an issue. |
| `SP-KEY-02` | A Mac Keychain prompt is pending. | Check the system prompt and which app is asking. |
| `SP-KEY-03` | The provider reported an expired API key. | Replace the key under **Providers**. |
| `SP-KEY-04` | The API key lacks the required permissions. | Review project and model permissions. |
| `SP-KEY-05` | A provider credential check is in progress. | Wait briefly and try dictating again. |
| `SP-API-01` | Too many requests. | Wait for the provider’s retry interval before another attempt. |
| `SP-API-02` | The available quota was used up. | Check quota or select an installed local model. |
| `SP-API-03` | The model is unavailable or incompatible. | Check the selected provider, model and mode. |
| `SP-API-04` | The provider rejected the request. | Check settings and report the code if this happens again. |
| `SP-API-05` | The connection failed or timed out. | Check existing results and connectivity before retrying. |
| `SP-API-06` | The service is temporarily unavailable. | Try again later or continue locally. |
| `SP-STT-01` | No speech was recognized. | Check input level and language. |
| `SP-STT-02` | File transcription failed. | Check that the recording and file model are available. |
| `SP-STT-03` | Local recognition failed. | Check that the selected local model is installed and readable. |
| `SP-STT-04` | A language hint is invalid or unsupported. | Choose Automatic or a supported language under Audio & Language. |
| `SP-TEXT-01` | Text processing failed. | Look for the raw text in History and check the text provider if needed. |
| `SP-PASTE-01` | The destination could not be verified. | Check the intended field first, then paste manually if necessary. |
| `SP-PASTE-02` | Insertion could not be confirmed. | The text may already be present. Check before pasting again. |
| `SP-PASTE-03` | No insertion permission for the target app. | Click **Set up dictation** under **General → Permissions** and confirm the destination app in macOS. For a stale entry, see the [Mac guide](MAC-SYSTEM.md#if-insertion-stays-blocked). |
| `SP-STORE-01` | The library could not save data. | Save any visible text you need, then check free space and write access. |
| `SP-MEET-01` | Meeting capture failed. | Check capture permissions and audio sources. |
| `SP-CAL-01` | Calendar export failed. | Check the event fields, contents and destination. |
| `SP-SHORTCUT-01` | The shortcut could not be registered. | Choose an unused shortcut and check system permissions. |
| `SP-APP-01` | The app could not identify a more specific stage. | If this recurs, describe the action that led to the error without sharing private content. |
