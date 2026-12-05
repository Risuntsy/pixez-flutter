#!/usr/bin/env bash
# Packages the built Linux Flutter release bundle into a signed Fedora RPM under build/linux/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" != "x86_64" ]; then
  echo "Only Linux x86_64 is supported for RPM packaging (got $HOST_ARCH)" >&2
  exit 1
fi
FLUTTER_ARCH="x64"
RPM_ARCH="x86_64"

BUNDLE_DIR="$ROOT/build/linux/$FLUTTER_ARCH/release/bundle"
PACKAGING_DIR="$ROOT/linux/packaging"
ICON_FILE="$ROOT/assets/images/icon.png"
LICENSE_FILE="$ROOT/LICENSE"

if [ ! -x "$BUNDLE_DIR/pixez" ]; then
  echo "Linux release bundle missing at $BUNDLE_DIR; build with 'flutter build linux --release' first" >&2
  exit 1
fi

VERSION_JSON="$BUNDLE_DIR/data/flutter_assets/version.json"
RAW_VERSION="${PIXEZ_VERSION:-}"
if [ -z "$RAW_VERSION" ] && [ -f "$VERSION_JSON" ]; then
  RAW_VERSION="$(sed -nE 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$VERSION_JSON" | head -n1)"
fi
if [ -z "$RAW_VERSION" ]; then
  RAW_VERSION="$(sed -nE 's/.*tagName[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$ROOT/lib/constants.dart" | head -n1)"
fi
RAW_VERSION="${RAW_VERSION#v}"
RAW_VERSION="${RAW_VERSION:-0.9.114}"

