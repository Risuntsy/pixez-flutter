#!/usr/bin/env bash
# Builds the Linux release bundle (natively or inside a rootless Fedora podman container)
# and packages + GPG-signs the Fedora x86_64 RPM.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

HOST_FEDORA_VERSION=""
if [ -r /etc/os-release ]; then
  HOST_FEDORA_VERSION="$(. /etc/os-release && [ "${ID:-}" = "fedora" ] && printf '%s' "${VERSION_ID:-}" || true)"
fi
FEDORA_VERSION="${FEDORA_VERSION:-${HOST_FEDORA_VERSION:-45}}"
RPM_DIST="fc${FEDORA_VERSION}"
RPM_IMAGE="localhost/pixez-build:${RPM_DIST}"

BUILD_NAME="${BUILD_NAME:-$(sed -nE 's/.*tagName[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$ROOT/lib/constants.dart" | head -n1)}"
BUILD_NAME="${BUILD_NAME#v}"
BUILD_NAME="${BUILD_NAME:-0.9.114}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD)}"

run_flutter_build() {
  cd "$ROOT"
  flutter pub get --no-example --enforce-lockfile
  (
    cd "$ROOT/plugins/rhttp/rhttp"
    flutter pub get
    dart run build_runner build --delete-conflicting-outputs
  )
  dart run build_runner build --delete-conflicting-outputs
  flutter build linux \
    --release \
    --no-pub \
    --build-name="$BUILD_NAME" \
    --build-number="$BUILD_NUMBER"
}

if pkg-config --exists gtk+-3.0 && pkg-config --exists webkit2gtk-4.1; then
  run_flutter_build
elif command -v podman >/dev/null 2>&1; then
  if ! podman image exists "$RPM_IMAGE"; then
    TMP_CTX="$(mktemp -d)"
    trap 'rm -rf "$TMP_CTX"' EXIT
    cat <<EOF > "$TMP_CTX/Containerfile"
FROM registry.fedoraproject.org/fedora:${FEDORA_VERSION}
RUN dnf install -y \
      clang lld cmake ninja-build pkgconf-pkg-config \
      gtk3-devel webkit2gtk4.1-devel \
      rpm-build rpm-sign gnupg2 patchelf \
      git curl jq tar xz unzip which findutils \
    && dnf clean all
EOF
    podman build -t "$RPM_IMAGE" -f "$TMP_CTX/Containerfile" "$TMP_CTX"
    rm -rf "$TMP_CTX"
    trap - EXIT
  fi

  FLUTTER_BIN="$(command -v flutter)"
  FLUTTER_ROOT="$(cd "$(dirname "$FLUTTER_BIN")/.." && pwd)"
  CARGO_HOME_DIR="${CARGO_HOME:-$HOME/.cargo}"
  RUSTUP_HOME_DIR="${RUSTUP_HOME:-$HOME/.rustup}"
  PUB_CACHE_DIR="${PUB_CACHE:-$HOME/.pub-cache}"
  mkdir -p "$PUB_CACHE_DIR"

  podman run --rm --userns=keep-id --security-opt label=disable \
    -e "HOME=/tmp/pixez-home" \
    -e "CARGO_HOME=$CARGO_HOME_DIR" \
    -e "RUSTUP_HOME=$RUSTUP_HOME_DIR" \
    -e "PUB_CACHE=$PUB_CACHE_DIR" \
    -e "PATH=$FLUTTER_ROOT/bin:$CARGO_HOME_DIR/bin:/usr/bin:/bin" \
    -e "BUILD_NAME=$BUILD_NAME" \
    -e "BUILD_NUMBER=$BUILD_NUMBER" \
    -v "$FLUTTER_ROOT:$FLUTTER_ROOT" \
    -v "$CARGO_HOME_DIR:$CARGO_HOME_DIR" \
    -v "$RUSTUP_HOME_DIR:$RUSTUP_HOME_DIR:ro" \
    -v "$PUB_CACHE_DIR:$PUB_CACHE_DIR" \
    -v "$ROOT:$ROOT" \
    -w "$ROOT" \
    --entrypoint /usr/bin/bash \
    "$RPM_IMAGE" -euo pipefail -c '
      mkdir -p "$HOME"
      git config --global --add safe.directory "*"
      flutter pub get --no-example --enforce-lockfile
      (
        cd plugins/rhttp/rhttp
        flutter pub get
        dart run build_runner build --delete-conflicting-outputs
      )
      dart run build_runner build --delete-conflicting-outputs
      flutter build linux \
        --release \
        --no-pub \
        --build-name="$BUILD_NAME" \
        --build-number="$BUILD_NUMBER"
    '
else
  echo "Missing webkit2gtk4.1-devel and podman is not available." >&2
  exit 1
fi

PIXEZ_VERSION="$BUILD_NAME" FEDORA_VERSION="$FEDORA_VERSION" "$ROOT/linux/packaging/build_rpm.sh"
