# Instructions for agents working in this repo

This repo builds a container image (Android SDK + Claude Code) and the
`run.sh` script that starts it. See README.md for what it does.

## Credentials policy

- **Never put secrets anywhere persistent.** No tokens, API keys, passwords,
  SSH keys or other credentials in the image, the Containerfile (including
  `ARG`/`ENV` defaults), scripts, any repo, commit messages, or logs and
  command output you print. Build args and `ENV` end up in the image history,
  so they count as "the image".
- **No GitHub credentials in the container, by design.** Don't add any, don't
  ask for any, and don't set up SSH keys or credential helpers. Commit inside
  the container if asked; push from the Mac.
- **If pushing from the container is ever really needed:** use a GitHub
  fine-grained personal access token limited to that one repository (Contents:
  read/write, short expiry), passed at runtime as an environment variable
  (e.g. `RUN_ARGS="-e GH_TOKEN=$GH_TOKEN"`, with the value set only in the Mac
  shell for that session). Never write it to disk: not in
  `~/.git-credentials`, `.netrc`, a git remote URL, a config file or a shell
  history entry.
- **`ANTHROPIC_API_KEY` is only passed through** from the Mac's environment by
  `run.sh` at runtime, if set. Never hard-code it, default it, or save it.
- **Git identity** (`user.name`/`user.email`) is read from the Mac's git config
  by `run.sh` and passed as `GIT_AUTHOR_*`/`GIT_COMMITTER_*` env vars. It is
  not baked into the image.

If a change would break any of these rules, stop and ask instead.
