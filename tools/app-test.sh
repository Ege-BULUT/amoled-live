#!/bin/sh
# Tests the app's library actions in a throwaway home. Needs a signed dist/ (amoled index).
set -e
cd "$(dirname "$0")/../player"
AMOLED_HOME="$(mktemp -d)" AMOLED_GALLERY="$PWD/../dist" cargo test --release library_round_trip -- --ignored
