#!/bin/bash
# Stops a build if the app that it would replace is running. The running copy would no longer
# match its files, and its next update would fail with "An error occurred while running the updater".
#
#   scripts/not-running.sh target/QuotaSurf.app
set -euo pipefail
if lsof -a -d txt -- "$1/Contents/MacOS/QuotaSurf" >/dev/null 2>&1; then
  echo "Error: $1 is running. Quit it first." >&2
  exit 1
fi
