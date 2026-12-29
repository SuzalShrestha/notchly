# Test cases

The following observations are from the earlier isolated runs. They do not establish final live behavior.

Hardware: MacBookPro18,3 (M1 Pro), macOS 27.3.1. Displays: built-in Liquid Retina XDR with a notch
(1800 x 1169 pt, notch 38 pt, display ID 1) and BenQ GW2480 without a notch (1920 x 1080 pt, above the built-in).
Dev copy: bundle ID com.sujal.notchly.dev, NOTCHLY_HOME=/tmp/notchly-dev-home (deleted after the run).
The installed /Applications/Notchly.app (1.3.0) was not running and was not changed.

| # | Case | Result | Evidence |
|---|---|---|---|
| 1 | Display with a notch | PASS | Panel 960x420 at (420,0) on the built-in display; open Nook captured: screens/live-open-nook-builtin.png |
| 2 | Display without a notch | PASS | Panel 960x420 at (480,-1080) on the BenQ; handle drawn in snapshots/closed-notchless.png |
| 3 | Multiple displays | PASS (layout) | Two panels, one per display (window list below). Pointer on display 2 at the top edge: self-test NotchGeometry.contains |
| 4 | Display change (add, remove, rearrange) | UNVERIFIED | A display cannot be plugged or unplugged from this session. Logic: NotchManager.rebuild keeps windows by NotchLayoutKey |
| 5 | Full screen | UNVERIFIED (live) | Putting an app in full screen needs input injection, which is blocked (case 10). Detection rule self-tested; window bounds readable without permission (probe run) |
| 6 | Spaces | UNVERIFIED | Switching Spaces needs input injection (blocked) |
| 7 | Sleep and wake | UNVERIFIED | Sleeping the owner's Mac is out of scope for this run. Code: close on willSleep, rebuild 1 s after didWake / screensDidWake / sessionDidBecomeActive |
| 8 | Denied permissions | PARTIAL | Calendar not granted: tab and widget show Allow buttons (snapshots). Location: typed place works (live). Automation denied: code path only; privacy grants were not changed (no tccutil) |
| 9 | Relaunch | PASS | Second copy started while the first ran: exit 0, first pid kept. Settings persisted across relaunch (sharing state from the sandbox preferences) |
| 10 | Hover open / leave close (live) | UNVERIFIED (live) | Posted CGEvents do not move the cursor without Accessibility permission (hover-test.txt). Logic self-tested |
| 11 | Opened by --open stays open with the pointer away | PASS | Pixel probe inside the open shape = 37 37 37 after pointer moves elsewhere |
| 12 | Idle CPU and memory | PASS | Before: mean 0.20 % CPU, max RSS 44.8 MB (both displays awake). After: mean 0.20 % CPU, max RSS 51.9 MB (only the BenQ online and asleep: the owner closed the lid during the run). Conditions differ, so the RSS numbers are not compared. idle-1-before.txt, idle-2-after.txt |
| 13 | Owner data untouched by tests | PASS | ~/Library/Application Support/Notchly mtime unchanged around --selftest; ~/Library/Preferences/com.sujal.notchly.plist last changed 2 Dec 2026 |

Window list of the dev copy (CGWindowListCopyWindowInfo, owner pid filter):

```
(490.0, 172.0, 820.0, 600.0) layer 0  onscreen 1 sharing 1   Settings window
(480.0, -1080.0, 960.0, 420.0) layer 26 onscreen 1 sharing 1 notch panel, BenQ
(420.0, 0.0, 960.0, 420.0) layer 26 onscreen 1 sharing 1     notch panel, built-in
```

Layer 26 is the status bar level + 1. Sharing 1 = read only, because the sandbox enabled "Show notch in screenshots";
the default is 0 (not captured).

During the final run the built-in display went offline and the BenQ went to sleep (CGDisplayIsAsleep = 1).
A dev copy started in that state reported its panel off screen at (490, 4, 940, 412). It was not possible to check
whether this is the window server's report for a sleeping display or a layout fault: screenshots fail while the
display sleeps. Re-check case 4 when the displays are awake.

## Candidate checks

