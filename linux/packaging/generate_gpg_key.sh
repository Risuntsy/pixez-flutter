#!/usr/bin/env bash
# Generates an RFC 4880 RSA-4096 OpenPGP keypair for signing Fedora RPM releases.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIGNING_DIR="${PIXEZ_SIGNING_DIR:-$HOME/.local/share/pixez-signing}"
SECRET_KEY_PATH="$SIGNING_DIR/rpm-signing-secret.asc"
PUBLIC_KEY_PATH="$ROOT/linux/packaging/RPM-GPG-KEY-pixez.asc"
KEY_NAME="${PIXEZ_GPG_NAME:-PixEz Fedora Release Signing}"
KEY_EMAIL="${PIXEZ_GPG_EMAIL:-fengwangtsy@gmail.com}"
FORCE=0

if [ "${1:-}" = "--force" ]; then
  FORCE=1
elif [ "$#" -gt 0 ]; then
  echo "Usage: $0 [--force]" >&2
  exit 1
fi

if [ -e "$SECRET_KEY_PATH" ] && [ "$FORCE" -ne 1 ]; then
  echo "Signing key already exists at $SECRET_KEY_PATH (pass --force to replace)." >&2
  exit 1
fi

mkdir -p "$SIGNING_DIR"
chmod 700 "$SIGNING_DIR"

TMP_GNUPG="$(mktemp -d)"
chmod 700 "$TMP_GNUPG"
trap 'rm -rf "$TMP_GNUPG"' EXIT

cat > "$TMP_GNUPG/keygen.batch" <<EOF
Key-Type: RSA
Key-Length: 4096
Key-Usage: cert,sign
Name-Real: ${KEY_NAME}
Name-Email: ${KEY_EMAIL}
Expire-Date: 0
%no-protection
%commit
EOF

gpg --homedir "$TMP_GNUPG" --batch --rfc4880 --gen-key "$TMP_GNUPG/keygen.batch"
FPR="$(gpg --homedir "$TMP_GNUPG" --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')"
if [ -z "$FPR" ]; then
  echo "Failed to determine generated GPG key fingerprint." >&2
  exit 1
fi

umask 077
gpg --homedir "$TMP_GNUPG" --batch --rfc4880 --armor --export-secret-keys "$FPR" > "$SECRET_KEY_PATH"
chmod 600 "$SECRET_KEY_PATH"

umask 022
gpg --homedir "$TMP_GNUPG" --batch --rfc4880 --armor --export "$FPR" > "$PUBLIC_KEY_PATH"
chmod 644 "$PUBLIC_KEY_PATH"

echo "Generated PixEz RPM signing key:"
echo "  Fingerprint : $FPR"
echo "  Private key : $SECRET_KEY_PATH (keep outside Git)"
echo "  Public key  : $PUBLIC_KEY_PATH"
echo "Configure GitHub Actions secret with:"
echo "  gh secret set RPM_GPG_PRIVATE_KEY -R Risuntsy/pixez-flutter < \"$SECRET_KEY_PATH\""
