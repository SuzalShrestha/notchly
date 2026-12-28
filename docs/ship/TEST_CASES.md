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
