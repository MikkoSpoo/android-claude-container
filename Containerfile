# Android build environment + Claude Code CLI for Apple Container
#
# Native linux/arm64 image. Google still ships the SDK's native host tools
# (aapt2, zipalign, adb, ...) for Linux x86_64 only, so this image also installs
# a minimal x86_64 runtime (glibc, libstdc++, zlib) and expects the container to
# be started with `--rosetta`, which lets those x86_64 binaries run translated.
# Java, Gradle, Kotlin and Claude Code all run natively on arm64.
#
# The same file also builds a plain amd64 image (`container build --arch amd64`)
# as a fallback if Rosetta inside the arm64 container gives trouble.
#
# See README.md for build and run instructions.

FROM debian:bookworm-slim

ARG TARGETARCH
# Build number of the "Command line tools only" Linux zip.
# From Google's repository2-3.xml (Dec 2026).
ARG CMDLINE_TOOLS_BUILD=17093898
# Compose 1.13 (BOM 2026.12) needs compileSdk 37.2; build-tools 36.0.0 is the AGP default.
ARG ANDROID_PLATFORM=android-37.2
ARG BUILD_TOOLS=36.0.0
# Matches the app repo's wrapper. Projects normally use their own ./gradlew;
# this system Gradle is for `gradle init` and new projects.
ARG GRADLE_VERSION=9.9.4
# Match your Mac user id so files written to the mounted project are yours.
# Pass --build-arg USER_UID=$(id -u) when building.
ARG USER_UID=501
ARG USER_GID=20

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    HOME=/home/dev \
    JAVA_HOME=/usr/lib/jvm/java-17 \
    ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    GRADLE_HOME=/opt/gradle \
    GRADLE_USER_HOME=/home/dev/.gradle \
    CLAUDE_CONFIG_DIR=/home/dev/.claude
# sdkmanager, avdmanager (cmdline-tools) and adb (platform-tools) on PATH.
# ENV covers `container run ... <cmd>`; the profile.d script below covers login
# shells (`bash -l`, the default CMD), because Debian's /etc/profile resets PATH.
ENV PATH=/home/dev/.local/bin:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${GRADLE_HOME}/bin:${JAVA_HOME}/bin:${PATH}
RUN printf '%s\n' \
      '# Re-add tool paths that /etc/profile resets (see Containerfile).' \
      'for d in "$JAVA_HOME/bin" "$GRADLE_HOME/bin" "$ANDROID_HOME/platform-tools" "$ANDROID_HOME/cmdline-tools/latest/bin" "$HOME/.local/bin"; do' \
      '  case ":$PATH:" in *":$d:"*) ;; *) PATH="$d:$PATH" ;; esac' \
      'done' \
      'export PATH' \
      > /etc/profile.d/android-path.sh

# --- OS packages, JDK 17, and the x86_64 runtime for the SDK's native tools ---
RUN set -eux; \
    if [ "$TARGETARCH" = "arm64" ]; then dpkg --add-architecture amd64; fi; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        openjdk-17-jdk-headless \
        ca-certificates curl unzip zip git openssh-client \
        procps less file jq ripgrep iproute2; \
    if [ "$TARGETARCH" = "arm64" ]; then \
        apt-get install -y --no-install-recommends \
            libc6:amd64 libstdc++6:amd64 libgcc-s1:amd64 zlib1g:amd64; \
    fi; \
    ln -s "/usr/lib/jvm/java-17-openjdk-$(dpkg --print-architecture)" "$JAVA_HOME"; \
    rm -rf /var/lib/apt/lists/*

# --- Non-root user (Claude Code refuses --dangerously-skip-permissions as root) ---
RUN set -eux; \
    if ! getent group "$USER_GID" >/dev/null; then groupadd -g "$USER_GID" dev; fi; \
    useradd -m -u "$USER_UID" -g "$USER_GID" -s /bin/bash dev; \
    mkdir -p "$ANDROID_HOME" "$GRADLE_USER_HOME" "$CLAUDE_CONFIG_DIR" /workspace; \
    chown -R dev:"$USER_GID" "$ANDROID_HOME" /home/dev /workspace

# --- Gradle (checksum verified against services.gradle.org) ---
RUN set -eux; \
    cd /tmp; \
    curl -fsSLo gradle.zip "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip"; \
    echo "$(curl -fsSL "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip.sha256")  gradle.zip" | sha256sum -c -; \
    unzip -q gradle.zip -d /opt; \
    mv "/opt/gradle-${GRADLE_VERSION}" "$GRADLE_HOME"; \
    rm gradle.zip

USER dev

# --- Android SDK: command-line tools, licenses, platform-tools, platform, build-tools ---
RUN set -eux; \
    cd /tmp; \
    curl -fsSLo clt.zip "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip"; \
    unzip -q clt.zip -d clt; \
    mkdir -p "$ANDROID_HOME/cmdline-tools"; \
    mv clt/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"; \
    rm -rf clt clt.zip; \
    (yes || true) | sdkmanager --licenses > /dev/null; \
    sdkmanager --install \
        "platform-tools" \
        "platforms;${ANDROID_PLATFORM}" \
        "build-tools;${BUILD_TOOLS}"; \
    rm -rf "$HOME/.android/cache"

# --- Claude Code CLI (native installer, installs to ~/.local/bin) ---
RUN curl -fsSL https://claude.ai/install.sh | bash && claude --version

USER root
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash", "-l"]