The candidate is `e107111` on `SuzalShrestha/notchly-complete`. See `release-build-final.txt`, `isolation-test-final.txt`, `verify-final.txt` and `coverage-negative.txt`.
A temporary build with the call to MediaFeature.selfTest removed failed coverage. The previous candidate had 17 definitions. This candidate has 24.
The hook tests use a temporary socket and simulated requests. A system sandbox extension diagnostic also appears in the test output. Its source is unconfirmed. The files in the real agent home stay unchanged.
Real Claude Code and Codex sessions, the release move alert, login registration, real Automation denial and live drag operations still need checks outside this automated run.
The independent reviewer checked the changes since 2f90a43. The reviewer confirmed all five fixes in badf0b3 by source inspection.
These cover the permission label, parallel requests, pending requests on disable, cancellation after export starts and the pre-release shelf setting. The reviewer also checked the gallery in 9a0bda7 and found no material defect.

## Manual pointer checklist for the owner (about 12 minutes)

Use a trackpad. Write P for pass, F for fail or U for unverified. Record your macOS version.
Skip second-display steps if no second display is available. Keep agent connections and login registration off.
Use only test files. Do not change privacy permissions.

1. Quit any running Notchly copy from its menu bar icon. In Terminal, start in this repository.
2. Use this isolated checkout and keep the Terminal window open. The commands stop if any check fails.

```zsh
root=$(git rev-parse --show-toplevel) &&
check=$(mktemp -d /tmp/notchly-check.XXXXXX) &&
git worktree add --detach "$check/src" e107111 &&
cd "$check/src" &&
scripts/isolation-test.sh &&
env -u NOTCHLY_RELEASE NOTCHLY_BUNDLE_ID=com.sujal.notchly.dev ./make-app.sh &&
mkdir "$check/source" "$check/from-shelf" "$check/from-tray" &&
printf 'Notchly drag test\n' > "$check/source/sample.txt" &&
echo "Test folder is $check" &&
NOTCHLY_HOME="$check/home" build/Notchly.app/Contents/MacOS/Notchly
```

3. In Settings › About, check that the data folder ends in `home/Data` under the printed test folder. Stop if it points to Application Support/Notchly.
4. In Finder, press ⇧⌘G and enter the printed test folder path.

| # | Step | Expected result | Matrix row | P/F |
|---|---|---|---|---|
| 1 | Move the pointer to the notch. | It opens within a moment. | C01 | |
| 2 | Move the pointer down and away. | It closes. | C03 | |
| 2a | Turn off Open notch on hover in Settings. Point at the notch, then click. Turn the option back on. | Only the click opens the notch. | C02 | |
| 3 | Pointer in the middle of the screen, press ⌃⌘2. Move the pointer around below the notch. | Music opens and stays open. | C04 | |
| 4 | Now move the pointer onto the open notch, then away. | It closes. | C04 | |
| 5 | Press ⌃⌘1, then Esc. | It closes. | C05 | |
| 6 | Hover to open. With the pointer on the top bar, swipe up with two fingers. Keep the pointer there for 2 s. | It closes and does not open again until you move away and come back. | C20 | |
| 7 | Swipe down with two fingers on the closed notch. | It opens. | C20 | |
| 8 | Open it, then click on the desktop. | It closes. | C06 | |
| 9 | Make any app full screen (green window button). Point at the notch. Then press ⌃⌘1. | Hover does not open it, and nothing shows beside the camera. ⌃⌘1 still opens it. After you leave full screen, hover works again. | C14 | |
| 10 | If the menu bar already hides automatically, zoom a normal window. Point at the notch. Otherwise skip this case. | The notch opens (a zoomed window is not full screen). | C14 | |
| 11 | Switch to another Space (⌃→) and point at the notch. | It opens there too. | C13 | |
| 12 | VoiceOver on (⌘F5). Open Settings, move through General. Open the notch with ⌃⌘6 and move through Clipboard. VoiceOver off (⌘F5). | Each switch is read with its row name; buttons and cards have names. | D03, D07 | |
| 13 | [2nd display] Point at the very top centre of the external display. | That display's handle opens its own notch. | C08, C09 | |
| 14 | [2nd display] On the built-in display, open Clipboard (⌃⌘6), click the search field, type a word. Unplug the external display. | The notch stays open with your text in the search field. | C11 | |
| 15 | [2nd display] Plug it back in. | A handle appears on it again. | C11 | |
| 16 | Open the notch, then Apple menu › Sleep. Wake the Mac. | The notch is closed and opens on hover. | C12 | |
| 17 | Drag source/sample.txt. Shake left and right quickly. Press Esc and release. | Drag Shelf appears and closes within two seconds. The original stays in source. | F33 | |
| 18 | Repeat the shake. Drop the file on Drag Shelf. Drag its thumbnail to from-shelf without modifier keys. | The destination has a copy. The original stays in source. | F33 | |
| 19 | Click To Tray. Open Tray with ⌃⌘4. Drag the thumbnail to from-tray without modifier keys. | The copy appears. The original stays in source. | F11 | |
| 20 | Open Nook. Right-click a widget and select Edit Widgets. Drag the first widget onto the third. Remove a widget, add it again and select Done. | The first widget moves to position three. Changes persist after reopening. | F03 | |
| 21 | Add Volume and open its output menu. Do not select another device. On macOS 26 or later select Glass in General. | The menu lists outputs. Glass changes the open panel only. | F07, F37 | |

