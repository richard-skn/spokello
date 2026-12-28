# Local data, retention and privacy

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../DATEN.md)

**Private mode pauses automatic storage. It does not take a cloud provider offline.** If you select a cloud speech model, your audio leaves the device even with history disabled. To process speech locally, download [Whisper](LOKAL.md) and choose it for each relevant task. Keep correction, note summaries and meeting analysis local too. Text inserted into another app is subject to that app's storage and transmission policies.

## Find and back up your library

The desktop apps keep history, notes, projects and statistics in `library.sqlite3`. The SQLite library itself never contacts the network or credential store. GTK also keeps app preferences in `desktop.json` alongside the database.

| Platform | Data directory |
| --- | --- |
| [macOS](MAC-SYSTEM.md) | `~/Library/Application Support/Whisperless/` |
| [Linux](LINUX.md) | `$XDG_DATA_HOME/whisperless/`, usually `~/.local/share/whisperless/` |
| [Windows](WINDOWS.md) | `%LOCALAPPDATA%\Whisperless\` |

**Quit Spokello completely, including any background process, before copying the whole folder to a private location.** The backup includes downloaded models and may include saved audio. It does not include provider credentials stored by the operating system.

On Linux, the [library guard](../../crates/arch-cli/src/storage.rs) compares the inode of `library.sqlite3` with the marker in `.arch-library`. A copied database usually has a different inode and may not reopen directly. Keep the original intact and in place for normal updates. Never remove or edit the marker by hand.

Downloaded weights live in `models/` beside the database. A download in progress can leave a `.part` file. Clearing history or recordings keeps the models. To reclaim space without removing text, delete an individual model under **Providers → Local · Open source** on Mac or **Providers → Local & Open Source** in GTK.

### Upgrading an older library

Spokello and its Alpha 9 release use schema 4. Opening a library from Alpha 4 or earlier upgrades it. Alpha 4 cannot reopen the upgraded database. Back up before switching versions if you want a way back. Later edits are absent from that backup.

The [migration](../../crates/library/src/lib.rs) applies earlier schema changes as needed and adds the recognized phrase `alias`, its normalized `alias_key` and a unique index per scope. Existing terms start with an empty phrase. Old learning evidence creates no automatic replacements. The migration runs in one transaction. If it fails, the previous schema remains. Opening successfully also applies current retention limits.

Schema 4 adds `history_flags` on demand for favorites and archive membership. Removing a history item also removes its flags.

## Decide how much to keep

Open **Privacy** to review storage. **Shortening a retention period or switching audio mode can delete existing content as soon as you save the change.** Turning off text history leaves audio retention and statistics under their own settings.

| Setting | Library default | Effect |
| --- | --- | --- |
| `historyDays` | 30 | Retain the original transcript, current text and source app name. |
| `audioMode` | `off` | `failures` keeps failed recordings only. `all` also keeps successful ones. |
| `audioDays` | 1 | Expire audio independently of text. |
| `stats` | On | Record daily totals and IDs already counted. Turning this off preserves existing totals. |
| `typingWpm` | 45 | Set 1 to 500 words per minute manually or accept a local typing test result. |
| `privateMode` | Off | Pause automatic storage, learning, suggestions, statistics, conversation context and automatic copying. You can explicitly save a note. |
| `learning` | On | Compatibility setting for older callers. Spokello only applies confirmed dictionary entries. It does not learn from edits in other apps. |

A fresh Linux library starts with `historyDays` set to `0` and learning off. GTK and the Linux command line normally use the same directory. The CLI requires empty history, text and audio storage off, learning off and statistics on. To keep the CLI library separate, set `XDG_DATA_HOME` to a different absolute directory for that process.

The `history_chronological` index orders entries by time and breaks ties by insertion order. [Quick copy](UEBERGABE.md) skips failed entries, archived items and rows without text. The unfiltered first history page only needs to sort its chronological candidates and favorites together. `assistant_handoffs` links a confirmed AI destination, spoken word count and wait time to both history and statistics. `assistant_edits` optionally stores the editing time you chose to include as a single total per dictation. Removing the text, removing the entry or resetting statistics deletes this association and its editing time. `dictation_failures` stores a fixed category for a new failure. A successful retry, removal of the text or deletion of the dictation clears that row. See [schema and deletion rules](../../crates/library/src/flags.sql).

The [local log](UEBERGABE.md#local-log) uses the existing library’s `diagnostic_log` table. It holds up to 50 entries. On open and during library access it removes entries after seven days or the shorter text history period. Disabling history empties the log. Private mode blocks log access and recording. Successful processing is logged only with statistics enabled. Disabling or resetting statistics removes those success entries. Clearing text history or all history also clears the log.

Entries include time, version, diagnostic codes, processing path, provider, durations and predefined steps or error categories. They exclude text, audio, destination app, credentials, addresses and free-form service responses. No entry links to a dictation. The log can be cleared independently and is not attached to an issue report.

Codes in the database and diagnostic logs begin with **SP-**. The first open upgrades the category constraint and converts previous prefixes within one transaction. The category table remains writable by older builds. New dictionary, calendar and usage exports use the `spokello` key. The current readers also accept earlier exports without modifying the source file.

With audio retention off, one eligible failed live recording may remain in memory for up to two minutes for [manual recovery](UEBERGABE.md). This option is initially enabled under **Audio & Language**. It requires permitted text history and is unavailable in private mode. Locking, quitting or starting another dictation can clear the copy sooner.

For text and audio, `0` disables retention and `-1` removes the time limit. A positive period means 1 to 36,500 days of 24 hours each, counted from the original recording. The library applies expiry on opening, before each operation and on explicit `purge`. There is no separate cleanup service. A background process can still access the library while the window is closed.

### Favorites, archives and notes

- **Add to favorites** and **Archive** never extend retention. Use **Save as note** for a copy independent of history.
- Editing a dictation changes the current text. The original transcript, recording time and counters stay unchanged. Search matches both versions. The library rejects stale edits.
- **Quick note** creates an independent note. If text history is enabled, the dictation can also appear there. Deleting one leaves the other.
- Saving the same dictation again reuses the existing note when its source ID, project and text match. A changed text or a different project creates a new version. The lookup and write share a transaction.
- A saved meeting is a note with origin `meeting`. Its source identifies the app icon. Deleting that note removes its row from **Meetings**. Separately saved summaries and prompts remain.

Project deletion is unavailable during recording and processing so that the destination remains valid. If a save succeeds but refreshing the list fails, the affected view clears and reports the reload problem separately.

### What happens on a retry

When text expires first, an audio-only row can retain the recording, ID, time, duration, mode, model, sample rate, failure state and optional project. A repeat transcription uses the same recording ID and never resets the clock. Expired text and app names stay deleted. An existing app name is not sent as context for the retry.

If the source is deleted or expires during processing, the result is temporary. The retry adds no new history row, note, learning evidence or extra statistics. In `failures` mode, success removes the failed audio. A successful private retry also removes the corresponding failed entry in that mode. With `all` enabled, a private retry leaves the source unchanged. Canceling or failing again also leaves it unchanged.

For a private retry, the library checks the source, removes eligible failed audio and writes any explicitly requested note in one transaction. A failed note save preserves the recording. Setup dictation is neither stored nor counted.

### Drafts and clipboard

On Mac, a missing or uncertain insertion target leaves a temporary draft in memory, including in private mode or with history off. Open it from the menu bar. The automatic insertion window starts off. Under **Shortcuts → Keep dictation ready**, choose 30 seconds, 90 seconds (default), three minutes or five minutes. A sixth waiting draft displaces the oldest unopened one. Open drafts are unaffected by this limit. Locking, switching users or quitting discards drafts. See [Mac integration](MAC-SYSTEM.md).

On Windows and Linux, **Overview** keeps up to five drafts in memory for 90 seconds each. A sixth replaces the oldest. Move between drafts with **Back** and **Next**. **Copy** leaves the draft available until it expires. **Save as note** stores a separate note and removes the draft. Locking, switching users and quitting clear drafts.

Direct insertion into a supported classic Windows text field checks existing content locally. Each check reads up to 65,535 UTF-16 code units, compares length, caret position and a process-specific fingerprint, then clears the temporary text buffer. The check sends this content to neither a speech service nor a text model. For UI Automation chat composers, Spokello checks the field identity and verifies that the field is empty before writing. With **Insert in the original text field** enabled, the composer must already be empty at the start.

To recognize a field across app switches, Spokello retains references to the original window and field on Mac, and process, window and control identifiers and, where applicable, the UI Automation element on Windows during dictation and delivery. Windows also compares a temporary fingerprint of the window caption. This check does not save the caption or field contents to history or send them to a provider. The separate options for Mac conversation context and automatic copying still apply.

Switching into or out of private mode with pending drafts requires confirmation to discard them. Cancel to keep the drafts and the current mode. A confirmation from before a new draft arrived cannot discard it. While private mode is active, previous statistics are hidden from the overview. Opening history still shows earlier entries. Clearing history does not delete separate saved notes.

**Clipboard recovery.** If Spokello cannot insert the current dictation into an external app or confirm the insertion, it automatically copies the completed text. This replaces the previous clipboard contents. A new copy made during dictation or verification takes priority. The draft stays available either way. On Mac, the recovery copy stays on this device when regular automatic copying is off.

**General → Copy after successful insertion too** starts off. Keep the switch enabled at both capture and delivery for these additional copies. Recovery works with the switch off.

Both paths exclude private mode, detected credentials, setup dictation, repeated transcriptions, note destinations and results held for review. Mac also skips excluded apps and detected secure input. If recognition fails entirely, Spokello never copies an older dictation. Other apps can read the clipboard. Clearing history cannot remove a copy already placed there. Credential detection is imperfect.

## Meeting privacy

Recording and sending audio are separate permissions. On Mac, confirm that everyone agrees before recording. From macOS 15.2, you can add one app's output to the microphone. Other tabs and notifications from that app may be audible. The picker supplies audio only. A microphone can still pick up nearby conversations.

On Windows and Linux, a manual recording can include the entire default output, including other apps and notifications. One-time automatic recording in GTK uses the microphone alone.

On Mac, up to 60 minutes of audio stay in memory. After stopping, choose local transcription or confirm transfer to the named provider. The app sends outstanding audible segments in sequence, usually about three minutes each. Typed notes and chat context do not accompany the audio. Silence is skipped before transmission. A noisy segment may already have reached the provider when recognition reports no speech.

Processed audio is released. Meeting segments bypass live dictation, extra correction, dictation history, audio storage, learning and statistics. A failure leaves completed text and outstanding audio temporarily available. **Resume** requires fresh approval for cloud processing and may resend the last segment at additional cost. Separately enabled cloud analysis can receive the transcript. A saved meeting submitted for fresh analysis can also include typed notes.

**Save as note** saves the current text and, after confirmation, discards outstanding audio. Closing the Mac window keeps recording active. Locking, switching users, display or Mac sleep, quitting and a confirmed switch to private mode discard the unsaved meeting. See [recording and reviewing meetings](MEETINGS.md).

## Delete selected data

On Mac, open **Privacy → Delete data → Select**. The following operations describe the [library's deletion rules](../../crates/library/src/lib.rs). Available controls vary by platform.

| Operation | What changes |
| --- | --- |
| `clearText` or `clearAudio` | Removes only that content type. Rows with no remaining content disappear. |
| `clearHistory` | Clears dictation text and audio. Notes, dictionary data and totals remain. |
| `deleteHistory` by `id` | Removes one dictation and its audio. With `forget` enabled it also removes related learning evidence, which can eliminate a term learned solely from that source. |
| `deleteNote` by `id` | Removes the note and search matches. Independent summaries and prompts remain. |
| `deleteProject` by `id` | Removes the project, its terms and blocks. Notes and dictations become unassigned. Project knowledge never becomes a global suggestion as a result. |
| `deleteKnowledge` | Removes a term, including manual edits and evidence. It does not block the term. |
| `blockKnowledge` by `id` | Keeps the blocked term but clears its replacement, explanation, evidence and last use. Unblocking restores a manual entry without its previous replacement. |
| `blockKnowledge` by `term` | Checks whether the personal suggestion is still eligible and creates a global block. |
| `clearKnowledge` | Clears terms, blocks and evidence, optionally restricted by `projectId`. |
| `resetStats` | Removes totals and IDs used to avoid double counting and associated AI handoff rows. |

Desktop dictation uses explicitly activated [dictionary rules](WOERTERBUCH.md) locally. Previous terms start disabled. Editing them in an older version revokes the activation. The apps never learn from later field edits. On Mac, **Clear dictionary** in privacy settings removes current general and project words, replacements, blocks and previous learning data after confirmation. Notes, projects, history, statistics and exported files remain. Individual entries can be deleted in the desktop dictionary.

For `saveDictionaryWord`, `alias` holds up to eight comma-separated forms. The first stays in `knowledge`, the rest are ordered rows in `dictionary_variants`. A legacy client sees only the first form. Editing the spelling there removes the additional forms and revokes its approval. Unmodified rules retain their variants. Use the dictionary editor to change rules with multiple forms. An existing free-form alias containing a comma must be reviewed before activation.

## Credentials and device protection

Each [provider](ANBIETER.md) has a separate credential outside SQLite. Models from the same provider share it. OpenAI, Anthropic, Groq, Mistral, Deepgram, ElevenLabs and xAI have separate entries. Switching providers preserves existing credentials. Removing a local entry affects only that provider. Revoke access with the provider separately when necessary.

| Platform | Credential store |
| --- | --- |
| Mac | Local login Keychain with synchronization disabled |
| Linux | Secret Service through `secret-tool` in the user's D-Bus session |
| Windows | Windows Credential Manager for the current user on this machine |

Before saving, Spokello makes a provider-specific read request without audio or dictation text. A successful ElevenLabs model listing alone does not establish key validity or Scribe access. The interface receives status after saving. If [credential access](../../crates/core/src/vault.rs) fails, Spokello does not silently switch providers or store credentials in a file.

The desktop app [connects at the start](ANBIETER.md#connection-check-at-the-start-of-dictation) of each new OpenAI dictation. In file mode this request only looks up the model. In live mode audio transmission begins once OpenAI confirms the session. The text provider selected in **Audio & Language** can receive the transcript and permitted context hints. Selecting a text model does not authorize an additional audio upload.

The published 0.1.4 app has a build-specific ad hoc signature. macOS may ask again on the first transition to [Developer ID](BUILD.md#developer-id-for-mac-releases). Subsequent updates keep the same signing identity when they use the same bundle identifier and Apple team. A locked screen does not guarantee a locked login Keychain. Spokello cancels active dictation and drops temporary drafts on lock.

New Mac and Linux library directories use `0700` and databases use `0600`. The library rejects symlinked database files, additional hard links and unexpected ownership. [Windows storage checks](../../crates/library/src/windows.rs) use local drive paths, reject reparse points and keep directory handles open to prevent redirection. New directories inherit profile permissions.

**The SQLite database has no separate encryption.** Other processes running as the same user may be able to read it. SQLite enables `secure_delete` and FTS5 secure deletion. These settings cannot guarantee physical erasure on an SSD. Local cleanup does not affect backups, snapshots or data already sent to a provider.

### What credential filtering can miss

Use only the provider's credential field for an API key. The [shared filter](../../crates/credentials/src/lib.rs) looks for private-key markers and known provider or source-hosting credential prefixes in runs of at least 20 ASCII letters, digits, hyphens or underscores. The [provider adapter](../../crates/speech/src/providers.rs) rejects recognizable mismatches, OpenAI administration credentials and ElevenLabs single-use tokens. Your provider selection determines the destination. A prefix never reroutes a request.

Suspicious text can be rejected during storage. Context selection skips flagged legacy terms, explanations and either side of a replacement without sanitizing existing data. [Conversation filtering](../../crates/core/src/safety.rs) drops suspicious lines, including email addresses, long number sequences and some password labels. If recognized text or a replacement looks sensitive, the core skips extra rewriting and refuses separate note processing of that text.

**These checks do not inspect audio.** Cloud recognition sends sound before a transcript exists. Unknown, short, split or spoken secrets can slip through. Harmless text can also trigger a match. A storage error alone does not prevent insertion into another app.

## Library reference

The local Rust library accepts a database file path through `Library::open(path)`. Operations take JSON objects with string IDs, Unix timestamps in seconds and durations in milliseconds. `settings` and `setSettings` return the full settings object. Updates accept a partial object. Successful deletion returns an affirmative `ok` flag.

- **Dictation.** Per-request `privateMode` in `begin` can add privacy for one dictation. Omitting it or setting it to false never overrides global protection. It leaves recognition and permitted text processing available. Only an explicitly requested note that needs no review can be saved.
- **Text versions.** `rawText` precedes replacements and editing. `text` is the finished version. If review is required, the core uses the original for history and word counts and creates no note. If processing falls back automatically, it counts the adopted version, including any local formatting.
- **Target changes.** A Mac destination change reported before storage drops the previous app name, project and learning scope. A later change cannot rewrite the saved record. The target is checked again before insertion.
- **Audio.** `record(data, pcm)` accepts the ID, both text versions, mode, duration, sample rate, model, source app, optional project and capture flags. It reports words, counting status, audio availability and any note ID. `audio(id)` retrieves signed 16-bit little-endian mono PCM at 24 kHz. History lists expose an availability flag. `finish_private` receives text and project only for an explicit note and returns its ID if saved.
- **Search.** `history`, `notes` and `knowledge` accept `query`, `offset`, `projectId` and `limit` from 1 to 500, default 100. Omit the project filter for all entries. Explicit `null` selects unassigned entries. History and note queries accept up to 512 UTF-8 bytes. Notes combine up to 20 word prefixes across title and body. History and dictionary searches match substrings case-insensitively, including umlauts.
- **History and months.** `markHistory` takes an ID, `field` and `enabled` for favorites or archive membership. `editHistory` compares `previous` before writing `text`. `historyMonths` returns matching groups and counts. `noteMonths` lists months. `notes` accepts `month` as `YYYY-MM`. `meetings` selects meeting notes.
- **Projects and notes.** `projects` lists projects and `saveProject` takes a name. `note` loads by ID. `saveNote` accepts text, optional title, project, origin and source ID. Supply an ID to update an existing item. Origins include `manual`, `dictation`, `summary`, `prompt` and `meeting`. Deleting a source may leave its reference unresolved.
- **Legacy vocabulary.** `saveKnowledge` accepts a term, optional alias, explanation and project. Omitting the alias on edit preserves it. An empty alias clears it. `createOnly` prevents overwriting. `learnCorrection` checks the source ID, before and after values and scope. Global suggestions require explicit learning, global scope and a source app. `suggestions` returns terms and counts. Temporary corrections carry a single hit and can be cleared with `discardCorrections`.
- **Legacy context.** `context` accepts project, text, learning and privacy flags, and a keyword limit of 1 to 64, default 24. It can return keywords, an explanatory prompt up to 600 characters and local alias pairs. Private mode returns empty keywords and prompt and omits aliases.
- **Typing test.** `typingRate` uses the fixed `sample` and total `elapsedMs` to propose a speed. The app updates `typingWpm` with `setSettings` only after confirmation.
- **Statistics.** `stats` returns totals, today's figures and recorded local dates from the last 30 days. For total and daily estimates, seconds saved equal `max(0, words in the finished text × 60 / typingWpm − recording seconds)` rounded to the nearest second.
- **Confirmed AI insertions.** `stats.assistants` uses spoken word counts and also deducts waiting time and optional editing time. `editHistory` adds `editMs` only for a successfully saved text change with statistics enabled and a confirmed AI destination. Editing totals are capped at 24 hours per dictation. `stats.assistantEditMs` contains the combined editing duration if available. The `usage/1` export keeps its existing fields and uses the updated estimate.
