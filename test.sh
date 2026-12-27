#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
cache="${TARAE_CACHE:-$PWD/.build}"
mkdir -p .checks "$cache"
compile=(swiftc -swift-version 5 -target arm64-apple-macosx26.0 -module-cache-path "$cache" -DFIXTURE -parse-as-library)
"${compile[@]}" Sources/{Activity,Library,Trail,Ledger}.swift Tests/Checks.swift -o .checks/check
.checks/check "$PWD/.checks" "$@"
"${compile[@]}" Sources/{Activity,Library,Trail,Ledger,Model}.swift Tests/Navigation.swift -o .checks/navigation
.checks/navigation
