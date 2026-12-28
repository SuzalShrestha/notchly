# Test cases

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

## Manual pointer checklist for the owner (about 12 minutes)

Candidate: commit CANDIDATE on branch SuzalShrestha/notchly-complete, version 1.3.0 plus the Unreleased changes.
Later commits on this branch change only documents. Use a trackpad. Write P (pass) or F (fail).
Steps marked [2nd display] need an external display; skip them if you have none.
In the test copy, do not turn on Launch at login and do not press Connect for any agent.

Before you start
- A. Quit the installed Notchly: menu bar icon › Quit Notchly. (Two notches on one screen would confuse the result.)
- B. In Terminal, in your Notchly repository folder (this does not change your own checkout):
  `git worktree add /tmp/notchly-check CANDIDATE && cd /tmp/notchly-check && NOTCHLY_BUNDLE_ID=com.sujal.notchly.dev ./make-app.sh --run`
- C. Check that it uses test data: menu bar icon › Settings… › About › Data folder must show
  `~/Library/Application Support/NotchlyDev/com.sujal.notchly.dev/Data`. If it shows `.../Application Support/Notchly`, stop here.

| # | Step | Expected result | Matrix row | P/F |
|---|---|---|---|---|
| 1 | Move the pointer to the notch. | It opens within a moment. | C01 | |
| 2 | Move the pointer down and away. | It closes. | C03 | |
| 3 | Pointer in the middle of the screen, press ⌃⌘2. Move the pointer around below the notch. | Music opens and stays open. | C04 | |
| 4 | Now move the pointer onto the open notch, then away. | It closes. | C04 | |
| 5 | Press ⌃⌘1, then Esc. | It closes. | C05 | |
| 6 | Hover to open. With the pointer on the top bar, swipe up with two fingers. Keep the pointer there for 2 s. | It closes and does not open again until you move away and come back. | C20 | |
| 7 | Swipe down with two fingers on the closed notch. | It opens. | C20 | |
| 8 | Open it, then click on the desktop. | It closes. | C06 | |
| 9 | Make any app full screen (green window button). Point at the notch. Then press ⌃⌘1. | Hover does not open it, and nothing shows beside the camera. ⌃⌘1 still opens it. After you leave full screen, hover works again. | C14 | |
| 10 | System Settings › Control Center › Automatically hide and show the menu bar: Always. Double-click a window title bar so it fills the screen. Point at the notch. Then set the menu bar option back. | The notch opens (a zoomed window is not full screen). | C14 | |
| 11 | Switch to another Space (⌃→) and point at the notch. | It opens there too. | C13 | |
| 12 | VoiceOver on (⌘F5). Open Settings, move through General. Open the notch with ⌃⌘6 and move through Clipboard. VoiceOver off (⌘F5). | Each switch is read with its row name; buttons and cards have names. | D03, D07 | |
| 13 | [2nd display] Point at the very top centre of the external display. | That display's handle opens its own notch. | C08, C09 | |
| 14 | [2nd display] On the built-in display, open Clipboard (⌃⌘6), click the search field, type a word. Unplug the external display. | The notch stays open with your text in the search field. | C11 | |
| 15 | [2nd display] Plug it back in. | A handle appears on it again. | C11 | |
| 16 | Open the notch, then Apple menu › Sleep. Wake the Mac. | The notch is closed and opens on hover. | C12 | |
| 17 | Start dragging a file from Finder and shake the pointer left and right quickly. Drop the file on the shelf that appears. Drag it out again onto the desktop, then click × on the shelf. | A Pocket shelf appears under the pointer, takes the file, lets you drag it out, and closes. | F33 | |

When you finish
- D. Quit the test copy: menu bar icon › Quit Notchly.
- E. Remove the temporary checkout: `cd ~ && git -C <your Notchly repository> worktree remove --force /tmp/notchly-check` (it holds only this checkout and its build output)
- F. Optional: delete the test data with `rm -rf ~/Library/Application\ Support/NotchlyDev`.
- G. Open your installed Notchly again from Applications.
- H. Send the P/F column back; failed steps need a short note.
