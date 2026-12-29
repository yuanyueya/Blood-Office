#!/usr/bin/env bash
# Build Blood Office for macOS on Apple Silicon (arm64).
#
# Requirements: macOS 15+ on arm64, Xcode Command Line Tools 16.3 or newer,
# Blood 0.0.26 on PATH. Run from the repository root:
#
#   scripts/build-macos.sh
#
# The script checks the toolchain, runs the same gates as CI (lock, check,
# lint, VM tests), builds `blood-office`, and stages a local test bundle in
# dist-macos/. It never publishes anything.
set -euo pipefail

BLOOD_VERSION="${BLOOD_VERSION:-0.0.26}"
MIN_CLT="16.3"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

say "Platform"
uname -s | grep -q Darwin || die "this script builds macOS binaries; run it on macOS"
arch="$(uname -m)"
case "$arch" in
  arm64) echo "Apple Silicon (arm64)" ;;
  x86_64) echo "Intel (x86_64) — use an Apple Silicon Mac for the arm64 release build" ;;
  *) die "unsupported macOS architecture: $arch" ;;
esac
sw_vers 2>/dev/null || true

say "Xcode Command Line Tools"
xcode-select -p >/dev/null 2>&1 || die "Xcode Command Line Tools are missing: xcode-select --install"
clang --version | head -1
clt_version="$(pkgutil --pkg-info=com.apple.pkg.CLTools_Executables 2>/dev/null | awk '/^version:/ {print $2}')"
if [ -n "${clt_version:-}" ]; then
  # Compare major.minor numerically against the required version.
  need_major="${MIN_CLT%%.*}"; need_minor="${MIN_CLT##*.}"
  have_major="${clt_version%%.*}"; have_minor="$(printf '%s' "$clt_version" | cut -d. -f2)"
  if [ "$have_major" -lt "$need_major" ] || { [ "$have_major" -eq "$need_major" ] && [ "${have_minor:-0}" -lt "$need_minor" ]; }; then
    die "Xcode Command Line Tools $clt_version is older than the required $MIN_CLT"
  fi
  echo "CLT $clt_version"
else
  echo "warning: could not read the CLT package version; continuing with the installed clang"
fi

say "Blood $BLOOD_VERSION"
command -v blood >/dev/null 2>&1 || die "blood is not on PATH — install Blood $BLOOD_VERSION first"
installed="$(blood --version | head -1 | awk '{print $2}')"
[ "$installed" = "$BLOOD_VERSION" ] || die "blood $installed is installed, this package needs $BLOOD_VERSION (BLOOD_TOOLCHAIN=$BLOOD_VERSION blood ... overrides)"
blood --version | head -1

say "Resolve packages and type-check"
blood pkg lock
blood check

say "Lint"
blood lint src/

say "Tests (VM engine)"
blood test --engine vm --all-reaching

say "Build native GUI ($arch)"
rm -rf dist-macos
mkdir -p dist-macos
blood build office.main -o blood-office
file blood-office

say "Smoke test the CLI"
./blood-office --version
./blood-office --help >/dev/null
./blood-office --write-samples dist-macos/samples
./blood-office --convert dist-macos/samples/sample.md dist-macos/samples/sample.pdf
./blood-office --convert dist-macos/samples/sample.docx dist-macos/samples/sample-from-docx.pdf
./blood-office --convert dist-macos/samples/sample.xlsx dist-macos/samples/sample.csv
./blood-office --convert dist-macos/samples/sample.pptx dist-macos/samples/sample.bslides
test -s dist-macos/samples/sample.pdf
test -s dist-macos/samples/sample-from-docx.pdf

say "Stage the local bundle"
cp blood-office "dist-macos/blood-office-${arch}"
cp LICENSE CHANGELOG.md README.md dist-macos/
cat > dist-macos/README.txt <<'TXT'
Blood Office for macOS — local build, not a published release.

Run ./blood-office in Terminal to open the GUI, or use the CLI:
  ./blood-office --help
  ./blood-office --version
  ./blood-office --convert in.docx out.pdf

The app is unsigned and not notarised: Gatekeeper blocks it when double
clicked from Finder. Launch it from Terminal (./blood-office) or clear the
quarantine flag after copying it to /Applications:
  xattr -d com.apple.quarantine /Applications/blood-office

samples/ holds the documents written by --write-samples and their conversions.
TXT

say "Checksums"
( cd dist-macos && shasum -a 256 "blood-office-${arch}" > SHA256SUMS.txt && cat SHA256SUMS.txt )

say "Done"
echo "bundle:   $ROOT/dist-macos"
echo "binary:   $ROOT/blood-office ($arch)"
echo "next:     run the GUI smoke (Writer, Calc, Slides, open/save a sample) and record it in GAP_ANALYSIS.md"