Quit the test copy from its menu bar icon. In the same Terminal, compare both copies with the original.
If either command fails, mark the drag step failed and retain the test folder for inspection.

```zsh
cmp "$check/source/sample.txt" "$check/from-shelf/sample.txt" &&
cmp "$check/source/sample.txt" "$check/from-tray/sample.txt"
```

Return to the repository with `cd "$root"`. Remove the temporary checkout with `git worktree remove "$check/src"`.
Check the printed folder before removing only that temporary folder in Finder. Restart your installed copy.
Record failed steps and any skipped tests. Repeat the drag checks on macOS 14 and 15 before claiming copy safety there.

## Optional access and playback checks

These are separate from the pointer checklist. P0–P6 require an owner-controlled test Mac or test account with a release build.
Do not use the installed personal copy. Use a test conversation with a consenting recipient. Do not grant access for an unrelated step.
The switches are under Settings → Live Activities → Optional access. Test denied access first where applicable.
All live checks below remain unverified. The automated runs used no real downloads, chats, audio taps or Accessibility events.

| Case | Action | Expected result |
|---|---|---|
| P0 | Start with clean release preferences. Repeat for each switch. Enable it, quit, relaunch and check the tool. Revoke access in the test account, relaunch and try the tool. Disable, quit and relaunch. | All five start off. No new launch prompt on a fresh install. Only enabled tools resume. Mixer taps wait for slider input. Denial gives guidance and an Open Privacy & Security link without repeated prompts. Off persists. |
| P1 | Enable Bluetooth. Wait for the initial scan. Connect headphones. Disconnect and disable the switch. | The next scan shows a connection for four seconds and a battery level if available. Scans stop when off. |
| P2 | Enable Downloads. Deny access. Then try with access and a test browser download. | Denial explains Files & Folders. The wing shows count and received bytes while the file grows. Completion or 15 seconds without growth clears the estimate. |
| P3 | Enable App volume on macOS 14.2+. Play two apps on an output-only device. Open the sliders, adjust one, pause and resume it. Check denial, output changes and 100%. | Only the selected audio changes. Pausing retains its setting. Output changes and 100% restore normal routing. Check the Audio Capture guidance if routing fails. |
| P4 | Enable Messages. Check denial, then read a test chat with Full Disk Access. Type a quoted reply. Move the pointer away with Keep open while typing enabled. Send once to the test chat. | The draft stays visible. Without Automation, a message explains how to check delivery. With access, only the selected chat receives the exact text once. |
| P5 | With Show volume in notch on, try Replace volume HUD without and with Accessibility. Press mute, volume, brightness and modified keys. | Denial leaves system controls active. Supported plain volume keys show one notch level. VoiceOver reports volume. Brightness and modified keys pass through. |
| P6 | Try active web playback, then Music and Spotify, including paused and concurrent players. | If macOS supplies metadata, the system player works. Empty data or missing symbols preserve Music and Spotify. There is no inferred queue. |
| P7 | In Tray, use Download Video with a direct HTTPS MP4 you control. Cancel, retry with two valid times, try a redirect and a file URL. | Cancellation leaves no new item. The trimmed MP4 plays. Redirects and file URLs fail. No request starts on paste alone. |
| P8 | In a separate test account, check offline local counts. In Agents & AI Usage, connect a dedicated test Admin key for each provider in turn. Compare UTC usage and cost with the console. Test offline refresh and relaunch. Use VoiceOver and Reduce Motion. Disconnect before changing provider or removing preferences. | No provider traffic or Keychain read before Connect. The AI Usage widget shows local counts, scoped API tokens, organization cost and an available Anthropic model group rate. Key entry stays concealed. Check the item disappears from Keychain and refresh stops after disconnect. No consumer subscription allowance is implied. |

