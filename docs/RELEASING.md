# Releasing Notchly

This guide is for the owner. The steps that need an Apple account are marked **(owner)**.

## 1. Check the build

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

1. Set `CFBundleShortVersionString` and `CFBundleVersion` in `Info.plist`. Move the `Unreleased` part of
   `CHANGELOG.md` under the new version.
2. Tag `v<version>` and push the tag. CI builds, tests and publishes an **ad-hoc signed** zip.
3. For a notarized release, replace that zip and its `.sha256` on the GitHub release with the files from step 3.
   Keep the asset names: the updater looks for `Notchly.zip` and `Notchly.zip.sha256`.

## Notes

- The first Developer ID build changes the app's code signature. macOS then asks once again for Calendars,
  Automation (Music, Spotify), Location and Camera access, because those grants belong to the old signature.
- The updater accepts any update that has a valid signature, the same bundle ID and the release's version, so
  ad-hoc installs update to a Developer ID build without a manual step.
- Do not sign a dev copy (`NOTCHLY_BUNDLE_ID`): the script refuses a bundle ID other than `com.sujal.notchly`.
- CI does not sign or notarize. To do that in CI, store the certificate (p12) and the notary key as repository
  secrets and run the same commands; that is an owner decision.
