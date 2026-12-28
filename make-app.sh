#!/bin/zsh
# Build Notchly.app (release) with the macOS 26.5 SDK and ad-hoc sign it.
# usage: ./make-app.sh [--run]
# NOTCHLY_BUNDLE_ID=com.sujal.notchly.dev ./make-app.sh  builds a dev copy with its own single-instance check.
# Any copy that is not the installed release (com.sujal.notchly in /Applications or ~/Applications) uses an isolated
# home: ~/Library/Application Support/NotchlyDev/<bundle ID>, or NOTCHLY_HOME when set (see Sources/Notchly/Core/Paths.swift).
set -euo pipefail
cd "${0:A:h}"
# Command Line Tools only: the macOS 27 SDK needs the @State macro plugin that ships with Xcode, so use 26.5.
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
[[ -d $SDK ]] && export SDKROOT=$SDK
LOG=$(mktemp -t notchly-build)
trap 'rm -f $LOG' EXIT
# A failed build must not package an older binary left in .build/release.
if ! swift build -c release >$LOG 2>&1; then
  cat $LOG
  echo "build failed"
  exit 1
fi
grep -E 'error|warning: unre|Build complete' $LOG || true
BIN=.build/release/Notchly
APP=build/Notchly.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp $BIN $APP/Contents/MacOS/Notchly
cp Info.plist $APP/Contents/Info.plist
# Release marker: only a release build gets it (NOTCHLY_RELEASE=1: CI for a v* tag, scripts/sign-and-notarize.sh).
# Without it the app is a development copy and never touches the user's real data (Sources/Notchly/Core/Paths.swift).
if [[ ${NOTCHLY_RELEASE:-} == 1 ]]; then
  [[ -z ${NOTCHLY_BUNDLE_ID:-} ]] || { echo "NOTCHLY_RELEASE and NOTCHLY_BUNDLE_ID cannot be combined"; exit 1; }
  /usr/libexec/PlistBuddy -c "Add :NotchlyDistribution string release" $APP/Contents/Info.plist
fi
if [[ -n ${NOTCHLY_BUNDLE_ID:-} ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $NOTCHLY_BUNDLE_ID" -c "Set :CFBundleName Notchly Dev" $APP/Contents/Info.plist
fi
# Hardened runtime: without it DYLD_INSERT_LIBRARIES works, and injected code would inherit Notchly's
# Calendar, Camera, Location and Automation permissions. The runtime blocks those resources unless
# Notchly.entitlements lists them (keep comments out of that file: AMFI's plist parser rejects them).
codesign --force --options runtime --sign - --entitlements Notchly.entitlements $APP
echo "built $APP"
if [[ ${1:-} == --run ]]; then
  # Stop only this build's copy: `pkill -x Notchly` would also quit the copy installed in /Applications.
  BIN_PATH="$PWD/$APP/Contents/MacOS/Notchly"
  pkill -f "^$BIN_PATH" || true
  # LaunchServices keeps the killed instance registered for a moment; plain open then fails with -600.
  while pgrep -qf "^$BIN_PATH"; do sleep 0.1; done
  # A build here is never the installed copy, so it uses its own home (Paths.swift) even through `open`,
  # which does not pass this shell's environment. Pass NOTCHLY_HOME on only when it is set.
  if [[ -n ${NOTCHLY_HOME:-} ]]; then open -n --env NOTCHLY_HOME="$NOTCHLY_HOME" $APP; else open -n $APP; fi
fi
