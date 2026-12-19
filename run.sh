#!/bin/sh
# Start the Android + Claude Code container with a project mounted at /workspace.
#
# Usage, from your Android project folder:
#   ~/dev/android-claude-container/run.sh                       # interactive shell
#   ~/dev/android-claude-container/run.sh claude                # start Claude Code
#   ~/dev/android-claude-container/run.sh ./gradlew assembleDebug
#
# Settings (environment variables):
#   PROJECT_DIR  folder to mount at /workspace (default: current folder)
#   IMAGE        image tag (default: android-claude)
#   CPUS, MEMORY VM size (default: 6 CPUs, 8G; Gradle needs well over the 1 GB default)
#   RUN_ARGS     extra `container run` options, e.g. RUN_ARGS="-e FOO=bar"
#
# The Gradle cache and Claude's login live in named volumes, outside every repo,
# so they survive --rm and are shared by all projects.
set -eu

IMAGE="${IMAGE:-android-claude}"
PROJECT_DIR="$(cd "${PROJECT_DIR:-$PWD}" && pwd)"
CPUS="${CPUS:-6}"
MEMORY="${MEMORY:-8G}"

ensure_volume() {
  container volume inspect "$1" >/dev/null 2>&1 || container volume create -s "$2" "$1" >/dev/null
}
ensure_volume gradle-cache 40G
ensure_volume claude-config 2G

# One container per project, named after its folder.
name="android-$(basename "$PROJECT_DIR" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_.\n-' '-')"

[ $# -eq 0 ] && set -- bash -l

tty_flags="-i"
[ -t 0 ] && [ -t 1 ] && tty_flags="-it"

env_flags=""
[ -n "${ANTHROPIC_API_KEY:-}" ] && env_flags="-e ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY"

# shellcheck disable=SC2086  # env_flags and RUN_ARGS are meant to split into words
exec container run $tty_flags --rm --rosetta \
  --name "$name" \
  --cpus "$CPUS" --memory "$MEMORY" \
  -v "$PROJECT_DIR":/workspace \
  -v gradle-cache:/home/dev/.gradle \
  -v claude-config:/home/dev/.claude \
  $env_flags ${RUN_ARGS:-} \
  "$IMAGE" "$@"