if [[ "$RAW_VERSION" == *-* ]]; then
  PIXEZ_VER="${RAW_VERSION%%-*}"
  SUFFIX="$(printf '%s' "${RAW_VERSION#*-}" | tr -c 'A-Za-z0-9.' '.' | sed -E 's/\.+/./g; s/^\.//; s/\.$//')"
  PIXEZ_REL="${PIXEZ_RELEASE:-1.${SUFFIX}}"
else
  PIXEZ_VER="$RAW_VERSION"
  PIXEZ_REL="${PIXEZ_RELEASE:-1}"
fi

HOST_FEDORA_VERSION=""
if [ -r /etc/os-release ]; then
  HOST_FEDORA_VERSION="$(. /etc/os-release && [ "${ID:-}" = "fedora" ] && printf '%s' "${VERSION_ID:-}" || true)"
fi
FEDORA_VERSION="${FEDORA_VERSION:-${HOST_FEDORA_VERSION:-45}}"
RPM_DIST="fc${FEDORA_VERSION}"
RPM_IMAGE="localhost/pixez-build:${RPM_DIST}"

ensure_podman_image() {
  if ! podman image exists "$RPM_IMAGE"; then
    local cf="$TOPDIR/Containerfile"
    cat <<EOF > "$cf"
FROM registry.fedoraproject.org/fedora:${FEDORA_VERSION}
RUN dnf install -y \
      clang lld cmake ninja-build pkgconf-pkg-config \
      gtk3-devel webkit2gtk4.1-devel \
      rpm-build rpm-sign gnupg2 patchelf \
      git curl jq tar xz unzip which findutils \
    && dnf clean all
EOF
    podman build -t "$RPM_IMAGE" -f "$cf" "$TOPDIR"
  fi
}

TOPDIR="$ROOT/build/linux/rpmbuild"
rm -rf "$TOPDIR"
mkdir -p "$TOPDIR"/{BUILD,RPMS,SOURCES,SPECS,SRPMS,BUILDROOT}
trap 'rm -rf "$TOPDIR"' EXIT

RPM_DEFINES=(
  -bb
  --target "$RPM_ARCH"
  --define "_topdir $TOPDIR"
  --define "dist .${RPM_DIST}"
  --define "_pixez_version $PIXEZ_VER"
  --define "_pixez_release $PIXEZ_REL"
  --define "_bundle_dir $BUNDLE_DIR"
  --define "_packaging_dir $PACKAGING_DIR"
  --define "_icon_file $ICON_FILE"
  --define "_license_file $LICENSE_FILE"
  "$PACKAGING_DIR/pixez.spec"
)

QA_RPATHS_VAL=$(( 0x0001 | 0x0002 | 0x0008 | 0x0010 ))

if command -v rpmbuild >/dev/null 2>&1; then
  QA_RPATHS="$QA_RPATHS_VAL" rpmbuild "${RPM_DEFINES[@]}"
elif command -v podman >/dev/null 2>&1; then
  ensure_podman_image
  podman run --rm --userns=keep-id --security-opt label=disable \
    -e "QA_RPATHS=$QA_RPATHS_VAL" \
    -v "$ROOT:$ROOT" \
    --entrypoint /usr/bin/rpmbuild \
    "$RPM_IMAGE" "${RPM_DEFINES[@]}"
else
  echo "Neither rpmbuild nor podman is available to build the RPM" >&2
  exit 1
fi

BUILT_RPM="$(find "$TOPDIR/RPMS/$RPM_ARCH" -maxdepth 1 -name 'pixez-*.rpm' | head -n1)"
if [ -z "$BUILT_RPM" ]; then
  echo "No RPM produced under $TOPDIR/RPMS/$RPM_ARCH" >&2
  exit 1
fi

VERSIONED_RPM="$ROOT/build/linux/$(basename "$BUILT_RPM")"
LATEST_RPM="$ROOT/build/linux/pixez-linux-${RPM_DIST}-${RPM_ARCH}.rpm"
cp -f "$BUILT_RPM" "$VERSIONED_RPM"
cp -f "$BUILT_RPM" "$LATEST_RPM"

KEY_STAGED="$TOPDIR/signing-key.asc"
HAS_KEY=0
if [ -n "${RPM_GPG_PRIVATE_KEY:-}" ]; then
  umask 077
  printf '%s\n' "$RPM_GPG_PRIVATE_KEY" > "$KEY_STAGED"
  HAS_KEY=1
else
  KEY_FILE="${RPM_GPG_PRIVATE_KEY_FILE:-$HOME/.local/share/pixez-signing/rpm-signing-secret.asc}"
  if [ -r "$KEY_FILE" ]; then
    umask 077
    cp "$KEY_FILE" "$KEY_STAGED"
    HAS_KEY=1
  fi
fi

if [ "$HAS_KEY" -eq 1 ]; then
  PASSPHRASE_STAGED=""
  if [ -n "${RPM_GPG_PASSPHRASE:-}" ]; then
    PASSPHRASE_STAGED="$TOPDIR/passphrase"
    umask 077
    printf '%s' "$RPM_GPG_PASSPHRASE" > "$PASSPHRASE_STAGED"
  fi

  SIGN_SCRIPT="$TOPDIR/sign_rpm.sh"
  cat > "$SIGN_SCRIPT" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
topdir="$1"
key_file="$2"
pass_file="$3"
pub_out="$4"
shift 4

gnupghome="$topdir/gnupg"
rpmdb="$topdir/rpmdb"
mkdir -p "$gnupghome" "$rpmdb"
chmod 700 "$gnupghome"

gpg --homedir "$gnupghome" --batch --import "$key_file"
fpr="$(gpg --homedir "$gnupghome" --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')"
if [ -z "$fpr" ]; then
  echo "Failed to read secret key fingerprint for RPM signing." >&2
  exit 1
fi

extra_args="--batch --rfc4880 --pinentry-mode loopback"
if [ -n "$pass_file" ]; then
  extra_args="$extra_args --passphrase-file $pass_file"
fi

for rpm_path in "$@"; do
  rpmsign --addsign \
    --define "_gpg_path $gnupghome" \
    --define "_gpg_name $fpr" \
    --define "_gpg_digest_algo sha256" \
    --define "_gpg_sign_cmd_extra_args $extra_args" \
    "$rpm_path"
done

gpg --homedir "$gnupghome" --batch --rfc4880 --armor --export "$fpr" > "$pub_out"
chmod 644 "$pub_out"

rpm --dbpath "$rpmdb" --initdb
rpm --dbpath "$rpmdb" --import "$pub_out"
for rpm_path in "$@"; do
  rpm --dbpath "$rpmdb" -Kv "$rpm_path"
done
EOF
  chmod 755 "$SIGN_SCRIPT"

  PUB_OUT="$ROOT/build/linux/RPM-GPG-KEY-pixez.asc"
  if command -v rpmsign >/dev/null 2>&1 && command -v gpg >/dev/null 2>&1; then
    "$SIGN_SCRIPT" "$TOPDIR" "$KEY_STAGED" "$PASSPHRASE_STAGED" "$PUB_OUT" "$VERSIONED_RPM" "$LATEST_RPM"
  elif command -v podman >/dev/null 2>&1; then
    ensure_podman_image
    podman run --rm --userns=keep-id --security-opt label=disable \
      -v "$ROOT:$ROOT" \
      --entrypoint /usr/bin/bash \
      "$RPM_IMAGE" "$SIGN_SCRIPT" "$TOPDIR" "$KEY_STAGED" "$PASSPHRASE_STAGED" "$PUB_OUT" "$VERSIONED_RPM" "$LATEST_RPM"
  else
    echo "Neither rpmsign nor podman is available to sign the RPM" >&2
    exit 1
  fi
  echo "Signed RPM: $VERSIONED_RPM (alias: $LATEST_RPM)"
else
  echo "Built unsigned RPM (no GPG key configured): $VERSIONED_RPM (alias: $LATEST_RPM)"
fi
