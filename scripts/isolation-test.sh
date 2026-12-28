#!/bin/zsh
# Builds and runs the path isolation test without starting Notchly. `legacy` runs the old rule (expected to fail).
set -euo pipefail
cd "${0:A:h}/.."
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
[[ -d $SDK ]] && export SDKROOT=$SDK
BIN=$(mktemp -t notchly-isolation-test)
trap 'rm -f $BIN' EXIT
swiftc -O Sources/Notchly/Core/Paths.swift scripts/isolation-test/main.swift -o $BIN
$BIN "${1:-current}"
