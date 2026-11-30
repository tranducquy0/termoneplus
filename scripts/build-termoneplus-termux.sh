#!/usr/bin/env bash
set -Eeuo pipefail

# Set up the Termux-side Android toolchain and build TermOne Plus.
# Run from any directory: bash scripts/build-termoneplus-termux.sh [setup|build|all]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-all}"
SDK_VERSION="37"
SDK_PLATFORM_PACKAGE="platforms;android-37.0"
SDK_PLATFORM_DIR="android-37.0"
BUILD_TOOLS_VERSION="37.0.0"
NDK_VERSION="23.2.8568313"
NDK_RELEASE="r23"
CMDLINE_TOOLS_REVISION="13114758"
BUILD_TOOLS_ARM64_RELEASE="35.0.2"

# TMPDIR is set below, before any functions use it.
TMPDIR="${TMPDIR:-${PREFIX:-/tmp}/tmp}"
mkdir -p "$TMPDIR"
WORK_DIR="$(mktemp -d "$TMPDIR/termoneplus-build.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [[ -z "${PREFIX:-}" || ! -x "$PREFIX/bin/pkg" ]]; then
    die "Run this script inside Termux."
fi

case "$MODE" in
    setup|build|all) ;;
    *) die "Usage: $0 [setup|build|all]" ;;
esac

ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$PREFIX/opt/android-sdk}}"
export ANDROID_HOME ANDROID_SDK_ROOT="$ANDROID_HOME"
export JAVA_HOME="${JAVA_HOME:-$PREFIX/lib/jvm/java-17-openjdk}"
export PATH="$JAVA_HOME/bin:$PREFIX/bin:$PATH"
export CMAKE_POLICY_VERSION_MINIMUM=3.5

setup_termux_packages() {
    pkg install -y \
        openjdk-17 curl unzip jq file coreutils cmake ninja clang \
        aapt2 aidl apksigner d8 android-tools

    [[ -x "$JAVA_HOME/bin/java" ]] || die "Java 17 not found at $JAVA_HOME. Set JAVA_HOME to your Termux JDK 17 directory."

    mkdir -p "$ANDROID_HOME/cmdline-tools"
    local sdkmanager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
    if [[ ! -x "$sdkmanager" ]]; then
        local tools_zip="$WORK_DIR/cmdline-tools.zip"
        local tools_dir="$WORK_DIR/cmdline-tools"
        mkdir -p "$tools_dir"
        curl --fail --location --retry 3 \
            "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_REVISION}_latest.zip" \
            --output "$tools_zip"
        unzip -q "$tools_zip" -d "$tools_dir"
        mkdir -p "$ANDROID_HOME/cmdline-tools/latest"
        cp -R "$tools_dir/cmdline-tools/." "$ANDROID_HOME/cmdline-tools/latest/"
        rm -rf "$tools_dir" "$tools_zip"
    fi

    # `yes` exits on the expected broken pipe once sdkmanager has accepted
    # every license. Ignore that producer status while still checking the
    # sdkmanager status (the final command in the pipeline).
    set +o pipefail
    yes | "$sdkmanager" --sdk_root="$ANDROID_HOME" --licenses >/dev/null
    set -o pipefail
    "$sdkmanager" --sdk_root="$ANDROID_HOME" --channel=3 --install \
        "$SDK_PLATFORM_PACKAGE" \
        "build-tools;${BUILD_TOOLS_VERSION}"

    install_arm64_ndk
    install_termux_build_tools
}

install_arm64_ndk() {
    local ndk_dir="$ANDROID_HOME/ndk/$NDK_VERSION"
    if [[ -x "$ndk_dir/toolchains/llvm/prebuilt/linux-aarch64/bin/clang" ]]; then
        return
    fi
    [[ ! -e "$ndk_dir" ]] || die "An incompatible NDK already exists at $ndk_dir. Use a fresh ANDROID_HOME to avoid replacing it."

    # Google's NDK archives contain x86_64 host tools. Use the aarch64 build
    # of the same NDK revision so CMake can run natively in Termux.
    local release_json="$WORK_DIR/ndk-release.json"
    local asset_url archive digest extract_dir ndk_root asset
    curl --fail --location --retry 3 \
        "https://api.github.com/repos/HomuHomu833/android-ndk-custom/releases/tags/${NDK_RELEASE}" \
        --output "$release_json"
    asset="$(jq -r '.assets[] | select(.name | test("aarch64-linux-android.*\\.(tar\\.xz|txz)$")) | .name' "$release_json" | head -n 1)"
    [[ -n "$asset" ]] || die "Could not find an ARM64 Android NDK asset in release ${NDK_RELEASE}."
    asset_url="$(jq -r --arg asset "$asset" '.assets[] | select(.name == $asset) | .browser_download_url' "$release_json")"
    digest="$(jq -r --arg asset "$asset" '.assets[] | select(.name == $asset) | .digest // empty' "$release_json")"
    archive="$WORK_DIR/$asset"
    extract_dir="$WORK_DIR/ndk-extract"
    mkdir -p "$extract_dir"
    curl --fail --location --retry 3 "$asset_url" --output "$archive"
    if [[ "$digest" == sha256:* ]]; then
        printf '%s  %s\n' "${digest#sha256:}" "$archive" | sha256sum --check --status \
            || die "NDK archive checksum did not match the release metadata."
    fi

    tar -xf "$archive" -C "$extract_dir"
    ndk_root="$(find "$extract_dir" -type f -name source.properties -print -quit | xargs -r dirname)"
    [[ -n "$ndk_root" ]] || die "NDK archive did not contain source.properties."
    grep -q "Pkg.Revision = ${NDK_VERSION}" "$ndk_root/source.properties" \
        || die "Downloaded NDK is not revision ${NDK_VERSION}."
    [[ -x "$ndk_root/toolchains/llvm/prebuilt/linux-aarch64/bin/clang" ]] \
        || die "Downloaded NDK does not contain the Termux ARM64 host toolchain."

    mkdir -p "$(dirname "$ndk_dir")"
    cp -R "$ndk_root" "$ndk_dir"
    rm -rf "$extract_dir" "$archive" "$release_json"
}

