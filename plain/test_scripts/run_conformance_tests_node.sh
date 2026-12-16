#!/bin/bash
# Runs Vitest HTTP conformance tests against a prepared Node.js (Express) build (activate-only variant).
# prepare_environment_node.sh must have run first: it stages, installs and builds.
# This script only starts the built app, runs the tests and stops the app.
# Usage: run_conformance_tests_node.sh <build_folder> <conformance_tests_folder>
# Exit codes: 69 unrecoverable invocation error, 1 no tests discovered, else Vitest's code.

UNRECOVERABLE_ERROR_EXIT_CODE=69

banner() { echo; echo "===== [$1/8] (activate-only) $2 ====="; }

banner 1 "Toolchain check"
for tool in node pnpm curl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Error: $tool is not installed."
    exit $UNRECOVERABLE_ERROR_EXIT_CODE
  fi
done
echo "node: $(command -v node) $(node --version)"
echo "pnpm: $(command -v pnpm) $(pnpm --version)"
if [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 22 ]; then
  echo "Error: Node.js 22 or newer required."
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
fi

banner 2 "Argument validation"
if [ -z "$1" ] || [ -z "$2" ]; then
  echo "Error: missing argument."
  echo "Usage: $0 <build_folder> <conformance_tests_folder>"
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
fi

banner 3 "Resolve paths"
case "$1" in /*) BUILD_FOLDER="$1" ;; *) BUILD_FOLDER="$(pwd)/$1" ;; esac
case "$2" in /*) CONFORMANCE_TESTS_FOLDER="$2" ;; *) CONFORMANCE_TESTS_FOLDER="$(pwd)/$2" ;; esac
echo "Build folder (read-only): $BUILD_FOLDER"
echo "Conformance tests folder (read-only): $CONFORMANCE_TESTS_FOLDER"

banner 4 "Verify the prepared environment"
WORKING_FOLDER="/tmp/node_conformance_$(basename "$BUILD_FOLDER")"
echo "Working folder (owned by prepare_environment_node.sh, never deleted here): $WORKING_FOLDER"
for required in "$WORKING_FOLDER" "$WORKING_FOLDER/node_modules" "$WORKING_FOLDER/dist/server.js" "$WORKING_FOLDER/.prepared_env"; do
  if [ ! -e "$required" ]; then
    echo "Error: prepared environment missing ($required) - did you run prepare_environment_node.sh $BUILD_FOLDER first?"
    exit $UNRECOVERABLE_ERROR_EXIT_CODE
  fi
done
echo "activate-only variant: found $WORKING_FOLDER/node_modules and $WORKING_FOLDER/dist/server.js from a prior prepare_environment_node.sh run"

banner 5 "Enter the working directory"
cd "$WORKING_FOLDER" 2>/dev/null
if [ $? -ne 0 ]; then
  echo "Error: cannot enter $WORKING_FOLDER"
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
fi
echo "cwd: $(pwd)"

banner 6 "Activate the prepared environment"
# The port is the one chosen by the prepare script.
. ./.prepared_env
export PORT="$APP_PORT"
export APP_BASE_URL="http://localhost:${APP_PORT}"
# The app and the tests read APP_BASE_URL; BASE_URL is avoided because Vitest overwrites it with "/".
APP_URL="$APP_BASE_URL"
export CI=true
echo "APP_PORT: $APP_PORT (from $WORKING_FOLDER/.prepared_env)"
echo "APP_BASE_URL: $APP_BASE_URL"

banner 7 "Start the app"
if curl -s -o /dev/null "$APP_URL/"; then
  echo "Error: something already answers on $APP_URL - stop it, or prepare with another APP_PORT."
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
fi
STAGED_TESTS_FOLDER="$WORKING_FOLDER/conformance_tests"
APP_PID=""
cleanup() {
  if [ -n "$APP_PID" ]; then
    echo "Stopping app (pid $APP_PID)"
    pkill -P "$APP_PID" 2>/dev/null
    kill "$APP_PID" 2>/dev/null
    wait "$APP_PID" 2>/dev/null
  fi
  rm -rf "$STAGED_TESTS_FOLDER" "$WORKING_FOLDER/vitest.conformance.config.mjs"
}
trap cleanup EXIT
# The server is started with node directly, so the pid is the server itself and the kill reaches it.
echo "+ node dist/server.js (PORT=$PORT)"
node dist/server.js &
APP_PID=$!
for i in $(seq 1 60); do
  if curl -s -o /dev/null "$APP_URL/"; then break; fi
  if ! kill -0 "$APP_PID" 2>/dev/null; then break; fi
  sleep 0.5
done
if ! curl -s -o /dev/null "$APP_URL/"; then
  echo "Error: app did not start on $APP_URL (cwd $(pwd))"
  exit $UNRECOVERABLE_ERROR_EXIT_CODE
fi
echo "App answers on $APP_URL"

banner 8 "Run the conformance tests"
# Tests are copied next to node_modules so their imports (vitest, cheerio) resolve;
# the copy is removed on exit.
rm -rf "$STAGED_TESTS_FOLDER"
echo "+ cp -R $CONFORMANCE_TESTS_FOLDER/. $STAGED_TESTS_FOLDER"
mkdir -p "$STAGED_TESTS_FOLDER" && cp -R "$CONFORMANCE_TESTS_FOLDER"/. "$STAGED_TESTS_FOLDER" || exit $UNRECOVERABLE_ERROR_EXIT_CODE
cat > vitest.conformance.config.mjs <<EOF
export default {
  test: {
    root: '${WORKING_FOLDER}',
    include: ['conformance_tests/**/*.test.ts'],
    environment: 'node',
    fileParallelism: false,
    testTimeout: 30000,
  },
};
EOF
CMD="pnpm exec vitest run --config $WORKING_FOLDER/vitest.conformance.config.mjs"
echo "+ $CMD (cwd $(pwd))"
output=$($CMD 2>&1)
exit_code=$?
echo "$output"
if echo "$output" | grep -q "No test files found"; then
  echo "Error: no conformance tests discovered in $CONFORMANCE_TESTS_FOLDER"
  exit 1
fi
echo
echo "Summary: activate-only; '$CMD' exited with $exit_code; tests $CONFORMANCE_TESTS_FOLDER; working folder $WORKING_FOLDER"
exit $exit_code
