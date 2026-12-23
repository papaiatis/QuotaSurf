#!/bin/bash
# Runs every test and static check. Output appears only for checks that fail.
set -u
cd "$(dirname "$0")/.."
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
names=() pids=()
check() {
  local name=$1
  shift
  "$@" >"$logs/${#names[@]}" 2>&1 &
  names+=("$name") pids+=($!)
}
rust_lint_and_test() {
  cargo clippy --locked --all-targets -- -D warnings && cargo test --locked
}
swift_sources_listed() {
  local file missing=0
  for file in *.swift; do
    grep -qE "^sources=.*[( ]$file[ )]" build.sh || { echo "Add $file to sources in build.sh"; missing=1; }
  done
  return $missing
}
# bash -n reads only its first file.
shell_syntax() {
  local file bad=0
  for file in build.sh scripts/*.sh .githooks/*; do bash -n "$file" || bad=1; done
  return $bad
}
check "Rust format" cargo fmt --check
check "Rust lint and tests" rust_lint_and_test
check "Swift format" xcrun swift-format lint --strict ./*.swift
sparkle=$(scripts/sparkle.sh) || exit 1
check "Swift types" xcrun swiftc -typecheck -F "$sparkle" -warnings-as-errors -parse-as-library ./*.swift
check "Swift files in build.sh" swift_sources_listed
check "Shell syntax" shell_syntax

failed=0
for i in "${!names[@]}"; do
  if wait "${pids[$i]}"; then
    echo "✓ ${names[$i]}"
  else
    echo "✗ ${names[$i]}"
    sed 's/^/    /' "$logs/$i"
    failed=1
  fi
done
exit $failed