install_termux_build_tools() {
    local build_tools="$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION"
    local tools_zip tools_dir tools_json tools_url tool
    mkdir -p "$build_tools"
    tools_json="$WORK_DIR/build-tools-release.json"
    tools_zip="$WORK_DIR/build-tools.zip"
    tools_dir="$WORK_DIR/build-tools"
    curl --fail --location --retry 3 \
        "https://api.github.com/repos/lzhiyong/android-sdk-tools/releases/tags/${BUILD_TOOLS_ARM64_RELEASE}" \
        --output "$tools_json"
    tools_url="$(jq -r '.assets[] | select(.name == "android-sdk-tools-static-aarch64.zip") | .browser_download_url' "$tools_json")"
    [[ -n "$tools_url" ]] || die "ARM64 Android build-tools download was not found."
    curl --fail --location --retry 3 "$tools_url" --output "$tools_zip"
    mkdir -p "$tools_dir"
    unzip -oq "$tools_zip" -d "$tools_dir"
    for tool in zipalign; do
        local tool_path="$tools_dir/build-tools/$tool"
        [[ -x "$tool_path" ]] || die "ARM64 build-tools archive is missing $tool."
        cp "$tool_path" "$build_tools/$tool"
        chmod +x "$build_tools/$tool"
    done
    for tool in aapt2 aidl; do
        [[ -x "$PREFIX/bin/$tool" ]] || die "Termux $tool is not installed."
        ln -sf "$PREFIX/bin/$tool" "$build_tools/$tool"
    done
    rm -rf "$tools_dir" "$tools_zip" "$tools_json"

    [[ -f "$ANDROID_HOME/platforms/$SDK_PLATFORM_DIR/android.jar" ]] \
        || die "Android API ${SDK_VERSION} platform was not installed."
    [[ -x "$ANDROID_HOME/ndk/$NDK_VERSION/toolchains/llvm/prebuilt/linux-aarch64/bin/clang" ]] \
        || die "ARM64 NDK ${NDK_VERSION} is missing."
    [[ -x "$build_tools/zipalign" ]] || die "Build-tools zipalign is missing."
    file "$build_tools/zipalign" | grep -qi 'aarch64' \
        || die "zipalign is not an ARM64 executable."
}

build_project() {
    [[ -f "$ANDROID_HOME/platforms/$SDK_PLATFORM_DIR/android.jar" ]] \
        || die "SDK is not set up. Run '$0 setup' first."
    [[ -x "$ANDROID_HOME/ndk/$NDK_VERSION/toolchains/llvm/prebuilt/linux-aarch64/bin/clang" ]] \
        || die "ARM64 NDK is missing. Run '$0 setup' first."
    [[ -x "$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION/zipalign" ]] \
        || die "ARM64 zipalign is missing. Run '$0 setup' first."

    local aapt2="$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION/aapt2"
    [[ -x "$aapt2" ]] || die "Termux aapt2 is missing. Run '$0 setup' first."

    # The project requests a JetBrains-vendor JDK toolchain. In Termux, use
    # the locally installed OpenJDK 17 instead of trying to download a desktop JDK.
    local init_script="$WORK_DIR/termoneplus-termux.init.gradle"
    cat > "$init_script" <<'GRADLE_INIT'
gradle.projectsEvaluated {
    allprojects { project ->
        def javaExtension = project.extensions.findByName("java")
        if (javaExtension != null) {
            javaExtension.toolchain.vendor = org.gradle.jvm.toolchain.JvmVendorSpec.any()
        }
    }
}
GRADLE_INIT

    cd "$ROOT_DIR"
    ./gradlew --no-daemon --max-workers="${TERMUX_GRADLE_WORKERS:-2}" \
        -Dorg.gradle.native=false \
        -Dorg.gradle.vfs.watch=false \
        -I "$init_script" \
        -Pandroid.aapt2FromMavenOverride="$aapt2" \
        assembleFullDebug
    rm -f "$init_script"
    printf '\nAPK output: %s\n' "$ROOT_DIR/term/build/outputs/apk/full/debug/term-full-debug.apk"
}

case "$MODE" in
    setup) setup_termux_packages ;;
    build) build_project ;;
    all)
        setup_termux_packages
        build_project
        ;;
esac
