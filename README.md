# android-claude-container

An Android build environment with the Claude Code CLI, for
[Apple Container](https://github.com/apple/container) on an Apple Silicon Mac.
It holds no app code: you mount any Android project at `/workspace`, for
example [android-compose-starter](https://github.com/MikkoSpoo/android-compose-starter).

What's in the image: Debian 12 (arm64), OpenJDK 17, Android command-line tools,
platform-tools, `platforms;android-37.2`, `build-tools;36.0.0` (licenses
accepted), Gradle 9.9.4 and Claude Code. User `dev`, project at `/workspace`.

Suggested layout on the Mac:

```
~/dev/
  android-claude-container/ # this repo
  android-compose-starter/  # an app repo, mounted at /workspace
```

## 1. Build the image

```bash
cd ~/dev/android-claude-container
container build --build-arg USER_UID=$(id -u) -t android-claude .
```

`USER_UID` makes files that Gradle writes in your project belong to you. The
SDK download is around 1 GB. If `sdkmanager` runs out of memory, run
`container builder stop`, then `container builder start --memory 4G`.

Building the image accepts Google's Android SDK license (`sdkmanager --licenses`).

## 2. Run

From your Android project folder:

```bash
~/dev/android-claude-container/run.sh                         # shell
~/dev/android-claude-container/run.sh claude                  # Claude Code
~/dev/android-claude-container/run.sh ./gradlew assembleDebug # one-off build
```

A shell alias saves typing: `alias adev=~/dev/android-claude-container/run.sh`.

`run.sh` does the following:

- Creates two named volumes per project the first time:
  `gradle-cache-<name>` (Gradle's downloads and build cache) and
  `claude-config-<name>` (Claude's login), where `<name>` is the project
  folder's name, lowercased. They live outside every repo and survive `--rm`.
- Starts the container with `--rosetta`, `--cpus 6 --memory 8G`, and the
  current folder at `/workspace`. Apple Container's default VM has 1 GB,
  which is too little for Gradle.
- Passes `ANTHROPIC_API_KEY` through if it is set on the Mac.
- Passes your Mac's git `user.name` and `user.email` (if set) as
  `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL`/`GIT_COMMITTER_NAME`/`GIT_COMMITTER_EMAIL`,
  so commits made in the container are yours. They are never stored in the image.

Change it with environment variables: `PROJECT_DIR`, `IMAGE`, `CPUS`,
`MEMORY`, `SHARED_VOLUMES`, and `RUN_ARGS` for any extra `container run` options.

### Several projects at once

Each container is its own small VM, and a named volume can only be attached
to one VM at a time. That's why `run.sh` gives every project its own volumes,
so you can run containers for several projects side by side. What this means:

- Each project has its own Gradle cache, so the first build of each project
  downloads its dependencies again.
- Each project needs its own Claude login, once: run `claude` and log in the
  first time you use a project.

To go back to one shared cache and login for all projects, set
`SHARED_VOLUMES=1` (uses the volumes `gradle-cache` and `claude-config`).
Then only one container can run at a time.

Old volumes take up space until you remove them: `container volume list`,
then `container volume rm <name>`.

## Credentials

The full rules for people and agents are in [AGENTS.md](AGENTS.md). In short:

- No tokens, keys or passwords in the image, the Containerfile, scripts,
  repos, commits or logs.
- The container has no GitHub credentials, by design. Commit inside it if you
  like, but push from the Mac.
- If you ever need to push from the container, use a fine-grained token
  limited to that one repo, passed at runtime as an environment variable
  (`RUN_ARGS="-e GH_TOKEN=$GH_TOKEN"` with `GH_TOKEN` set only in your Mac shell), and
  never written to disk.
- `ANTHROPIC_API_KEY` is only passed through from the Mac's environment.
  (Like all `-e KEY=value` options, its value is visible in `ps` on the Mac
  while the container runs.)

`--rosetta` matters. The Android SDK's native tools (aapt2, zipalign, adb)
only exist for Linux x86_64, and Rosetta runs them inside this arm64
container. Without it, Gradle fails at resource processing with an
"exec format error" on aapt2.

## 3. Smoke test (inside the container)

```bash
java -version                                   # 17.x
gradle --version                                # 9.9.4
sdkmanager --list_installed
$ANDROID_HOME/build-tools/36.0.0/aapt2 version  # proves Rosetta works
adb version
claude --version
```

`sdkmanager`, `avdmanager` and `adb` are on `PATH` in every shell
(`$ANDROID_HOME/cmdline-tools/latest/bin` and `$ANDROID_HOME/platform-tools`).
Google is moving `sdkmanager`'s job into a new `android sdk` command. This
image still uses `sdkmanager`; switch the Containerfile over once
`android sdk` is in the command-line tools package and stable.

If `aapt2 version` fails even with `--rosetta`, build the amd64 variant.
Everything then runs under Rosetta, so it's slower but simpler:

```bash
container build --arch amd64 --build-arg USER_UID=$(id -u) -t android-claude:amd64 .
IMAGE=android-claude:amd64 RUN_ARGS="--arch amd64" ./run.sh
```

## 4. Phone and emulator

A container can't see USB devices. Run adb on the Mac, and point the adb in
the container at it.

**On the Mac (once):** install platform-tools
(`brew install --cask android-platform-tools`) or Android Studio. Plug in the
phone with USB debugging enabled. For the emulator, use Android Studio's
Device Manager with an arm64 system image. It runs natively on the Mac, which
an emulator inside the container can't do.

**Simplest way:** build in the container and install from the Mac. The project
folder is shared, so the APK is already there:

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

**So Claude can install and read logs itself:** have the Mac's adb server
listen on the container network:

```bash
# Mac, leave this running in its own terminal
adb kill-server
adb -a -P 5037 nodaemon server
```

```bash
# inside the container
export ADB_SERVER_SOCKET=tcp:$(ip route | awk '/default/ {print $3}'):5037
adb devices          # should list the phone and/or emulator-5554
./gradlew installDebug
```

`-a` makes the adb server listen on every interface, including your Wi-Fi.
Keep the macOS firewall on, or stop the server when you're done.

## Not yet confirmed on a real Mac

- **Rosetta inside an arm64 container.** `--rosetta` is a documented flag,
  but aapt2 hasn't been run through it yet. Step 3 checks this.
- **Ownership of bind-mounted files.** If you get "permission denied" in
  `/workspace`, check `ls -ln /workspace` against `id -u` on the Mac.
- **Host address for adb.** This assumes the container's default gateway is
  the Mac (normally 192.168.64.1). If not, run
  `sudo container system dns create host.container.internal --localhost <ip>`
  on the Mac and use `ADB_SERVER_SOCKET=tcp:host.container.internal:5037`.

## Other SDK levels and the NDK

For a project that needs another platform, rebuild with
`--build-arg ANDROID_PLATFORM=<name>` (list them with
`sdkmanager --list | grep platforms`). Gradle can also download missing
platforms itself, because the SDK folder is writable by `dev`.

The NDK isn't included. Google's Linux arm64 NDK is still beta (r31), so add
it only if you need C/C++.
