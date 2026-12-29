[Documentation](README.md) · [Inside Spokello](INSIDE.md) · [Project](../README.md) · [Deutsch](INSTALLATION.md)

# Getting started with Spokello

You can dictate into a text field, keep a quick note or take notes during a meeting. Choose where each kind of recording is processed.

## Install the desktop app

[macOS 0.1.6](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) · [DMG checksum](https://github.com/richard-skn/spokello/releases/download/v0.1.6/Spokello-0.1.6.dmg.sha256) · [Windows and Linux 0.1.3](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) · [Windows and Linux checksums](https://github.com/richard-skn/spokello/releases/download/v0.1.3/SHA256SUMS)

Download the package for your system. GitHub offers a separate source archive for developers. You can install the app without a GitHub account.

| Platform | Package and installation |
| --- | --- |
| macOS 14 or later, Apple silicon | Open the [disk image](https://github.com/richard-skn/spokello/releases/download/v0.1.6/Spokello-0.1.6.dmg) and run **Spokello installieren**. This build is signed with a Developer ID and has yet to be notarized by Apple. |
| Windows 10 or 11, x64 | Run the [per-user setup](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-windows-x86_64.exe). This build has no Authenticode signature. |
| Linux on x86_64 | Extract the [Linux ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-Linux.zip) and run `bash install.sh` in the extracted directory. It selects the package for Arch, Omarchy, Debian 13 or Fedora 44. |

Before installing, compare the file with the release checksums, quit any running copy of Spokello and leave your system protections enabled. See [installation and verification](en/INSTALLATION.md) for platform-specific steps.

## Updates

**Upgrading from the alpha** · Back up important notes and quit your previous copy. Install [0.1.6 for macOS](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) or [0.1.3 for Windows and Linux](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) once by hand. The Alpha updater expects the old package names. Use the installer in the Mac disk image and confirm the replacement, run the Windows installer or upgrade the existing Linux package. Keep your existing data folders.

**Linux 0.1.1 or earlier** · Install the [renamed desktop package](en/LINUX.md#package-names-in-012) once through your package manager. Keep the old package installed until the replacement is confirmed.

After the switch, check [Keychain access on Mac and the path to your dictionary helper](en/UPDATES.md).

With automatic updates enabled, Spokello checks [GitHub Releases](https://github.com/richard-skn/spokello/releases) at startup and roughly every six hours. Stable builds skip previews and drafts.

1. Open **Allgemein** (General). If you previously switched on private GitHub access, turn it off. Public updates need no account, token or GitHub CLI.
2. Click **Jetzt prüfen** on Mac or **Prüfen** on Windows and Linux to check immediately.
3. Wait for Spokello to verify the signed catalog and the package. With automatic updates enabled, quitting the app applies the update on Mac or starts the Windows installer. On Linux, choose **Installieren** and approve the system prompt.

On Mac, quit any other running copy of Spokello first. Use **Spokello → Spokello beenden** or <kbd>⌘</kbd>&nbsp;<kbd>Q</kbd> to quit the copy you want to update. Closing the window can leave the app running.

[How updates work](en/UPDATES.md) · [Install manually](en/INSTALLATION.md)

## First run on Mac

Select the app language, then choose on-device recognition or a provider. New profiles start with automatic language detection and Whisper Small selected. The model downloads only when you confirm. Grant microphone and text insertion access, download a model or verify your provider key, then try a short dictation in the setup window. The practice text stays out of your history. A connected provider receives the audio if you choose cloud recognition.

Use **Set up later** to pause. Existing profiles keep their settings and open the overview after an update.

## Choose a model

1. In **Providers** (`Anbieter`), download a local Whisper model or connect a cloud service with your own API key. Your provider may charge for usage. To try offline dictation, start with a smaller local model and check the download size before installing it.
2. Open **Audio & Language** (`Audio & Sprache`). Select the microphone, test its input level and choose recognition languages. Check the model for dictations, notes and meetings separately.
3. For offline use, assign a downloaded [local model](en/LOKAL.md) and choose local text processing. For notes and meetings, review the destination before accepting a summary. [What leaves your device](INSIDE.md#where-your-data-goes)

## Choose your shortcuts

On Mac, open **Shortcuts** (`Tastenkürzel`). Click the keys next to **Dictate** (`Diktieren`) and press the combination you want. The default is <kbd>Control</kbd> <kbd>Option</kbd> <kbd>2</kbd>.

- **Hold** records until you let go.
- **Toggle** starts and stops recording with separate presses.
- **Hybrid** supports holding or double-tapping.
- **Quick note** is off initially. Select **Assign & enable** to give it its own shortcut. You can then speak directly into the notes inbox without switching apps.

If a shortcut conflicts with another app, [change the binding](en/OBERFLAECHE.md) or check the [macOS permissions](en/MAC-SYSTEM.md). On [Windows](en/WINDOWS.md) and [Linux](en/LINUX.md), check the desktop shortcut registration for your session.

## Dictate into an app

On Mac, grant microphone access and allow Accessibility for text insertion in **Permissions** (`Berechtigungen`). Some shortcuts also require Input Monitoring.

With **Hold** selected, click in a text field, hold your dictation shortcut, speak and release. Check the result before sending. If the app cannot confirm the target, check the draft before inserting it again.

When history is enabled, open **History** (`Verlauf`) to search by text or app. Star an item to keep it above the others. You can reverse the sort order, jump to a month, edit the text, copy it or archive the item. Choose **Save as note** for an independent copy.

## Notes

![A checklist for an interview, with a favorite dictation and other notes grouped by month](readme/notes.svg)

In **Notes** (`Notizen`), choose a project or inbox, filter by month and switch between newest and oldest first. Right-click a note to copy its full text, add or remove a favorite, or request deletion. Deletion requires confirmation. Starred notes stay first within the current filters.

For a direct recording, enable **Quick note** in **Shortcuts**. To summarize an existing note, select a passage or use the entire note. Review the suggestion before you save it.

## Meetings

![A list of saved meetings alongside the controls for detecting a call and starting a recording](readme/meetings.svg)

Get everyone’s consent before recording. In **Meetings**, check the audio source before you start.

On Mac, Spokello records the microphone by default. To include the other people on a call, choose **App audio → Choose app…** on macOS 15.2 or later. This includes sound from other tabs in the same app. On earlier versions, only the microphone is available.

**Detect calls** can suggest a meeting on macOS 14.2 or later. A suggestion alone never starts a recording.

After recording, transcribe the meeting and review the key points, decisions and tasks. Local extraction selects passages from the transcript. A connected text model can propose a separate summary. See [recording a meeting](en/MEETINGS.md) for call detection, one-time consent and automatic analysis.

## Change the app language

Choose your language on the first setup screen or open **General → App language** at any time. In German this is **Allgemein → Sprache der App** on Mac and **Allgemein → App-Sprache** on Windows and Linux.

Choose the system language, English, German, Spanish, French, Italian, Brazilian Portuguese, Simplified Chinese or Japanese. New profiles follow the system language and fall back to English. Existing German profiles keep German. Changing the interface leaves saved text, project names and speech recognition settings alone. Your operating system controls the language of its own permission prompts.

**Going back to Alpha 9 on Windows or Linux?** First set the new app language to **Deutsch**, quit Spokello completely and back up the [data folder](en/DATEN.md). The older app cannot read the extra language setting. Choosing German explicitly removes that setting, even if your system already uses German.

[Back to Spokello](../README.md) · [How it works](INSIDE.md) · [Watch the walkthrough](FILM.md)
