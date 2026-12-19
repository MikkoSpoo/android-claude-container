#!/bin/sh
# Start the Android + Claude Code container with a project mounted at /workspace.
#
# Usage, from your Android project folder:
#   ~/dev/android-claude-container/run.sh                       # interactive shell
#   ~/dev/android-claude-container/run.sh claude                # start Claude Code
#   ~/dev/android-claude-container/run.sh ./gradlew assembleDebug
#
# Settings (environment variables):
#   PROJECT_DIR    folder to mount at /workspace (default: current folder)
#   IMAGE          image tag (default: android-claude)
#   CPUS, MEMORY   VM size (default: 6 CPUs, 8G; Gradle needs well over the 1 GB default)
#   SHARED_VOLUMES 1 = use the shared volumes gradle-cache and claude-config
#                  (only one container at a time can then run)
#   RUN_ARGS       extra `container run` options, e.g. RUN_ARGS="-e FOO=bar"
#
# The Gradle cache and Claude's login live in named volumes, outside every repo,
# so they survive --rm. A named volume attaches to one container VM at a time,
# so by default each project gets its own: gradle-cache-<name>, claude-config-<name>.
#
# Credentials: see AGENTS.md. Only ANTHROPIC_API_KEY (if set) and the Mac's git
# user.name/user.email are passed in at runtime; nothing is written into the image.
set -eu

IMAGE="${IMAGE:-android-claude}"
PROJECT_DIR="$(cd "${PROJECT_DIR:-$PWD}" && pwd)"
CPUS="${CPUS:-6}"
MEMORY="${MEMORY:-8G}"

# Project name from the folder, lowercased, safe for container and volume names.
project="$(basename "$PROJECT_DIR" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_.\n-' '-')"
# One container per project.
name="android-$project"

if [ "${SHARED_VOLUMES:-0}" = 1 ]; then
  gradle_vol=gradle-cache
  claude_vol=claude-config
else
  gradle_vol="gradle-cache-$project"
  claude_vol="claude-config-$project"
fi

ensure_volume() {
  container volume inspect "$1" >/dev/null 2>&1 || container volume create -s "$2" "$1" >/dev/null
}
ensure_volume "$gradle_vol" 40G
ensure_volume "$claude_vol" 2G

[ $# -eq 0 ] && set -- bash -l

tty_flags="-i"
[ -t 0 ] && [ -t 1 ] && tty_flags="-it"

# Runtime-only pass-through from the Mac, each only if set; nothing goes into
# the image. The list is built back to front with `set --` so that values with
# spaces (a git name) stay one argument: -e ... IMAGE COMMAND...
set -- "$IMAGE" "$@"

[ -n "${ANTHROPIC_API_KEY:-}" ] && set -- -e "ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY" "$@"

# Git identity as the Mac sees it for this project (repo config, then global).
git_name="$(git -C "$PROJECT_DIR" config --get user.name 2>/dev/null || true)"
git_email="$(git -C "$PROJECT_DIR" config --get user.email 2>/dev/null || true)"
if [ -n "$git_name" ]; then
  set -- -e "GIT_AUTHOR_NAME=$git_name" -e "GIT_COMMITTER_NAME=$git_name" "$@"
fi
if [ -n "$git_email" ]; then
  set -- -e "GIT_AUTHOR_EMAIL=$git_email" -e "GIT_COMMITTER_EMAIL=$git_email" "$@"
fi

# shellcheck disable=SC2086  # tty_flags and RUN_ARGS are meant to split into words
exec container run $tty_flags --rm --rosetta \
  --name "$name" \
  --cpus "$CPUS" --memory "$MEMORY" \
  -v "$PROJECT_DIR":/workspace \
  -v "$gradle_vol":/home/dev/.gradle \
  -v "$claude_vol":/home/dev/.claude \
  ${RUN_ARGS:-} "$@"
