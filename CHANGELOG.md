# Changelog

All notable changes to Notchly. Versions follow [semantic versioning](https://semver.org).

## 1.4.0 — 2026-12-29

### Added

- Optional Bluetooth and Downloads activities, app volume, Messages replies and volume key handling. All five start off and remember the user’s choice.
- AI Usage can show organization reports from OpenAI and Anthropic. Connection is optional. Admin keys use the Mac’s Keychain.
- System playback metadata when MediaRemote permits it. Music and Spotify retain their native bridge.
- Direct video links in Tray with optional trimming, cancellation and local storage.

- **Drag Shelf** holds file references while you work. Shake during a file drag to open it.
- **Allow Once** and **Deny** for Claude Code and Codex permission requests. Turn on this option in Agents settings and connect each agent.
- New Pomodoro timers keep the 25-minute default after relaunch. Existing and custom values stay in place.

- **Convert files in the Tray:** right-click a file › Convert to: images to PNG, JPEG, HEIC or PDF, videos to MP4 or
  M4A audio, documents (TXT, RTF, RTFD, DOCX, DOC, ODT) to plain text or PDF. The result appears in the Tray.
- **Glass look** for the open notch (Settings › General, macOS 26 and later). The closed notch stays black.
- A release copy that runs outside Applications offers to move there once per version. It never
  replaces a newer copy and keeps the old one in the Trash when it replaces an older one.
- Calendar: a Today button, "Now" and "in 10 min" labels on events, and a New Event button on a free day.
- Widgets share one header and say what to do when they are empty, loading or failing.

- **Hide in full screen** (Settings › General › Displays, on by default): while a full-screen app or video owns a
  display, that display's closed notch shows nothing and hover does not open it. Shortcuts still open it.
- **Swipe** down with two fingers on the closed notch to open it; swipe up on the top bar to close it.
- **Sound output picker:** click the device name in the Volume widget to choose where sound plays.
- **Edit Widgets** in the Nook. Drag widgets to reorder them, or use the menu. Select a widget from the gallery to add it.
- The Music tab says when macOS does not let Notchly read Music or Spotify, and opens the Automation settings.
- Empty Music tab: **Open Music** and **Open Spotify** buttons. Calendar widget: **Allow Calendar** button.
- `scripts/sign-and-notarize.sh` and `docs/RELEASING.md`: Developer ID signing and notarization for the owner.

### Changed

- Notchly's own notch shape, motion, colours and spacing replace values that were taken from NotchNook. The focus
  timer starts at 25 minutes on new installs; an existing install that never changed it keeps 10 minutes. The handle
  on displays without a notch is 200 × 6 pt and the content padding is 14 pt for everyone who did not set their own
  (General settings you changed are kept). The Slower and Slowest opening speeds are a little slower than before.
- Only a release build in Applications uses your data. Development and test copies (any other bundle ID, a build
  without the release marker, or the bare binary) keep their own data in `~/Library/Application Support/NotchlyDev`.
- Settings rows, Clipboard cards, agent cards, calendar days and the closed-notch wings are named for VoiceOver.

- Calendar access is asked for when you press **Allow Access**, not at launch.
- **Clear history** (Clipboard) and **Clear tray** need a second click within 3 seconds.
- Tab content comes in from the side of its icon in the dock; the timer and battery digits roll.
- Smaller text is easier to read: secondary text now meets WCAG AA contrast (4.9:1, was 2.7:1).
- Every round icon button has a VoiceOver name and a tooltip; the timer ruler works with VoiceOver.
- Test runs (`--selftest`, `--snapshot`, `--pet-reel`) use a temporary folder, and `NOTCHLY_HOME=<dir>` gives a
  dev copy its own data, preferences and agent hook files. A sandboxed copy never updates itself.
- `make-app.sh --run` stops only the copy it built, not the one in Applications. `NOTCHLY_BUNDLE_ID` builds a dev copy.

### Performance

- Settings and the Welcome Tour are released when closed, so their animations stop.
- Reduce Motion is read once and kept current by a notification.
- Now Playing polls every 2 s while playing (6 s paused); the visualiser and spinners draw in a Canvas.
- Repeating timers carry a tolerance; mascot frames use fewer fill operations.
- Roaming mascots look at the window list every 2 s instead of every 0.5 s while they stand still.

### Fixed

- A notch opened with ⌃⌘1–7, the menu bar menu or `--open` no longer closes at the first mouse move. It stays open
  until the pointer has been on it, you click elsewhere, or press Esc.
- A display change (a display added, removed or rearranged) no longer closes an open notch or loses what you typed
  in it; only displays whose layout changed get a new notch window.
- The Mac no longer wakes to a notch that stays open: sleep closes it, and wake checks the displays again.
- On a second display, the pointer at the very top edge now opens that display's notch.
- The timer ruler no longer cuts off the numbers at its edges.

- **Show on › Main display** now means the display with the menu bar. Before, it meant the display with keyboard
  focus, so the notch could move to an external display when Settings was open there.
- Settings saved by an older version are kept when a new version adds a setting; before, the whole group could go
  back to its defaults.
- An agent that was killed (no `Stop` or `SessionEnd` event) no longer shows "Working" for ever: after 30 minutes
  with no event its session becomes idle. A session that waits for your answer is not changed.
- Tray files on a disk that is not mounted are kept and come back when the disk is mounted; before, they were removed
  from the tray at launch.
- `--open <tab>` reads the tab that follows it, so it works together with other flags (`--open music --dock`).

## 1.3.0 — 2026-11-25

### Added

- **Grok Build, Antigravity and Factory Droid** sessions in the Agents tab, each with its own mascot. Settings › Agents &
  AI Usage has a **Connect** button for each agent (also Codex and Gemini CLI).
- **Mascots act out the work.** 18 kinds of work, each with its own prop: reading, editing, writing, terminal, tests,
  build, git, push, install, delete, download, search, web, helper, question, plan, app connector and other tools.
  Shell commands are sorted by what they do, so `npm test` shows the test act.
- **Stopped mood:** the mascot skids to a stop when you interrupt the agent.

### Changed

- Mascot motion: crouch, stretch and squash on each hop, breathing, uneven blinks, eye movement, idle fidgets, and a
  short reaction when the mood changes (wake-up yawn, startle, flinch, "got it", confetti).
- Grok sessions that read the Claude Code hooks now show as Grok, not Claude, and a closed Grok session no longer
  comes back as Done.

## 1.2.2 — 2026-11-24

### Fixed

- An agent session you stop with Esc in Claude Code now shows **Stopped**. Before this fix it stayed on **Working**
  until the next prompt, because Claude Code sends no hook when you interrupt it.
- Updates no longer leave the downloaded zip (about 1.5 MB) in the temp folder; it is deleted after it is unpacked.

## 1.2.1 — 2026-11-02

### Fixed

- The "Notchly is ready" update alert now has **Later** as its default button. The alert takes keyboard focus, so
  before this fix a Return key press meant for another app restarted Notchly into the update.

## 1.2.0 — 2026-11-02

Updating from 1.1.0: choose **Check for Updates…**, download the release and replace the app one more time. From 1.2.0
on, Notchly updates itself.

### Added
- **Automatic updates.** Notchly checks GitHub at launch and every 6 hours, downloads a newer release, checks its
  SHA-256, bundle ID, version and signature, and asks to restart; **Later** installs it when Notchly quits. **Check for
  Updates…** now offers **Install and Restart**. Turn it off in Settings › About. When the app cannot replace itself
  (for example when it runs from a read-only place), it opens the release page as before.
- **A mascot for each coding agent.** Pixel characters for Claude Code, Codex and Gemini CLI replace the Claude pet. Each
  one acts out its agent: it naps, thinks, reads, types while it runs commands, waves when the agent needs you,
  celebrates when a turn finishes and sweats when a step fails.
- **Roaming mascots.** While an agent has a session, its mascot walks along the bottom of the screen and hops onto the
  tops of your windows. When the agent needs you or finishes, the mascot drops out of the notch with a speech bubble
  ("website: OK to go ahead with “Deleting files”?"). Turn it off in Settings › Agents › **Roam the screen**. Under
  Reduce Motion the mascot does not walk.
- The Agents tab shows the agent's own plan (its to-do list) as a checklist with a "2 of 4 done" count.
- Gemini CLI events (`BeforeAgent`, `BeforeTool`, `AfterTool`, `AfterAgent`) are read like Claude Code's.

### Changed
- **The Agents tab speaks plain words.** Steps read "Reading Design.swift", "Running tests", "Sharing changes" or
  "Using Github: create issue" instead of tool names such as `Bash`, `Grep` or `mcp__github__create_issue`. Each step
  has a check, a spinner or a cross. The tool mix bar is replaced by one line: steps, files changed and hiccups. The
  tool name and its input stay in the tooltip.
- A permission request names the step the agent wants to take ("OK to go ahead with “Deleting files”?").

### Security
- Mascot panels follow **Show notch in screenshots** live, so a bubble never shows in a screen share after the setting
  is turned off.

## 1.1.0 — 2026-11-01

### Security
- Release builds use the hardened runtime, with entitlements for the camera, calendars, location and Apple Events, so
  injected code cannot borrow Notchly's permissions.
- Clipboard history also skips auto-generated items and anything copied in a known password manager, ignores text over
  1 MB, and is left out of Time Machine. The data folder is owner-only (0700, files 0600).
- The agent socket refuses other users, reads connections in parallel so a slow client cannot stall Claude's hooks,
  and keeps at most 32 sessions.
- Installing hooks writes through a symlinked `settings.json`, keeps its file mode, refuses to overwrite a change Claude
  Code made at the same moment, and shell-quotes the script path.
- Calendar **Join** opens only https (http is upgraded), Zoom and Teams links.
- Update checks only open release pages of this repository on github.com.
- Weather sends coordinates rounded to about 1 km.
- **Show notch in screenshots** is off by default for new installs, so screenshots and screen shares leave out clipboard
  history (where the capture app respects it). Existing installs keep their setting.
- Release zips get a GitHub build provenance attestation; CI actions are pinned to commit SHAs.

### Fixed
- The AI usage scanner reads transcripts instead of memory-mapping them, which could crash if a file shrank mid-scan.

### Added
- **Claude pet** in the Agents tab and beside the closed notch. It naps when nothing runs, thinks, works with a prop for
  each tool (reading, editing, running commands, searching, browsing), waves when Claude needs you, celebrates when a turn
  finishes and sweats when a tool fails. Turn it off in Settings › Agents. It stays still under Reduce Motion.
- **Agents tab, Focus layout** (new default): a pet card with what the agent is doing in words, tools used, files
  changed and elapsed time; a switcher between sessions; an attention banner with **Go to Terminal**; a timeline of
  every step with its folder and duration; and a bar showing the mix of tools this turn. Grid and List remain.
- Agent sessions record the full prompt, turn count, per-step durations, files changed and failed tools. The context
  menu can copy the prompt, reveal the project in Finder, go to the terminal and clear finished sessions.
- The Agents tab can connect Claude Code itself when no hooks are installed.
- The Agents tab icon shows a badge while a session needs you.
- **Welcome tour** on first launch: five short pages with illustrations that pick your Nook widgets, connect Claude Code
  and set launch at login. Open it again from the menu bar (**Welcome Tour…**) or Settings › About.
- Design system: spacing and radius scales, semantic colors, hairline card edges, and shared button, key cap and
  status dot components.
- **Check for Updates…** in the menu bar menu and in Settings › About. It asks GitHub only when you click.
- Settings › About shows the version and links to the website, source and issue tracker.
- Opening Notchly again (Finder, Spotlight, Launchpad) while it runs shows Settings.
- Website: FAQ, link previews for social sites, and an accurate list of network calls.
- Contributing guide, security policy, issue and pull request templates.
- The menu bar menu links to the website and to the issue tracker.
- Releases include a SHA-256 checksum.

### Fixed
- Turning off navigation shortcuts now releases ⌃⌘1–7 so other apps can use them.
- Launch at login shows errors and the "needs approval" state instead of failing silently.
- Display settings (which screens, notch fine-tune, screenshots) apply right away.
- A second running copy of Notchly no longer stacks a second notch or takes over the agent socket.
- Seeking in Music keeps sub-second precision.
- Prompter scripts save after you stop typing instead of on every keystroke.
- `make-app.sh` stops when the build fails instead of packaging an older binary.
- External tools run by Notchly (Shortcuts) can no longer hang on a full stderr pipe.

### Changed
- Closed-notch agent activities no longer rebuild on every tool call; their views follow the session store directly.
- Music's level bars stop redrawing while playback is paused.
- The navigation dock's selection slides between tabs.
- Removed the microphone, speech and Downloads permission texts. No feature uses them yet.
- LRCLIB requests name Notchly and its version in the User-Agent, as LRCLIB asks.
- CI builds every branch, uploads notch snapshots, and publishes releases from a separate job. A release tag must match the version in `Info.plist`.

## 1.0.0 — 2026-10-31

First public release: notch shell with hover and click open, Nook widget grid (15 widgets), Music with synced lyrics,
Calendar, Tray, Prompter, Clipboard history, Agents (Claude Code hooks), AI usage, live activities and a settings window.
