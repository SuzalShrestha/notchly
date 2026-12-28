# Progress (working file; removed before the final commit)

| Item | Status | Proof |
|---|---|---|
| Isolation fix | done 9984223 | scripts/isolation-test.sh, docs/ship/isolation-test.txt |
| Release copy outside Applications | done b7069b9 | isolation-test.sh move tests 14/14; prompt not shown live |
| Reviewer finding 2 (full-screen decision) | done 0dafb84 | NotchGeometry.selfTest; docs/ship/fullscreen-live.txt |
| Reviewer finding 3 (swipe reopen) | done 0dafb84 | NotchGeometry.hoverMayOpen self-test |
| Reviewer finding 4 (battery Reduce Motion) | done 0dafb84 | NotchView.swift Motion.respecting |
| Origin check | done ea578a0 | docs/ship/provenance.txt (17 findings) |
| Matrix: one row per NotchNook feature with URL | done (this commit) | docs/ship/FEATURE_MATRIX.md, 83 rows |
| Missing features | done for what does not need the owner: converter 3575c30 + security fix 9e7cdde, Glass look 7d02c3d; rest waiting-owner or not-built in the matrix | self-tests |
| D07 redesign | in progress: widgets, Calendar, Clipboard, Settings rows 0dafb84 + 8acf966; open: closed-notch wings, Agents views, onboarding | snapshots |
| Manual pointer checklist | not started (written last, on the final SHA) | docs/ship/TEST_CASES.md |
| Replies to msg_bb2a2f508d39 | sent: msg_d7148bf28737 (launch report), msg_438a2c0fdd1b (fix 9984223) | |
| Replies to msg_8b0f93f28dfe | sent: msg_745547a993e1 (Accessibility answer), msg_b6451f962af1 (release fix b7069b9) | |

## On hold: waiting for the owner's permission and MediaRemote decision

| Code | Commit | Active by default | Needs |
|---|---|---|---|
| AirPods and Bluetooth live activity (Features/Bluetooth.swift, Info.plist NSBluetoothAlwaysUsageDescription, Settings › Live Activities row) | 7d02c3d (same commit as the Glass look) | No: off by default; it reads nothing until the user turns it on | possibly the Bluetooth privacy permission (system_profiler report) |

Not started and on hold: per-app volume (audio-capture permission), Downloads activity (Downloads folder access),
Messages (Full Disk Access + Automation for Messages), any-app Now Playing (MediaRemote, private).
