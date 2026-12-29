#!/bin/sh
# Tests that need a GPU or a signed dist/ (amoled index), in a throwaway home.
set -e
cd "$(dirname "$0")/../player"
AMOLED_HOME="$(mktemp -d)" AMOLED_GALLERY="$PWD/../dist" cargo test --release -- --ignored
