# Designing for Spokello

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../DESIGN.md)

## Mac setup

The [guided setup](../../macOS/UI/GuidedSetup.swift) is part of the Mac app. It uses the same permissions, downloads, Keychain and dictation code as the workspace. [Spokello Dev](BUILD.md#spokello-dev) shares its layout and simulates these actions. Its **Entwicklung** menu also offers the previous layout for comparison.

### One decision at a time

Keep the current task, choice and action in one centered group. Omit the sidebar, numbered progress and previews of future tasks. Show a sentence at the cursor before asking for access. Practice takes a cue from [Wispr Flow’s introduction](https://docs.wisprflow.ai/articles/3152211871). Keep Spokello’s waveform, interaction patterns and choice of local or hosted recognition.

| View | What to show | What to check |
| --- | --- | --- |
| Language | Waveform, example sentence and app language. Start with the system language. | Switching language updates the sample, navigation and **Set up later** immediately. Dictation language is independent. |
| Recognition | This Mac or a provider. Explain offline use, audio transfer and possible charges. Start dictation language on **Automatic**. | Remember the last choice for each path. Defer model names, keys and downloads until after permissions. |
| Permissions | Microphone and insertion or input monitoring as required. Give a reason and readable status for each. Name the next missing access on the button. | Skip existing grants. Show insertion instructions on demand. A note-only workflow needs no access to other apps’ text fields. |
| Model or API key | Local model, download size and device suitability, or a provider with its own models and key. | Show size before download. Switching providers updates the model list. The sample key is read-only. |
| Practice | Show the active shortcut and result in the window. Expand keyboard and microphone settings on demand. | Test hold, toggle and Space. Practice is optional. Route missing requirements to the relevant step. |
| Finish | Show the menu bar symbol, private mode with actual retention information and launch at login. | Open the overview with its main navigation. |

### Layout, glass and motion

- Place the round back arrow on the left and **Set up later** on the right, aligned below the window controls. Both controls are 35 pt high with a 24 pt inset at either edge. Keep the center clear. ⌘[ goes back. **Set up later** preserves the current choices. Resume setup from the status area in the overview.
- The 46 pt [footer](../../macOS/UI/GuidedSetup.swift) shows the bundle version at the trailing edge with 25 pt insets. Only the development build adds a preview label on the left.
- Keep the primary action centered below the content and reachable when scrolling. Return invokes it. The [practice keys](../../macOS/UI/SetupVisuals.swift) depress slightly. A click leaves no tint or outline. Keyboard focus follows the shape of each key. Space triggers practice.
- Limit content width to 480 pt. Use system type at 31 pt for titles, 15 pt for explanations and 14 pt for the primary action. Keep Iris colors from [Design.swift](../../macOS/UI/Design.swift). Reinforce status and selection with weight, symbols and words. Give controls accessible names.
- Reserve [Liquid Glass](https://developer.apple.com/design/human-interface-guidelines/materials) for navigation. The [navigation](../../macOS/UI/SetupAppearance.swift) uses regular glass on the top controls and main sidebar on macOS 26 and later. Allow the [system tint setting](https://developer.apple.com/videos/play/wwdc2026/102/?id=206) to apply. Keep fields and explanations on quiet surfaces. Use the existing sidebar material on earlier systems and opaque outlined surfaces with Reduce Transparency or Increase Contrast.
- The [waveform](../../macOS/UI/SetupAppearance.swift) belongs with the example on the first page. It keeps moving during the swipe and leaves with the sentence. Keep the header free of branding throughout setup. The small mark in the [sidebar](../../macOS/UI/Shell.swift) uses the same 2.4 second rhythm. Core Animation scales only the bars. The wave does not measure microphone input.
- Inset the sidebar by 5 pt over the uniform `page` background. Let the system material tint the glass. Keep the lower-left corner free of gradients throughout setup and in the workspace. Glass and outline follow the same shape with a 20 pt corner radius. The straight edges end at the curves.
- The [native title bar](../../macOS/UI/Shell.swift) reserves the same row as [Spokello Dev](../../macOS/Developer/DevApp.swift). macOS positions the three buttons. They stay in place when Overview opens. In the reference window the close button sits 14 pt from the top and left edges of the glass, with 25 pt below it before the logo. Include the entire window frame in visual checks.
- During a [page turn](../../macOS/UI/SetupMotion.swift) the form follows horizontal movement. Settle within 280 ms on release or return within 220 ms on cancellation. Let the old text fade before the new text is legible. Keep the primary action in place. Vertical scrolling, momentum and an active practice key must never turn a page. Require explicit action to grant access, download, connect or finish.
- **Open Spokello** moves the content of the last page up. The back arrow fades out in place. The [overview](../../macOS/UI/Shell.swift) follows from below at the same speed and settles in 380 ms. Keep the last button label stable. **Set up later** uses a short fade.
- With Reduce Motion, show a still mark, a still waveform and the full sentence immediately. Skip page motion, including the transition to the overview. Keep keyboard actions immediate and pause the wave while the app is obscured. Never delay interaction to finish an animation.
- Check matching states in light and dark. At 858 × 575, 960 × 680 and 1120 × 794 pt, review wrapping, focus, return paths and reachable actions. Include long translations, reduced effects and a configured profile. Inspect glass in a real window.

New profiles start with Whisper Small selected and automatic language detection. The download requires confirmation. Previous profiles keep their settings. **Set up later** preserves progress and leaves a completed profile ready for use.

## Current desktop interface

The 0.1.3 desktop interface uses **Iris**, a violet accent on neutral surfaces. Three different signals matter during a dictation. The app mark identifies Spokello, the moving bars show audio activity and the destination icon identifies the recipient app. It stays with the original field when that option is enabled. Only the separate [field check](MAC-SYSTEM.md) determines whether the app may insert text.

The Mac app uses AppKit and SwiftUI with system fonts and native menus. macOS supplies the destination icons. The display needs no web view, remote fonts or animation service. The GTK app uses the same visual priorities with platform-specific controls and shortcuts. The five bars of the Spokello menu bar logo respond to the microphone level on Mac. Reduce Motion keeps the recording indicator still.

The [control styles](../../macOS/UI/Motion.swift) follow Apple’s [motion](https://developer.apple.com/design/human-interface-guidelines/motion) and [toggle](https://developer.apple.com/design/human-interface-guidelines/toggles) guidance. Native switches retain their system appearance. Selection moves over 180 ms and incoming pages fade in over 140 ms. Input remains immediate. Check rapid reversals, keyboard control, reduced motion and locking during a transition.

## Choose the right level of detail

| Area | What stays visible | What appears on demand |
| --- | --- | --- |
| Overview | Quick copy of the latest dictation, readiness, word count, seven daily bars, dictations, speaking time, estimated time saved and active shortcuts | A direct route to the next missing requirement, followed by recent dictations when space permits |
| History | Search, sort order, favorite and archive status, app, date and the matching passage | Full text, original transcript, editing, copying, saving as a note and repeat transcription when audio is available |
| Notes | Search, project filter and list on the left, one continuous editor on the right | Project management, selected passage, destination and confirmation for a text action |
| Meetings | Call detection, manual recording and the saved meeting list | Source selection, consent, separate meters, elapsed time, transcription and analysis |
| [Dictionary](WOERTERBUCH.md) | Active project, displayed list, recognized form and spelling | Test a phrase, import, export and configure MCP |
| Settings | One group per related set of options with actions aligned on the right | Model details, permission guidance and consequences next to the action that causes them |

Use the sidebar label as the page name. A second large heading consumes space needed for recent work. Give missing prerequisites a direct action. For example, an absent local model should lead to that model's download before capture can begin. Keep the action accessible even when a model name or error spans several lines.

For a step-by-step account of each control, see [Using Spokello](OBERFLAECHE.md).

## Mac window and spacing

The [window](../../macOS/App/Main.swift) measures at least **858 × 575 points** including the transparent title bar. A new main window can start at up to 1,120 × 794 points, with available screen space and saved geometry taking precedence. Initial setup uses up to 874 × 724 points.

- The [sidebar](../../macOS/UI/Shell.swift) is 206 points wide. Navigation scrolls independently of the status area. Rows are 34 points high or 30 below a window height of 650 points. The selected row has a 10-point radius, semibold text and a tinted fill. Hover uses a softer fill.
- A standard `PageColumn` centers up to 930 points of content with 30-point horizontal margins. The overview allows 1,090 points and uses the available height without a page scroll.
- The [overview](../../macOS/UI/Overview.swift) tightens spacing below 635 points of content height. At 880 × 735 points or more, the main figure, chart and supporting metrics grow. The recent group fits three, two, one or no complete rows. Its heading disappears with the last row. Private mode hides recent text.
- [Setup](../../macOS/UI/GuidedSetup.swift) has six screens. The content is up to 480 points wide with a 31-point heading. The primary action stays below the scroll area.

## Color and material

The following sRGB colors come from `InterfaceTone` in the released [Mac components](../../macOS/UI/Design.swift). The first value in each pair is for light appearance.

| Role | Light | Dark | Increased contrast, light / dark |
| --- | --- | --- | --- |
| `whisper`, accent | `#6546AC` | `#DACBFF` | `#442780` / `#E4DBFF` |
| `whisperAction`, primary action | `#2D233E` | `#E9E1FF` | `#000000` / `#FFFFFF` |
| `actionLabel`, primary action text | `#FFFFFF` | `#171324` | `#FFFFFF` / `#000000` |
| `supportingText`, secondary information | `#4E4B5D` | `#C1BECF` | `#303034` / `#EAE9EF` |
| `page`, workspace | `#F7F6FD` | `#17161E` | `#FAFAFA` / `#0A0A0C` |
| `navigation`, sidebar | `#EBE9FA` | `#1F1D2A` | `#F6F6F7` / `#161617` |
| `surface`, grouped content | `#FEFEFF` | `#26242F` | `#FFFFFF` / `#1C1C1F` |
| `selectedRow`, selection | `#E6DFFF` | `#393152` | `#E6DFFF` / `#393152` |
| `edge`, boundaries | `#DAD7E8` | `#43414F` | `#838189` / `#93929A` |

Use `whisper` for selected text, selected symbols and small actions. Pair `whisperAction` with `actionLabel` for a primary button. Their brightness reverses in dark mode. Aim for at least 4.5 to 1 contrast for normal text on solid surfaces, including the selection. Translucent surfaces, system text and disabled controls can look different over an actual desktop.

[Setup and sidebar](../../macOS/UI/SetupAppearance.swift) use the window background and system glass where available. Reduce Transparency and Increase Contrast select the solid fallback. The main workspace retains its native material.

## Shared controls

- **Groups.** `panelSurface()` uses a continuous 14-point radius and a 0.7-point inner stroke at 78% edge opacity. Two black shadows sit on the outer surface. The near shadow uses 5.5% opacity, a 1.5-point radius and a one-point vertical offset. The diffuse shadow uses 4%, nine points and four points respectively. Group rows use 16-point horizontal and 13-point vertical padding, with dividers inset 16 points.
- **Segmented choices.** `ChoiceStrip` gives equal width to every option, with three points of padding and spacing. Standard and compact heights are at least 32 and 26 points. Outer radii are 12 and 10 points, with corresponding inner radii of nine and seven. A selected option uses a raised fill, semibold accent text and the VoiceOver selection trait. Light mode uses `surface`, dark mode `selectedRow`. Keyboard focus has its own underline. Left and right arrows move the focused selection. There is no violet selection frame.
- **Actions.** `PrimaryButton` uses a 10-point radius and minimum height of 36 points. The setup speech button measures 188 × 38 points with an 11-point radius. `SecondaryButton` has a thin border. `TextAction` provides compact in-app commands with rectangular hit areas, 62% opacity when pressed and 50% when disabled. Native menus retain their own affordances.
- **Search and help.** Search uses a nine-point radius and a one-point focus stroke in `supportingText`. `HelpButton` opens a 360-point-wide explanation on the current page. Put longer explanations there. Keep consequential warnings beside the recording, upload, deletion or retention action.
- **Status.** Use a text label alongside the indicator. Violet means active work, green means ready and orange indicates a missing prerequisite. A warning symbol identifies missing access and a lock indicates private mode. Accessible labels name the condition. The menu uses a red recording symbol to distinguish capture from speech processing and local metering.
- **Model downloads.** Reserve an 18 pt slot for the [status indicator](../../macOS/UI/Shell.swift) and leave 10 pt before the text. A neutral arrow with a progress ring replaces just the dot. The two lines continue to describe the active setup. Keep the percentage on the model card. After verification, show a green checkmark and brief confirmation. Skip the spring animation with reduced motion. Recording takes priority.

## Keep actions close to their effects

**First use and permissions.** Confirm microphone and insertion access separately. [Practice](../../macOS/UI/Audio.swift) runs in the active window and shows the recognized text there. The development build uses a simulated shortcut exercise.

**Audio and providers.** Show the active device for **System default** and keep an unavailable choice visible as **Not connected**. Idle levels are dots. Local metering belongs in **Audio & Language**. The spoken example belongs in setup. The button changes its label and symbol during recording and displays progress while processing. Place the result or error below the sentence, with model names and [timings](SPRACHE.md) in text. Show **Compare original** only when versions differ. Omit a timing bar if the values are missing or inconsistent. In the [model list](../../macOS/UI/LocalModelsPanel.swift), show the download size and device suitability before asking the user to proceed.

**History and notes.** Give a late search hit its own excerpt instead of always showing the opening sentence. Mark a match found only in the original. Keep year and month navigation visible while scrolling. The [note editor](../../macOS/UI/NotesView.swift) places the project, title, text, save status, character count and text actions on one surface. Mac autosave waits 600 ms after the last edit. Preserve the text until a pending save succeeds. Before sending a summary or prompt, distinguish a selection from the entire note and identify the receiving service.

**Meetings.** A 408-point call hint takes no keyboard focus and cannot begin recording. Keep the source, consent and subsequent cloud action separate. The three writing sections share a title and preserve all entries when switching segments. Show suggestions as proposals until the user accepts them. See [meetings](MEETINGS.md).

**General and privacy settings.** Use separate controls for appearance, login, optional clipboard use and review of uncertain corrections. Distinguish automatic update checks, a package ready for exit and a manual download. Changing text retention, stored audio or statistics has different effects. Show the relevant [data consequences](DATEN.md) before a destructive choice.

## Motion and recording feedback

The mark uses seven white rounded bars on a dark gradient. Small [icon exports](../../scripts/icon.swift) through 32 pixels use five for legibility. The menu bar uses a monochrome template and state-specific symbols. The native menu header measures 322 × 104 points. It hides personal details on lock. Protected views disable interaction and leave the accessibility tree while concealed.

| Signal | Timing and behavior |
| --- | --- |
| Opening | After 110 ms, the bars change height over 200 ms each with a 38 ms stagger. The return begins after 310 ms. The task ends and leaves no idle timer. |
| Shortcut press | Keycaps move over 110 ms and adopt the primary action colors. Text identifies the mode and confirms the gesture. |
| Audio level | The [recording strip](../../macOS/App/Overlay.swift) measures 164 × 58 points. Thirteen bars follow a symmetrical arc at 7.2-point center spacing. New levels contribute 68% on attack and 20% on release. |
| Destination | A 32-point icon changes without resetting the bars. An unknown app shows a question mark. A note has a note icon. VoiceOver names the app and distinguishes an unresolved field from a confirmed target. |
| Processing | The last meter shape blends over 160 ms into a wave of 13 bars. The wave repeats every 1.3 seconds without a timer until processing ends. Reduced motion keeps the indicator still. **General → Recording strip → Preview** uses two seconds of synthetic levels and one second of processing without microphone input. |
| Dictation errors | Startup checks and successful use of the original transcript stay silent. After five seconds without a usable signal or voice, a single warning appears above the recording strip without taking focus. It disappears after three seconds or when recording stops. Reduce Motion retains the red outline and VoiceOver announcement. |

Center the strip 24 points above the bottom of the visible work area. The strip has no controls and never takes focus. On multiple displays, use the screen containing the largest share of the target window. If bounds are unavailable or off screen, stay near the pointer. The interactive picker follows the pointer after a click.

With Reduce Motion enabled, skip the opening pulse, key travel and page transitions. Use distinct quiet forms for recording and processing. Nobody has to wait for an animation before acting. Cancel view-bound work when its view leaves. Ordinary dictation keeps running across app changes, while leaving the spoken setup exercise cancels it.

## Installation

The [disk image](../../scripts/dmg-art.swift) opens in Finder with static Retina artwork and a single installer icon. The layout uses a 640 × 494 point window with a 112-point icon at (320, 218) relative to the top-left corner. Opening the image alone launches nothing.

Double-clicking **Install Spokello** opens a 640 × 380 point window. The [installer wave](../../scripts/installer-art.swift) uses 23 bars with a 3.2-second left-to-right pulse. Dragging enlarges the wave and highlights Applications. The animation runs at up to 24 frames per second, pauses while obscured and becomes static with Reduce Motion. The target highlight stays visible. This animation uses no microphone or network.

Clicking the folder, pressing Return and dropping the app request the same action. Canceling or dragging away leaves the destination unchanged. An update requires confirmation and a closed app. See [building and installing](BUILD.md).

## Windows and Linux

The GTK client shares [controls](../../linux/src/ui.rs) and [desktop styles](../../linux/src/desktop.css) across the two platforms. Panels use a 14-pixel radius, one-pixel outline and subtle shadow. Buttons and inputs use nine-pixel corners. Selected navigation has a tinted background and heavier type. Segments use a filled selection and a separate keyboard focus indicator.

Keep platform-native text editing, window controls and keyboard conventions. Put system-specific access requests next to the affected feature. Separate launch at login from staying active in the background. The history month picker and the note list should remain accessible in a narrow window. Save pending edits before changing pages and restore a clear selection and save state when reopening.
