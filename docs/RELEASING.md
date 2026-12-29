# Releasing Notchly

This guide is for the owner. The steps that need an Apple account are marked **(owner)**.

## 1. Check the build

Complete the [candidate checks](ship/TEST_CASES.md) and review [open items](ship/FEATURE_MATRIX.md).
Set both version fields in Info.plist and move the Unreleased notes to the new version before building.
Keep the same source revision for verification, signing and publication.

```bash
./verify.sh                                # release build, self-tests, snapshots
./scripts/sign-and-notarize.sh --check     # tools and inputs; needs no credentials
```

## 2. One-time setup for signing and notarization (owner)

1. Join the Apple Developer Program.
2. In Xcode › Settings › Accounts, or on developer.apple.com, make a **Developer ID Application** certificate.
   Install it in the login keychain. Then make sure that this command shows it:
   `security find-identity -v -p codesigning`
3. Make an app-specific password at appleid.apple.com, and store it for notarytool once:
   `xcrun notarytool store-credentials notchly --apple-id <your Apple ID> --team-id <TEAMID>`

## 3. Make the release zip (owner)

```bash
export DEVELOPER_ID="Developer ID Application: <Name> (<TEAMID>)"
export NOTARY_PROFILE=notchly
./scripts/sign-and-notarize.sh
```

The script builds `build/Notchly.app` with the real bundle ID (`com.sujal.notchly`), signs it with the hardened
runtime and a secure timestamp, sends it to Apple's notary service, staples the ticket, checks it with Gatekeeper,
and writes `Notchly.zip` and `Notchly.zip.sha256`.

## 4. Publish (owner)

The current tag workflow publishes an ad-hoc build automatically. Pushing a version tag before the signed
archive is ready can deliver an ad-hoc build to existing users. For a notarized release, first change the
workflow to create a draft or sign and notarize in CI. Check the archive and checksum before making it public.
Keep the names `Notchly.zip` and `Notchly.zip.sha256` for the updater. A provenance attestation for the
ad-hoc archive does not apply to a replacement archive. Generate fresh provenance for the published file.

## Notes

- **Release marker.** Only a release build carries `NotchlyDistribution = release` in its Info.plist. `make-app.sh`
  adds it with `NOTCHLY_RELEASE=1`; CI does that only for a `v*` tag; `sign-and-notarize.sh` builds with it and
  refuses to sign without it. Any build without the marker (a plain `./make-app.sh`, a branch CI artifact) is a
  development copy: it never uses the user's data, even in /Applications. To use a self-built copy as your
  everyday app, build it with `NOTCHLY_RELEASE=1 ./make-app.sh`.
- **Outside Applications.** A release copy started from Downloads, a disk image or a translocated path asks to
  move to Applications once per version. It never replaces a newer copy, puts an older one in the Trash
  only after the user agrees, and leaves the original where it is. If the user chooses Not Now, it runs with the
  usual settings and keeps updates and launch at login off.
- **Quarantine.** A downloaded app carries `com.apple.quarantine`, and a file copy keeps it, so a moved copy could be
  translocated again and ask to move again. After the user agrees and after the copy's bundle ID and code signature
  are checked, Notchly removes the attribute from the new copy in Applications only. It never changes the attribute on
  the original or on any other file. The moved copy runs from Applications, so the prompt does not come back.

- The first Developer ID build changes the app's code signature. macOS then asks once again for Calendars,
  Automation (Music, Spotify), Location and Camera access, because those grants belong to the old signature.
- The updater accepts any update that has a valid signature, the same bundle ID and the release's version, so
  ad-hoc installs update to a Developer ID build without a manual step.
- Do not sign a dev copy (`NOTCHLY_BUNDLE_ID`): the script refuses a bundle ID other than `com.sujal.notchly`.
- CI does not sign or notarize. To do that in CI, store the certificate (p12) and the notary key as repository
  secrets and run the same commands; that is an owner decision.
