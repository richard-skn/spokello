[Documentation](../README.md) · [Dictation](OBERFLAECHE.md) · [Deutsch](../WOERTERBUCH.md)

# Dictionary and project spellings

Open **Dictionary** on Mac, Windows or Linux. No account or AI service is needed to check or apply a spelling.

## Try a spelling

1. Select **General**. Choose **Edit example** in an empty list, or add an entry with the plus button.
2. Set **Preferred spelling** to `Spokello` and **Recognized forms** to `Spokelo, Spo kello`. Leave the second field blank for capitalization alone, for example `macOS`.
3. Leave **Use for dictation** enabled and save. Enter `I use Spokelo.` in the test box and select **Test**. It should read `I use Spokello.` This uses the same local spelling step without recording audio.
4. Turn off that entry and test again. **Use dictionary** pauses all the rules together.

One spelling can have up to eight recognized forms separated by commas. For the example above, try `Spo kello` on its own too. Only add variants that you actually see under **Original**. Test one sentence that should stay unchanged. For example, a rule that turns “mark” into “Marc” could change “mark the date”. Use separate projects for words that only have a special meaning in one context.

The preview combines the displayed list with general words. Browsing lists leaves the active dictation project unchanged. Select **Use for dictation** on a project to activate it for the session. Switch projects or return to General to change the selection. Private mode, locking and quitting clear it. A project note can supply its own project. Each recording uses a snapshot taken at the start.

For example, use `Maier => Meier` in General and `Maier => Mayer` in a project. With that project selected, “Maier” becomes “Mayer”. Turning off the project entry lets the general rule apply again. An older block can exclude a spelling entirely.

## Check a spelling with your voice

Save a preferred spelling and one recognized form. Dictate a short sentence into an empty note. Compare it with the **Original** in History. Add another form only if recognition produced a different spelling.

## Import and export

Choose **Import word list…** and paste text or select a file. Use one entry per line. For tab-separated data, use the desired spelling first, then a tab and the recognized form. The arrow format reads in the opposite direction.

```text
Spokelo, Spo kello => Spokello
Open AI => OpenAI
macOS
```

A portable JSON file can contain these fields.

```json
{
  "whisperless": "dictionary/1",
  "entries": [
    {"term": "Spokello", "alias": "Spokelo, Spo kello"},
    {"term": "macOS"}
  ]
}
```

- **Preview** distinguishes new words, existing entries, duplicates, blocked or invalid words and conflicts. Only unambiguous new words start selected. A project override of a general entry requires an explicit selection. Edit existing entries in their list.
- **Apply** validates the selection again and saves it as one transaction. Refresh the preview if a new conflict appears.
- **Export for MCP…** only includes selected enabled spellings and their recognized forms. It excludes explanations, project names, history, notes and audio. Exported files outlive deletion, locking and private mode.
- UTF-8 input is limited to 256 KiB and 500 entries. The preferred spelling and each form can have up to ten words. The preferred spelling and the entire list of forms each have a separate 192-byte UTF-8 limit, including separators. A project and the general list together may hold 256 distinct replacement forms, including paused ones. Entries without an alias do not use this quota.

Multiple forms use a single `alias` string in `dictionary/1` files, with the same comma separators as the editor. Do not leave empty items or repeat a form. Use a current helper for these files. The previous build only imports single-form entries. After a downgrade, older clients see the first form in the local database. Editing that spelling in an older client removes its other forms and revokes permission to apply the rule.

## Connect an MCP client

**Local MCP paths** · Use `/Applications/Spokello.app/Contents/Helpers/spokello-mcp` for a Mac system install, `/usr/bin/spokello-mcp` on Linux, or `%LOCALAPPDATA%\Programs\Whisperless\spokello-mcp.exe` on Windows. Expand environment variables and use the exact installed path in your client. If the Mac app is in your own Applications folder, change the path accordingly. A direct Cargo build produces `target/release/whisperless-mcp`. The server still accepts the previous `whisperless_` tool names and the original JSON field for compatibility.

Use **Dictionary → Set up MCP… → Suggestions only** to start without exposing a file. For lookup, first export the words you want to share, then select that file in setup. **Copy configuration** prepares a [Codex configuration](https://learn.chatgpt.com/docs/extend/mcp?surface=cli) using the installed helper. Review the paths and apply it yourself in the client. Moving the application can change the helper path.

An example request is “Prepare a dictionary suggestion for Spokello, sometimes recognized as Spokelo, and macOS. Return only the JSON for review.” Paste the output into **Import word list…** and confirm the preview.

The [local stdio server](../../crates/library/src/bin/whisperless-mcp.rs) runs in exactly one mode at a time.

| Arguments | Available actions |
| --- | --- |
| `--empty-dictionary` | Validate 1–64 proposed entries with `spokello_dictionary_propose` and return a draft. |
| `--dictionary /absolute/path/words.json` | Also search the startup snapshot using `spokello_dictionary_lookup`, up to 20 matches per query. |
| `--input /absolute/path/handoff.json` | A separate [usage or calendar handoff](UEBERGABE.md#optional-mcp-server) without dictionary tools. |

The helper has no tool to modify the app database. Treat the entire selected file as shared. The client may pass results to its provider and may have independent file and network permissions. Keep credentials, chats, code and paths out of lists and queries. Sensitive text detection is imperfect.

Export a new list and restart the server to refresh it. To end access, disable the client connection, stop the running helper and delete unneeded copies. This cannot recall data already shared.

Run `spokello-mcp --version` to see the helper’s package version without reading a word list. Local revision numbers appear in the desktop build information.

## Processing and privacy

- [Matching](../../crates/core/src/wording.rs) uses whole words with the longest matching phrase first. There are no chained replacements. With text history enabled, **Original** retains the recognized version.
- The rules run locally after recognition and, if used, again on the output of the optional rewrite. The list does not become a hint to either service. The selected speech service still receives the audio. An enabled text provider may receive the recognized words and separately approved context.
- Private mode, excluded apps, raw dictation, terminal profiles, setup tests, retries and meeting transcripts skip these rules. A detected target change during processing clears the previous project association.
- The matcher skips recognizable paths, links, email addresses and code. It is a heuristic. Use raw dictation for commands, quotations and exact passages.
- Previous vocabulary starts disabled. The app does not learn from edits in other windows. After confirmation, **Clear dictionary** in Mac privacy settings removes current general and project entries as well as older vocabulary. It preserves notes, projects and history.