Development and test copies cannot run P0–P5. Their isolated preferences do not isolate system permissions, real devices or protected folders.
P8 can use an interactive development build with a separate Keychain service. Automated checks use only synthetic loopback reports and an in-memory vault.
Do not record keys in screenshots, logs or bug reports. Revoke each test key at the provider after P8.

On macOS 27.3.1 (26C91), the read-only probe in `scripts/media-probe.swift` loaded the Now Playing reader and transport symbols.
It received a nil payload with zero keys. The queue symbol was absent. See `media-probe.txt`.
The probe did not establish an active player or an entitlement error. This result cannot distinguish inactivity from OS restrictions.
[A third-party report](https://github.com/aviwadhwa2003/LyricFever/issues/94) describes nil playback metadata on macOS 15.4.
It does not establish the cause on this machine. The local AppleScript dictionaries have no queue property. No private entitlement was added.

Independent source review covered ae55f43 through e107111. The first review confirmed fixes for saved visibility flags,
focus of disabled utilities, spoken volume, output changes, paused routes and transient process-list failures.
A fresh review confirmed the fixes for AppleScript serialization, draft focus, repeatable video fixtures and specific cancellation errors.
The isolated movie test uses a delayed valid response and requires an explicit cancellation error.

The independent security review covered b8bb77a through b35d504. It checked isolation, launch gates, Keychain use, redirects, credential handling, VoiceOver labels and motion.
The review found unclear token scope, stale date labels, incomplete request assertions and outdated privacy text.
The follow-up confirmed the fixes. The automated report test uses a fixed UTC clock, two synthetic provider keys and a loopback server.
It checks both redirect paths, HTTP 401, 403 and 429, offline behavior and failed deletion followed by a successful retry.
It cannot establish live provider access, actual Keychain behavior or the absence of system prompts on a marked launch.

## Release decision

Hold distribution until the owner checks the live cases and completes signing. The test bundle is an isolated development copy.
See `release-build-final.txt` for the clean build time, local signature and dynamic-link check.
See `verify-final.txt` for the 26 self-tests and 888 animation frames. See `snapshot-check.txt` for the 60 PNG checks.
There is no project lint configuration. See [the release guide](../RELEASING.md) for versioning and notarization.
The tag workflow still publishes an ad-hoc archive. Resolve the publication method before pushing a tag.

The owner excluded Terminal and approved removal of the measurement table. Organization reports require an Admin key. Consumer plan limits remain outside the documented reports.
Reliable playback queue data, public lock-screen integration and built-in brightness control remain unavailable here.
Review the shared app name, old media and history. Payments remain out of scope.

| Service | Affected | Evidence |
|---|---|---|
| Local Notchly branch | Yes | 28bed98 through b35d504 |
| Installed app and release data | No | isolation-test-final.txt and verify-final.txt |
| Provider accounts and real Keychain | No | Loopback server and memory vault in OrganizationTests.swift |
| Real agent hooks | No | Temporary socket tests in Approvals.swift |
| System permissions | No | Only fixture and state tests ran for the new controls |
| MediaRemote | Yes | Read-only symbol and metadata probe in media-probe.txt |
| Publishing and notarization | No | sign-check.txt and local commits only |
