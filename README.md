# Notchly

[![Build](https://github.com/SuzalShrestha/notchly/actions/workflows/build.yml/badge.svg)](https://github.com/SuzalShrestha/notchly/actions/workflows/build.yml)
[![Latest release](https://img.shields.io/github/v/release/SuzalShrestha/notchly)](https://github.com/SuzalShrestha/notchly/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)

Notchly turns the MacBook notch into a small panel for music, files, your calendar, clipboard history and coding agents.
Point at the notch and it opens. Move away and it closes.

**Website:** https://suzalshrestha.github.io/notchly/ · **Download:** [latest release](https://github.com/SuzalShrestha/notchly/releases/latest)

[![Watch the 1-minute launch film](docs/img/launch-poster.jpg)](https://suzalshrestha.github.io/notchly/video/notchly-launch.mp4)



https://github.com/user-attachments/assets/53fe51a1-182b-4129-afd0-3e4c19074752



![The open notch, Nook tab](docs/img/open-nook.png)

Notchly is an independent, MIT-licensed project inspired by [NotchNook](https://getnotchnook.com/). It is not affiliated
with NotchNook or lo.cafe. It ships none of NotchNook's images, fonts or text. The notch shape, motion, colors and spacing are original.
Existing preference keys remain compatible with older releases.

## What it does

| Tab | ⌃⌘ | What you get |
|---|---|---|
| Nook | 1 | A row of widgets you pick: music, calendar, weather, focus timer, to-dos, activity, AI usage, Pulse (CPU, memory, network), clipboard, notes, tray, volume, Shortcuts, mirror, quick apps |
| Music | 2 | Artwork, scrubber, transport and synced lyrics for Spotify and Apple Music |
| Calendar | 3 | Day strip, agenda, Join buttons for Meet, Zoom, Teams and Webex, and a quick event composer |
| Tray | 4 | Drop files on the notch; drag them out, AirDrop or share them later |
| Prompter | 5 | A teleprompter right under the camera, with countdown and speed control |
| Clipboard | 6 | Searchable history of text, links, colors, images and files, with favorites |
| Agents | 7 | Each coding agent session live, in plain words: the agent's plan as a checklist, each step ("Reading index.html", "Running tests") with a check or spinner, files changed, and an alert when it needs you. A mascot for each agent (Claude Code, Codex, Gemini CLI, Grok Build, Antigravity, Factory Droid) acts out what it is doing, walks on your windows and drops out of the notch to tell you when it needs you or finishes |

When the notch is closed it shows **live activities** beside the camera: the playing song, a running timer, an upcoming
meeting, charging, an agent at work, a volume change, or the number of files in the tray.

On a Mac without a notch, or on an external display, Notchly shows a thin handle at the top of the screen instead.

## Install

1. Download `Notchly.zip` from the [latest release](https://github.com/SuzalShrestha/notchly/releases/latest) and unzip it.
2. Move `Notchly.app` to Applications.
3. The build is ad-hoc signed, not notarized. On first launch, open System Settings › Privacy & Security and click
   **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Notchly.app`.

Needs macOS 14 or later on Apple silicon. Before you allow it, check that the zip was built from this repository by its
release workflow (needs the [GitHub CLI](https://cli.github.com)):

```bash
gh attestation verify Notchly.zip --repo SuzalShrestha/notchly
```

Each release also has a `Notchly.zip.sha256` file. It catches a broken download but, sitting next to the zip, cannot
prove who built it: `shasum -a 256 -c Notchly.zip.sha256`.

Notchly lives in the menu bar (no Dock icon). Open it again from Applications at any time to bring up Settings.
From 1.2.0 on, Notchly updates itself: it checks GitHub at launch and every 6 hours, verifies the download (SHA-256, bundle ID, version, signature) and asks to restart. Turn it off in Settings › About. Version 1.1.0 and older can only open the release page: use **Check for Updates…**, download the zip and replace the app in Applications once.

### Connect Claude Code

The welcome tour, the empty Agents tab and **Connect** on the Claude Code row in Settings › Agents & AI Usage all do the same thing: it adds a small script to the `UserPromptSubmit`, `PreToolUse`,
`PostToolUse`, `Notification`, `Stop` and `SessionEnd` hooks in `~/.claude/settings.json`. Your other hooks stay; the first
time, the old file is backed up as `settings.json.notchly-backup`. New Claude Code sessions then show up in the Agents tab.
**Remove** takes them out again.

### Approve a request

Turn on **Answer permission requests in the notch** in Settings › Agents & AI Usage.
Select **Connect** if shown. Restart the agent and review any hook trust prompt.
The feature is off by default. Previously connected approval hooks resume when you turn it back on.

Read the full command and input in the Agents tab before you select **Allow Once**.
Use **Deny** to refuse or **Ask in Terminal** to return control to the agent.
No decision is sent if the app is closed, the input is invalid or too long, or the hook times out.
The agent then applies its normal permission rules. The hook waits up to 90 seconds for Claude Code and 30 seconds for Codex.
Tool input can contain secrets. Avoid sharing the notch on screen while you review it.

### Connect other agents

Settings › Agents & AI Usage has one row for each agent. **Connect** adds the same script to that agent's hook file and
**Remove** takes it out; your other hooks stay, and a shared settings file is backed up once as `*.notchly-backup`.

| Agent | Hook file |
|---|---|
| Grok Build | `~/.grok/hooks/notchly.json` (Notchly's own file) |
| Antigravity | `~/.gemini/config/hooks.json` |
| Codex | `~/.codex/hooks.json` |
| Gemini CLI | `~/.gemini/settings.json` |
| Factory Droid | `~/.factory/settings.json` |

Grok and Antigravity payloads in the self-tests come from real `grok` 1.0.70 and `agy` 1.2.12 runs. The Codex, Gemini CLI
and Factory Droid installs are not yet tested with real sessions.

## Optional tools

In a release build, open **Settings → Live Activities → Optional access**. All five switches start off
on a fresh install or upgrade. The app remembers each choice and resumes enabled services at launch.
If you revoke a permission, check **Open Privacy & Security** in this pane. After you allow access, switch the tool off and on.
Development and test copies disable these switches to protect the real folders, audio devices and system controls.
Mixer levels reset on quit. Capture starts only when you lower a slider.

- **AirPods and Bluetooth** checks connections about every 30 seconds. A new connection shows the lowest reported battery level when available.
- **Downloads** shows the number of active files and total bytes received. It detects temporary names and file growth. A stalled file drops out after 15 seconds. This estimate can include other growing files.
- **App volume** adds a sliders button to the notch. Play audio, then adjust the app. The mixer requires macOS 14.2 or later and an output-only device. It lists active audio processes, so an app with multiple audio helpers can have multiple sliders. Set a slider to 100% to stop its tap. Switching outputs resets the mix.
- **Messages** adds a speech bubble. Open it to read the latest 100 message rows, newest first. Select a chat, check its name, enter your reply and select Send. Refresh to see new messages. Attachments and rich-only messages have placeholders. Check Messages before retrying an unconfirmed send.
- **Replace volume HUD** handles unmodified volume and mute keys while a closed notch can show feedback. Leave Show volume in notch enabled. Without Accessibility, macOS handles the keys. Brightness stays with macOS.

To save a video, select **Download Video** in Tray or use the download icon beside your files.
Enter a direct HTTP or HTTPS link ending in MP4, MOV or M4V. Prefer HTTPS. System transport policy can block plain HTTP.
Optionally enter start and end times in seconds. Trimming exports an MP4. Redirects and web pages are unsupported.
Download only files you have permission to save. Removing a Tray reference leaves the file in the app data folder under Videos.

## AI Usage

The widget counts tokens from local Claude Code and Codex logs offline. It never sends those logs to a provider.
To add one organization, open **Settings → Agents & AI Usage → AI Usage · Organization API**.
Choose a provider, enter an Admin API key you are authorized to use and select **Connect**.
An Admin key can have broad privileges. Only connect one on a trusted Mac.
Notchly makes read-only requests. Select **Refresh** for a new report.
After the widget first appears, it checks every ten minutes while the app runs.

- [OpenAI organization reports](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage) show completion input and output tokens and organization-wide costs.
- [Anthropic reports](https://platform.claude.com/docs/en/manage-claude/usage-cost-api) show message tokens including cache use and organization-wide costs. If available, the first named model group with a [request rate](https://platform.claude.com/docs/en/manage-claude/rate-limits-api) shows its configured requests per minute.
- Reports cover the UTC day and can lag. Costs include other API products. Local counts use your Mac’s day. The rate is a configured ceiling. These APIs do not expose remaining Claude Pro/Max or ChatGPT Plus five-hour or weekly subscription allowances.

## Privacy

Notchly requires no account and has no analytics or telemetry. Local data stays in
`~/Library/Application Support/Notchly` and the app's preferences. Optional Admin keys stay in this Mac’s Keychain.
The app uses these services:

| What | Service | Sends |
|---|---|---|
| Optional OpenAI organization reports | `https://api.openai.com` | Admin key in the Authorization header, UTC day and bucket size for completion usage and costs. |
| Optional Anthropic organization reports | `https://api.anthropic.com` | Admin key in x-api-key, API version, UTC day and bucket size for message usage and costs, plus a rate limits request. |
| Organization credentials | macOS Keychain | After successful validation, a device-only item stores the entered key under `com.sujal.notchly.organization-usage` in release builds. Development builds use a separate service. Tests use a mock. |
| Weather widget | [Open-Meteo](https://open-meteo.com) | Approximate coordinates, or the place name you typed |
| Synced lyrics (can be turned off) | [LRCLIB](https://lrclib.net) | Track title, artist, album and length |
| Spotify album art | Spotify's image CDN | The artwork URL Spotify reports |
| Tray video download | Host of the direct media link | After you select Download, a GET request includes the path and query. No website extractor or sign-in. |
| Messages replies | Apple Messages | The selected conversation and reply after you select Send. Your normal messaging plan applies. |
| Updates (at launch and every 6 hours, can be turned off; or when you click) | GitHub API and release downloads | Nothing beyond the request |

The installed app dynamically loads Apple’s private MediaRemote framework to read system Now Playing information
and control supported players. macOS may restrict it. Music and Spotify keep their AppleScript bridge when
system data is missing. Browser and other system metadata never goes to the lyrics service. No playback queue is inferred.

Provider requests require an explicit connection. They reject redirects and use no browser cookies, other apps’ keys or agent authentication files.
**Disconnect and remove key** stops sync and deletes the Keychain item. If deletion fails, retry until the key entry field returns. Disconnect does not revoke the key at the provider.

Local AI usage is read from Claude Code and Codex logs. Agent events arrive over a Unix socket that only your user can open.

### Permissions macOS may ask for

| Permission | Used by |
|---|---|
| Automation (Spotify, Music, Messages) · `NSAppleEventsUsageDescription` | Read playback, control players or send a reply to the selected chat. Messages Automation is used only on Send. |
| Bluetooth · `NSBluetoothAlwaysUsageDescription` | The optional connection monitor reads the Bluetooth report from system_profiler. |
| Files & Folders · `NSDownloadsFolderUsageDescription` | The optional Downloads monitor checks names and sizes in ~/Downloads, including Safari download packages. |
| Audio Capture · `NSAudioCaptureUsageDescription` | A slider below 100% routes that process through a private Core Audio tap. Samples stay in memory and are never saved. |
| Full Disk Access | The optional Messages panel opens ~/Library/Messages/chat.db read-only. The grant is broad. Enable it manually only if you want this feature. |
| Accessibility | The optional volume listener handles system media key events. Enable it manually in Privacy & Security. |
| Calendars | Showing events and adding the ones you create |
| Location | Local weather; deny it and set a place in Settings instead |
| Camera | The Mirror widget, only while it is on |

## Uninstall

1. In Settings › Agents & AI Usage, select **Disconnect and remove key** if connected. Wait for the empty key field before you delete preferences. Select **Remove** on each connected agent's row.
2. Quit Notchly from the menu bar and delete `Notchly.app`.
3. Optionally delete your data:

```bash
rm -rf ~/Library/Application\ Support/Notchly
defaults delete com.sujal.notchly
```

## Troubleshooting

- **Nothing appears at the top of the screen.** Check Settings › General › Displays. On a screen without a notch the
  resting notch is a thin handle; point at the top center to open it.
- **Notchly asks to move to Applications.** A downloaded copy that runs from Downloads or a disk image uses your normal
  settings, but cannot update itself or open at login until it is in Applications (or ~/Applications). The offer appears once per version. Choose
  **Move to Applications**, or drag it there in Finder.
- **Settings or history are missing.** A copy you built yourself without `NOTCHLY_RELEASE=1` is a development copy and
  keeps separate data in `~/Library/Application Support/NotchlyDev`. Use the release from GitHub, or build with
  `NOTCHLY_RELEASE=1 ./make-app.sh`.
- **macOS says the app is damaged or cannot be opened.** It is quarantined because it is not notarized; see step 3 of Install.
- **Music shows nothing.** Allow Notchly to control Spotify or Music in System Settings › Privacy & Security › Automation.
- **Agents tab stays empty.** Install the hooks (above), then start a *new* Claude Code session.
- **⌃⌘1–7 clash with another app.** Turn off navigation shortcuts in Settings › Keyboard Shortcuts.

Still stuck? [Open an issue](https://github.com/SuzalShrestha/notchly/issues/new/choose).

## Build, test, run

```bash
./verify.sh            # release build → build/Notchly.app, self-tests, PNG snapshots in build/snapshots
./make-app.sh --run    # build and launch
```

Works with Xcode or with only the Command Line Tools. With only the Command Line Tools, the scripts use the macOS 26.5 SDK
when it is installed: the macOS 27 SDK turns `@State` into a macro whose plugin ships only with Xcode.

Launch flags: `--selftest` (assert checks for all parsers and state machines), `--snapshot <dir>` (render every notch
state, widget and Settings pane to PNG), `--open <tab>` (open the notch at launch), `--settings` (open Settings at launch), `--dock`
(run as a regular app so UI-testing tools can see it).

Test runs use a temporary folder, never your data. To run a separate dev copy next to the installed app:

```bash
NOTCHLY_BUNDLE_ID=com.sujal.notchly.dev ./make-app.sh
NOTCHLY_HOME=/tmp/notchly-dev build/Notchly.app/Contents/MacOS/Notchly --open nook
```

Only the installed copy (in Applications) uses your data. Any other copy, started from a terminal, with `open` or from
Finder, keeps its data, preferences, agent socket and hook files in `~/Library/Application Support/NotchlyDev/<bundle ID>`
(or in `NOTCHLY_HOME` when set). It does not update itself, register a login item or send Apple Events.
`scripts/isolation-test.sh` checks this rule without starting the app. Release signing and notarization: see [docs/RELEASING.md](docs/RELEASING.md).

Every push builds the app, runs the self-tests and uploads the snapshots on GitHub Actions. Pushing a `v*` tag that
matches the version in `Info.plist` also publishes a release with `Notchly.zip` and its checksum.
The website is plain HTML in [`docs/`](docs/), served by GitHub Pages.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the code layout and guidelines, and [CHANGELOG.md](CHANGELOG.md) for what changed.

## Feature coverage compared with NotchNook

| NotchNook feature | Notchly | Notes |
|---|---|---|
| Notch shell: hover open, click open, swipe, Esc, haptics, multi-display, notchless handle, hide in full screen | yes | |
| Navigation dock (compact / icons / dots) + ⌃⌘1–7 | yes | |
| Nook widget grid + reorder | yes | right-click a widget and choose Edit Widgets to drag, remove or add widgets |
| Widgets: media, calendar, weather, timer, to-dos, activity, AI usage, pulse, clipboard, notes, tray, volume, shortcuts, mirror, quick apps | yes (15/15) | |
| Music tab: artwork, scrubber, transport, synced lyrics (LRCLIB), output picker | yes | Music and Spotify plus optional system data when available. No queue. |
| Media live activity + visualizer | yes | bars are simulated, not an audio tap |
| Volume HUD | yes | optional volume key interception, system brightness unchanged |
| Tray: drop, thumbnails, drag out, AirDrop, share, persist, convert | yes | converts images, video and documents; direct video links with optional trimming |
| Clipboard history: 7 filters, search, favorites, retention, skip passwords, excluded apps | yes | no categories |
| Calendar tab: day strip, agenda, Join links, new-event composer, upcoming-meeting activity | yes | |
| Weather (Open-Meteo) | yes | no air quality |
| Timers / Pomodoro + live activities | yes | no focus music, no rain ambience |
| Prompter: auto-scroll, speed, countdown, scripts | yes | no voice-follow mode |
| Agents: hook bridge for Claude Code, Grok, Antigravity, Codex, Gemini CLI, Droid (unix socket), sessions, plan checklist, plain-language steps, alert activity, roaming mascots per agent | yes | hooks install only on a button press (tour, empty Agents tab, Settings); optional one-time permission decisions for Claude Code and Codex; Codex, Gemini CLI and Droid hooks not tested with real sessions; mascots are click-through |
| AI usage (local token scan of Claude Code + Codex logs) | yes | optional OpenAI and Anthropic organization reports, USD costs and an Anthropic model group rate |
| Battery live activity | yes | |
| Glass look (open notch) | yes | macOS 26 and later |
| Drag Shelf | yes | Shake while dragging files. Drop them on the shelf, then drag them out or choose To Tray. |
| Messages, Downloads, Bluetooth, per-app volume | opt-in | See Optional tools and the live checks in docs/ship/TEST_CASES.md |
| Terminal and lock-screen widgets | no | Terminal excluded by owner. No confirmed public lock-screen integration. |
| Automatic updates | yes | GitHub releases only; HTTPS + published SHA-256, no separate publisher signature |

## License

[MIT](LICENSE). Security issues: see [SECURITY.md](SECURITY.md).
