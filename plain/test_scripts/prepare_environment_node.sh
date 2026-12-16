#!/bin/bash
# Prepares the environment the conformance tests of a generated Node.js (Express) build run against:
# stages the build, installs dependencies (plus cheerio) and runs the production build, once.
# run_conformance_tests_node.sh (activate-only) then attaches to the prepared working folder.
# Run it again after every change to the build folder.
# Usage: prepare_environment_node.sh <build_folder>
# Exit codes: 0 success, 69 any failure.
#
# The working folder is /tmp/node_conformance_<basename>, not /tmp/node_<basename>:
# run_unittests_node.sh owns /tmp/node_<basename> and deletes it on exit.

UNRECOVERABLE_ERROR_EXIT_CODE=69

banner() { echo; echo "===== [$1/6] (prepare) $2 ====="; }
fail() {
  echo "Error: $1"
  echo "cwd: $(pwd); PATH=$PATH; NODE_PATH=$NODE_PATH"
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
}

banner 1 "Toolchain check"
for tool in node pnpm; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed."
done
echo "node: $(command -v node) $(node --version)"
echo "pnpm: $(command -v pnpm) $(pnpm --version)"
if [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 22 ]; then
  fail "Node.js 22 or newer required, found $(node --version)."
fi

banner 2 "Argument validation"
if [ -z "$1" ]; then
  echo "Usage: $0 <build_folder>"
  fail "missing build folder argument."
fi
case "$1" in /*) BUILD_FOLDER="$1" ;; *) BUILD_FOLDER="$(pwd)/$1" ;; esac
[ -d "$BUILD_FOLDER" ] || fail "build folder $BUILD_FOLDER does not exist."
echo "Build folder (read-only): $BUILD_FOLDER"
# The app port is APP_PORT if set, else the first free port from 3000 up; the run script reads it from .prepared_env.
if [ -z "$APP_PORT" ]; then
  APP_PORT=$(node -e '
    const net = require("net");
    const tryPort = (p) => {
      if (p > 3100) { process.exit(1); }
      const s = net.createServer();
      s.once("error", () => tryPort(p + 1));
      s.once("listening", () => s.close(() => console.log(p)));
      s.listen(p);
    };
    tryPort(3000);') || fail "no free port between 3000 and 3100."
  echo "APP_PORT not set; first free port from 3000: $APP_PORT"
else
  echo "APP_PORT from the environment: $APP_PORT"
fi

banner 3 "Working directory setup"
WORKING_FOLDER="/tmp/node_conformance_$(basename "$BUILD_FOLDER")"
# Kept between runs, outside the working folder: pnpm store, and node_modules of the
# previous prepare, so a repeated prepare only pays for what changed.
CACHE_FOLDER="/tmp/node_cache_$(basename "$BUILD_FOLDER")"
KEEP_FOLDER="$CACHE_FOLDER/keep"
echo "Working folder: $WORKING_FOLDER"
echo "Cache folder (kept between runs): $CACHE_FOLDER"
mkdir -p "$CACHE_FOLDER" || fail "cannot create $CACHE_FOLDER"
rm -rf "$KEEP_FOLDER" && mkdir -p "$KEEP_FOLDER" || fail "cannot create $KEEP_FOLDER"
if [ -d "$WORKING_FOLDER/node_modules" ]; then
  echo "Keeping node_modules of the previous prepare."
  mv "$WORKING_FOLDER/node_modules" "$KEEP_FOLDER/node_modules"
fi
echo "Wiping $WORKING_FOLDER"
rm -rf "$WORKING_FOLDER"
mkdir -p "$WORKING_FOLDER" || fail "cannot create $WORKING_FOLDER"

banner 4 "Copy the build"
echo "+ cp -R $BUILD_FOLDER/. $WORKING_FOLDER"
cp -R "$BUILD_FOLDER"/. "$WORKING_FOLDER" || fail "cannot copy the build."
rm -rf "$WORKING_FOLDER/node_modules" "$WORKING_FOLDER/dist"
if [ -d "$KEEP_FOLDER/node_modules" ]; then
  mv "$KEEP_FOLDER/node_modules" "$WORKING_FOLDER/node_modules"
fi
rm -rf "$KEEP_FOLDER"

banner 5 "Enter the working directory"
cd "$WORKING_FOLDER" 2>/dev/null
if [ $? -ne 0 ]; then
  fail "cannot enter $WORKING_FOLDER"
fi
echo "cwd: $(pwd)"

banner 6 "Install dependencies and build"
start_time=$(date +%s)
export PNPM_STORE_DIR="$CACHE_FOLDER/pnpm-store"
export CI=true
echo "+ pnpm install --store-dir $PNPM_STORE_DIR (manifest: $WORKING_FOLDER/package.json)"
pnpm install --store-dir "$PNPM_STORE_DIR" || fail "'pnpm install' failed."
if [ -d node_modules/cheerio ]; then
  echo "cheerio already in $WORKING_FOLDER/node_modules"
else
  echo "+ pnpm add -D cheerio --store-dir $PNPM_STORE_DIR"
  pnpm add -D cheerio --store-dir "$PNPM_STORE_DIR" || fail "'pnpm add -D cheerio' failed."
fi
echo "+ pnpm build"
pnpm build || fail "'pnpm build' failed."
[ -f dist/server.js ] || fail "'pnpm build' left no dist/server.js."
echo "APP_PORT=$APP_PORT" > .prepared_env

echo
echo "Summary: node app prepared in $WORKING_FOLDER (node_modules: $WORKING_FOLDER/node_modules, build: $WORKING_FOLDER/dist, port $APP_PORT) in $(( $(date +%s) - start_time )) seconds; exit 0"
exit 0
