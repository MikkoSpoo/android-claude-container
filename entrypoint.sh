#!/bin/sh
# Runs as root only long enough to make the mounted volumes writable by `dev`,
# then drops to `dev` for the real command. New named volumes start out
# root-owned, so this fixes the Gradle cache and Claude config on first run.
set -e
uid="$(id -u dev)"
gid="$(id -g dev)"
for d in "$GRADLE_USER_HOME" "$CLAUDE_CONFIG_DIR"; do
  mkdir -p "$d"
  if [ "$(stat -c %u "$d")" != "$uid" ]; then
    chown -R "$uid:$gid" "$d"
  fi
done
exec setpriv --reuid="$uid" --regid="$gid" --init-groups "$@"
