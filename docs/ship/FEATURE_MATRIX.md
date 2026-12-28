# Feature matrix

Source of truth: `feature-matrix.csv`. Regenerate with `scripts/matrix.py`.

Counts: blocked 15, done 42, done-live-unverified 16, total 73

Sources: README = README.md, SITE = docs/index.html, CL = CHANGELOG.md, NN = https://getnotchnook.com/ (read 2026-12-28), BUG = found in this review, BR = branch or worktree named in the row.

| id | area | feature | source | before | work | status | proof |
|---|---|---|---|---|---|---|---|
| C01 | Core | Hover opens the notch (notched display) | README | worked | Hover zone moved to NotchGeometry with a self-test; top edge (y = maxY) counts | done-live-unverified | NotchGeometry.selfTest in verify-2-final.txt (selftest: ok); live pointer test not possible: posted events need Accessibility permission (hover-test.txt) |
| C02 | Core | Click opens the notch when hover is off | README | worked | Unchanged | done-live-unverified | Code NotchView.onTapGesture; live pointer test not possible: posted events need Accessibility permission (hover-test.txt) |
| C03 | Core | Moving away closes the open notch (0.15 s) | README | worked | Close rule closesOnLeave, self-tested | done-live-unverified | selftest; live pointer test not possible: posted events need Accessibility permission (hover-test.txt) |
| C04 | Core | Notch opened by shortcut, menu or --open stays open | BUG | closed on the first mouse move anywhere | pointerEntered flag: leave-close only after the pointer visited the notch | done | selftest closesOnLeave; live: --open nook stays open with pointer away (screens/live-open-nook-builtin.png, pixel probe 37 37 37) |
| C05 | Core | Esc closes the open notch | README (Shortcuts pane) | worked | Routes through closeNow (also resets click-through) | done-live-unverified | Code App.swift key monitor; keyboard injection blocked like the pointer (hover-test.txt) |
| C06 | Core | Click in another app closes the notch | CL 1.0 | worked | Uses closeNow | done-live-unverified | Code NotchManager.mouseDown; clicks were not injected into the owner's apps on purpose |
| C07 | Core | Keep open while typing | README | worked | Part of closesOnLeave | done | selftest (verify-2-final.txt (selftest: ok)) |
| C08 | Core | Thin handle on displays without a notch | README | worked | Top-edge zone self-tested | done | snapshot closed-notchless.png; live window on BenQ at (480,-1080) 960x420 (window list in TEST_CASES.md) |
| C09 | Core | One notch per display, multiple displays | README | worked; pointer at the top edge of a 2nd display mapped to display 1 | NotchGeometry.contains includes the top edge | done | selftest contains(); live: 2 panels, built-in + BenQ (TEST_CASES.md) |
| C10 | Core | Show on › Main display = menu-bar display | BR claude/project-research-improve-03e5a5 (8cd9448) | used the key-window display | Cherry-picked | done | Commit 8cd9448 port; code wantedScreens() |
| C11 | Core | Display change keeps an open notch and typed text | BUG | every change rebuilt all panels | Panels keyed by NotchLayoutKey; unchanged displays keep their window | done-live-unverified | Code NotchManager.rebuild; displays cannot be plugged or unplugged from this session |
| C12 | Core | Sleep and wake | Brief | no handling | Close on sleep; re-check displays 1 s after wake and session switch | done-live-unverified | Code NotchManager.start; sleeping the owner's Mac is not allowed in this run |
| C13 | Core | Spaces | Brief | panels joined all Spaces | Space change keeps panels in front and re-checks full screen | done-live-unverified | Code spaceChanged(); Space switch needs input injection (blocked) |
| C14 | Core | Hide in full screen | Brief; NotchNook 1.5.4 notes a full-screen fix for screens without a notch (https://notchnook.macupdate.com/, third-party listing) | notch wings showed over full-screen apps | Setting (default on); full-screen detection from window bounds, no permission | done-live-unverified | selftest isFullScreen; window bounds readable without permission (tested); entering full screen needs input injection |
| C15 | Core | Relaunch and single instance | CL 1.1 | worked | Unchanged; dev copy uses its own bundle ID | done | live: second copy exits 0, first keeps running (TEST_CASES.md) |
| C16 | Core | Settings survive an update that adds a setting | BR 8cd9448 | whole group reset to defaults | Tolerant decode cherry-picked; new self-test for a partial blob | done | selftest (verify-2-final.txt (selftest: ok)) |
| C17 | Core | Calendar access denied or not asked | README | asked at launch with no context | Asks on Allow Access only; widget has an Allow button | done | docs/ship/snapshots/open-calendar.png, docs/ship/snapshots/widget-calendar.png |
| C18 | Core | Automation (Music/Spotify) denied | BUG | looked like 'Nothing playing' | Error -1743 shown with Open Automation Settings | done-live-unverified | Code MediaService.poll; revoking a privacy grant is not allowed in this run |
| C19 | Core | Location denied | README | falls back to a typed place | Unchanged | done | live dev run with place London: screens/live-open-nook-builtin.png |
| C20 | Core | Two-finger swipe opens/closes | README gap ('vertical scrub not built') | missing | Swipe down on closed notch opens; swipe up on top bar closes | done-live-unverified | Code NotchManager.scrolled; gesture injection blocked |
| C21 | Core | Test and dev runs never touch the owner's data | Brief | --selftest/--snapshot used real data and prefs | PathLayout.resolve (Paths.swift): only a marked release build (NotchlyDistribution=release, bundle ID com.sujal.notchly) uses real data; everything else fails safe to NotchlyDev/<id>; preferences suite never falls back; updater and login item off | done | scripts/isolation-test.sh: old rules fail (0dafb84 2/10, 6d027f9 5/10 of the original cases), new rule 0/14 (docs/ship/isolation-test.txt); selftest prints resolved paths; owner files unchanged |
| C22 | Core | Idle CPU and memory | Brief | not measured | Measured before and after | done | idle-1-before.txt, idle-2-after.txt |
| C23 | Core | Roaming mascot CPU | BR app-performance-optimization worktree | window list scanned every 0.5 s per mascot | Scan every 2 s while standing; feature kept | done-live-unverified | Code MascotWalker.tick; needs a live agent session in the real home |
| F01 | Feature | Navigation dock (compact/icons/dots) + ⌃⌘1–7 | README | worked | Tab content enters from its icon side | done | docs/ship/snapshots/open-*.png |
| F02 | Feature | Nook grid with 15 widgets | README | worked | Unchanged | done | docs/ship/snapshots/widget-*.png |
| F03 | Feature | Arrange widgets in the notch | NN ('right-click to edit, drag to reorder') | Settings only | Right-click: move left/right, remove, add widgets; drag-in-place not built | done | selftest NookFeature.moved |
| F04 | Feature | Music tab: artwork, scrubber, transport, synced lyrics | README | worked | Empty state with Open Music / Open Spotify | done | selftest LRC and status parsing; docs/ship/snapshots/open-music.png |
| F05 | Feature | Any Now Playing app (browsers etc.) | NN | Spotify and Music only | Not built | blocked | Needs MediaRemote, a private framework (not public API); not shipped in an app that updates itself from GitHub. Owner decision |
| F06 | Feature | Playing next (queue) | NN | missing | Not built | blocked | Music and Spotify AppleScript dictionaries give the current track only; no public queue API found |
| F07 | Feature | Sound output picker | NN | device name only | Volume widget name opens a menu of output devices (CoreAudio) | done-live-unverified | Build + code VolumeService.outputs; opening the menu needs a click |
| F08 | Feature | Per-app volume mixer | NN | missing | Not built | blocked | Needs a Core Audio process tap and the audio-capture permission, or a driver; new permission prompt = owner decision |
| F09 | Feature | Calendar tab: day strip, agenda, Join, composer | README | worked | Unchanged | done | selftest join links; docs/ship/snapshots/open-calendar.png |
| F10 | Feature | Upcoming-meeting live activity | SITE | worked | Unchanged | done | Code LiveActivity.Kind.calendar |
| F11 | Feature | Tray: drop, drag out, AirDrop, share, persist | README | worked | Clear needs a confirm click | done | selftest tray; docs/ship/snapshots/open-tray.png |
| F12 | Feature | Tray keeps files on an unmounted disk | BR 8cd9448 | removed at launch | Cherry-picked | done | selftest isOnMissingVolume |
| F13 | Feature | Prompter | README | worked | Buttons named for VoiceOver | done | docs/ship/snapshots/open-prompter.png |
| F14 | Feature | Clipboard history: filters, search, favorites, privacy | README | worked; one click erased all | Clear needs a confirm click | done | selftest clipboard; docs/ship/snapshots/open-clipboard.png |
| F15 | Feature | Agents: hooks for 6 agents, sessions, plan, steps | README | worked | Unchanged | done | selftest (real grok/agy payloads) |
| F16 | Feature | Killed agent no longer 'Working' forever | BR 8cd9448 | stayed Working | Busy with no event for 30 min becomes idle | done | selftest expireIfStale |
| F17 | Feature | Mascots per agent, 18 acts, moods | CL 1.3 | worked | Body cells painted as runs (fewer fills) | done | docs/ship/snapshots/pet-moods.png, docs/ship/snapshots/pet-acts.png |
| F18 | Feature | Roaming mascots | CL 1.2 | worked; removed in the perf worktree | Kept (shipped feature); cheaper scan | done-live-unverified | See C23 |
| F19 | Feature | Approve agent permission from the notch | NN (Pro) | missing | Not built | blocked | Needs a waiting PermissionRequest hook; docs do not say whether the terminal prompt waits; cannot test without the owner's Claude Code account and real ~/.claude |
| F20 | Feature | AI usage (local logs) | README | worked | Unchanged | done | selftest AIUsageScanner |
| F21 | Feature | Pulse (CPU, memory, network) | README | worked | Timer tolerance | done | selftest PulseSampler |
| F22 | Feature | Weather (Open-Meteo) | README | worked | Unchanged | done | live: screens/live-open-nook-builtin.png |
| F23 | Feature | Focus timer / Pomodoro | README | worked; ruler cut its edge labels | Edge labels skipped, edges fade, VoiceOver adjustable | done | selftest timer; docs/ship/snapshots/widget-timer.png |
| F24 | Feature | To-dos and activity | README | worked | Unchanged | done | selftest TodoStore |
| F25 | Feature | Live activities (song, timer, meeting, battery, agent, HUD, tray) | README | worked | Hidden in full screen | done | docs/ship/snapshots/closed-activity.png, docs/ship/snapshots/closed-agent-alert.png |
| F26 | Feature | Volume HUD beside the system HUD | README | worked | Unchanged | done | Code VolumeService.refresh |
| F27 | Feature | Welcome tour | CL 1.1 | worked | Window released on close | done | docs/ship/snapshots/onboarding-*.png |
| F28 | Feature | Settings window | README | worked | Router opens a pane from the notch; Hide in full screen row | done | docs/ship/snapshots/settings-*.png; screens/live-settings-general.png |
| F29 | Feature | Automatic updates | CL 1.2 | worked | Off in sandboxed builds | done | selftest AppInfo; code Updates.start guard |
| F30 | Feature | Launch at login | README | worked | Unchanged | done-live-unverified | Not toggled: it would register the dev copy as a login item |
| F31 | Feature | AirPods / Bluetooth live activity | NN | missing | Not built | blocked | Needs the Bluetooth permission (new privacy prompt); owner decision |
| F32 | Feature | Downloads live activity | NN; README gap | missing | Not built | blocked | Needs access to ~/Downloads (privacy prompt); the 1.1 release removed that permission text on purpose; owner decision |
| F33 | Feature | Pocket | NN (Pro) | missing | Not built | blocked | The NotchNook page names it but does not say what it does (unconfirmed) |
| F34 | Feature | Terminal in the notch | NN (Pro) | missing | Not built | blocked | A terminal emulator is a large new component; scope decision for the owner |
| F35 | Feature | File converter | NN (Pro) | missing | Not built | blocked | Scope decision for the owner |
| F36 | Feature | Messages: read and reply | NN | missing | Not built | blocked | Needs Full Disk Access to the Messages database; privacy decision for the owner |
| F37 | Feature | Liquid Glass notch look | NN (Pro) | missing | Not built | blocked | The closed notch must stay black to blend with the camera housing; design decision for the owner |
| F38 | Feature | Lock-screen widgets / playback | README gap | missing | Not built | blocked | No public macOS API draws on the lock screen |
| D01 | Design | One design system (colour, type, space, radius, motion tokens) | Brief | Theme/Space/Radius/Motion existed | Kept; added contrast rule, blur-fade and tab transitions | done | Core/Design.swift |
| D02 | Design | Text contrast (WCAG AA) | Brief | tertiary text 2.7:1 | 0.48 white = 4.9:1 on black, 4.8:1 on cards | done | selftest Theme.contrast |
| D03 | Design | VoiceOver names on icon-only buttons | Brief | none on RoundButton | Every RoundButton has a label and tooltip | done | Code RoundButton.spokenName + explicit labels |
| D04 | Design | Reduce Motion | Brief | read every frame | Cached, updated by notification; tab change is a fade | done | Code Motion.reduceMotion |
| D05 | Design | Empty states with a next step | Brief | icon + grey text | Icon disc, readable text, action | done | docs/ship/snapshots/open-music.png, docs/ship/snapshots/open-tray.png |
| D06 | Design | Destructive actions confirm | Brief | one click erased history | Two-step confirm | done | Code RoundButton.confirm |
| D07 | Design | Full redesign of every component | Brief | n/a | Targeted fixes only (D01–D06, F03, F07, F23) | blocked | Not finished in this run. Kept with the 1.3 design: Nook widget cards (media, weather, pulse, AI usage, quick apps), Calendar tab layout, Clipboard cards, Agents Focus/Grid layouts, onboarding pages, closed-notch wings, Settings panes (live window checked: screens/live-settings-general.png) |
| R01 | Release | Clean release build | Brief | n/a | make-app.sh | done | release-build.txt |
| R02 | Release | Developer ID signing and notarization | Brief | ad-hoc only | scripts/sign-and-notarize.sh, docs/RELEASING.md | blocked | Owner credentials: no Developer ID identity in the keychain (0 valid identities); --check passes (sign-check.txt) |
| R03 | Release | Lint | Brief | not configured | swift format lint run for information | blocked | No project lint config; adopting a formatter (thousands of indentation changes) is an owner decision (lint-swift-format.txt) |
| R04 | Release | README / CHANGELOG / site updated | Brief | n/a | Unreleased section, README rows, site wording | done | CHANGELOG.md, README.md, docs/index.html |
| C24 | Core | Release copy outside Applications (Downloads, disk image, translocation) | Coordinator review of 9984223 | silently used an isolated folder: settings looked lost | Build-time release marker; outside Applications asks to move before any data; never replaces a newer copy; old copy to Trash only with consent; Not Now runs with the real settings, updates and login item off | done-live-unverified | isolation-test.sh move tests 14/14 and path cases (docs/ship/isolation-test.txt); prompt not shown live: a marked build must not run from build/ on this Mac |
