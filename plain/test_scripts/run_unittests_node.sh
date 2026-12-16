#!/bin/bash
# Runs the Vitest unit tests of a generated Node.js (Express) build folder.
# Usage: run_unittests_node.sh <build_folder>
# Exit codes: 1 bad usage, 2 filesystem problem, 69 toolchain missing, else vitest's code.

banner() { echo; echo "===== [$1/7] $2 ====="; }

banner 1 "Toolchain check"
if ! command -v node >/dev/null 2>&1; then
  echo "Error: node is not installed (Node.js 22 or newer required)."
  exit 69
fi
NODE_MAJOR=$(node -p 'process.versions.node.split(".")[0]')
echo "node: $(command -v node) $(node --version)"
if [ "$NODE_MAJOR" -lt 22 ]; then
  echo "Error: Node.js 22 or newer required, found $(node --version)."
  exit 69
fi
if ! command -v pnpm >/dev/null 2>&1; then
  echo "Error: pnpm is not installed."
  exit 69
fi
echo "pnpm: $(command -v pnpm) $(pnpm --version)"

banner 2 "Argument validation"
if [ -z "$1" ]; then
  echo "Error: No build folder provided."
  echo "Usage: $0 <build_folder>"
  exit 1
fi
SOURCE_FOLDER="$(cd "$1" 2>/dev/null && pwd)"
if [ -z "$SOURCE_FOLDER" ]; then
  echo "Error: Build folder '$1' does not exist."
  exit 2
fi
echo "Source build folder (read-only): $SOURCE_FOLDER"

banner 3 "Working directory setup"
WORKING_FOLDER="/tmp/node_$(basename "$SOURCE_FOLDER")"
echo "Working folder: $WORKING_FOLDER"
trap 'echo "Removing $WORKING_FOLDER"; rm -rf "$WORKING_FOLDER"' EXIT
if [ -d "$WORKING_FOLDER" ]; then
  echo "Wiping existing working folder."
  rm -rf "$WORKING_FOLDER"
fi
mkdir -p "$WORKING_FOLDER" || exit 2

banner 4 "Copy the build"
echo "+ cp -R $SOURCE_FOLDER/. $WORKING_FOLDER"
cp -R "$SOURCE_FOLDER"/. "$WORKING_FOLDER" || exit 2
rm -rf "$WORKING_FOLDER/node_modules" "$WORKING_FOLDER/dist"

banner 5 "Enter the working directory"
cd "$WORKING_FOLDER" 2>/dev/null || { echo "Error: cannot enter $WORKING_FOLDER"; exit 2; }
echo "cwd: $(pwd)"

banner 6 "Install dependencies into ./node_modules"
# The pnpm store lives outside the working folder, so it survives its wipe and is reused across runs.
CACHE_FOLDER="/tmp/node_cache_$(basename "$SOURCE_FOLDER")"
mkdir -p "$CACHE_FOLDER" || exit 2
echo "Cache folder (kept between runs): $CACHE_FOLDER"
export PNPM_STORE_DIR="$CACHE_FOLDER/pnpm-store"
export CI=true
echo "+ pnpm install --store-dir $PNPM_STORE_DIR (manifest: $WORKING_FOLDER/package.json)"
pnpm install --store-dir "$PNPM_STORE_DIR"
INSTALL_EXIT=$?
if [ $INSTALL_EXIT -ne 0 ]; then
  echo "Error: pnpm install failed with exit code $INSTALL_EXIT in $(pwd) (PATH=$PATH)."
  exit $INSTALL_EXIT
fi

banner 7 "Run the unit tests"
echo "+ pnpm exec vitest run"
pnpm exec vitest run
TEST_EXIT=$?
echo
echo "Summary: 'pnpm exec vitest run' exited with $TEST_EXIT in $WORKING_FOLDER"
exit $TEST_EXIT
