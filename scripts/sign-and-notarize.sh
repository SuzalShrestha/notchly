#!/bin/zsh
# Developer ID signing, notarization and stapling for a Notchly release, then the release zip and checksum.
# Every step that needs the owner's Apple account reads it from the environment; nothing is stored here.
#
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"   # from: security find-identity -v -p codesigning
#   NOTARY_PROFILE=notchly                                        # made once: xcrun notarytool store-credentials notchly
#   ./scripts/sign-and-notarize.sh            # sign, notarize, staple, zip
#   ./scripts/sign-and-notarize.sh --check    # only check tools and inputs; needs no credentials
set -euo pipefail
cd "${0:A:h}/.."
APP=build/Notchly.app
fail() { echo "error: $*" >&2; exit 1; }

check() {
  for t in codesign ditto shasum spctl; do command -v $t >/dev/null || fail "$t not found"; done
  xcrun --find notarytool >/dev/null 2>&1 || fail "notarytool not found (install Xcode or the Command Line Tools)"
  xcrun --find stapler >/dev/null 2>&1 || fail "stapler not found"
  [[ -f Notchly.entitlements ]] || fail "Notchly.entitlements missing"
  plutil -lint Notchly.entitlements >/dev/null || fail "Notchly.entitlements is not a valid plist"
  local id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Info.plist)
  [[ $id == com.sujal.notchly ]] || fail "Info.plist bundle ID is $id; a release must keep com.sujal.notchly (updates match on it)"
  echo "tools: ok (codesign, notarytool, stapler, spctl)"
  echo "version: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist), bundle ID: $id"
  if [[ -n ${DEVELOPER_ID:-} ]]; then
    security find-identity -v -p codesigning | grep -qF "$DEVELOPER_ID" || fail "identity not in the keychain: $DEVELOPER_ID"
    echo "signing identity: found"
  else
    echo "signing identity: DEVELOPER_ID not set (owner step)"
  fi
  [[ -n ${NOTARY_PROFILE:-} ]] && echo "notary profile: $NOTARY_PROFILE" || echo "notary profile: NOTARY_PROFILE not set (owner step)"
}

if [[ ${1:-} == --check ]]; then check; exit 0; fi
check
[[ -n ${DEVELOPER_ID:-} && -n ${NOTARY_PROFILE:-} ]] || fail "set DEVELOPER_ID and NOTARY_PROFILE (see the top of this file)"
# A release build must use the real bundle ID and carry the release marker; never sign a dev copy.
unset NOTCHLY_BUNDLE_ID
NOTCHLY_RELEASE=1 ./make-app.sh
[[ $(/usr/libexec/PlistBuddy -c 'Print :NotchlyDistribution' $APP/Contents/Info.plist 2>/dev/null) == release ]] \
  || fail "$APP has no release marker (NotchlyDistribution = release); not signing"
# Hardened runtime and a secure timestamp are both required for notarization.
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" --entitlements Notchly.entitlements $APP
codesign --verify --deep --strict --verbose=2 $APP
ditto -c -k --keepParent $APP build/Notchly-notarize.zip
xcrun notarytool submit build/Notchly-notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
rm -f build/Notchly-notarize.zip
xcrun stapler staple $APP
xcrun stapler validate $APP
spctl --assess --type execute --verbose=4 $APP
ditto -c -k --keepParent $APP Notchly.zip
shasum -a 256 Notchly.zip | tee Notchly.zip.sha256
echo "ready: Notchly.zip (signed, notarized, stapled)"
