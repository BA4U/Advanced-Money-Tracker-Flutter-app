#!/usr/bin/env bash
# Restore the encrypted Android signing material on macOS / Linux.
set -euo pipefail

FORCE=0
for arg in "$@"; do
    case "$arg" in
        --force|-f) FORCE=1 ;;
        -h|--help) echo "usage: $0 [--force]"; exit 0 ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"

JKS_TARGET="$REPO/flutter_app/android/app/upload-keystore.jks"
PROPS_TARGET="$REPO/flutter_app/android/key.properties"

command -v openssl >/dev/null 2>&1 || {
    echo "openssl not found. On macOS it is preinstalled; on Debian/Ubuntu run: sudo apt install openssl" >&2
    exit 1
}

for target in "$JKS_TARGET" "$PROPS_TARGET"; do
    if [ -e "$target" ] && [ "$FORCE" -ne 1 ]; then
        echo "$target already exists. Re-run with --force to overwrite it." >&2
        exit 1
    fi
done

if [ -n "${KS_PASS:-}" ]; then
    PASS="$KS_PASS"
else
    printf 'Keystore passphrase: '
    read -rs PASS
    printf '\n'
fi

[ -n "$PASS" ] || { echo "No passphrase supplied." >&2; exit 1; }

export KS_PASS="$PASS"

mkdir -p "$(dirname "$JKS_TARGET")"

openssl enc -d -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 \
    -in "$HERE/upload-keystore.jks.enc" -out "$JKS_TARGET" -pass env:KS_PASS \
    || { echo "Failed to decrypt upload-keystore.jks.enc (wrong passphrase?)" >&2; rm -f "$JKS_TARGET"; exit 1; }

openssl enc -d -aes-256-cbc -pbkdf2 -iter 300000 -md sha256 \
    -in "$HERE/key.properties.enc" -out "$PROPS_TARGET" -pass env:KS_PASS \
    || { echo "Failed to decrypt key.properties.enc (wrong passphrase?)" >&2; rm -f "$PROPS_TARGET"; exit 1; }

unset KS_PASS

# ---- sanity check 1: recognised keystore container format ----
# JKS starts with FE ED FE ED. PKCS12 is DER and starts with 0x30 (SEQUENCE).
MAGIC=$(od -An -tx1 -N4 "$JKS_TARGET" | tr -d ' \n')
case "$MAGIC" in
    feedfeed*) FORMAT="JKS" ;;
    30*)       FORMAT="PKCS12" ;;
    *) echo "Decrypted keystore is neither JKS nor PKCS12 (magic: $MAGIC). Restore aborted." >&2; exit 1 ;;
esac

# ---- sanity check 2: open it with the store password ----
STORE_PASS=$(sed -n 's/^[[:space:]]*storePassword[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$PROPS_TARGET" | head -n1)
ALIAS=$(sed -n 's/^[[:space:]]*keyAlias[[:space:]]*=[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' "$PROPS_TARGET" | head -n1)

VERIFIED=0
if command -v keytool >/dev/null 2>&1 && [ -n "$STORE_PASS" ]; then
    if LISTING=$(keytool -list -keystore "$JKS_TARGET" -storepass "$STORE_PASS" 2>&1); then
        VERIFIED=1
        if [ -n "$ALIAS" ] && ! printf '%s' "$LISTING" | grep -qF "$ALIAS"; then
            echo "WARNING: keystore opened fine, but alias '$ALIAS' was not found in it." >&2
        fi
    else
        echo "Restored the files, but keytool could not open the keystore with the password in key.properties:" >&2
        printf '%s\n' "$LISTING" >&2
        exit 1
    fi
else
    echo "WARNING: keytool not found, so the keystore could not be opened for verification. Only the file format was checked." >&2
fi

echo
echo "Restored:"
echo "  $JKS_TARGET  ($FORMAT, $(wc -c < "$JKS_TARGET" | tr -d ' ') bytes)"
echo "  $PROPS_TARGET"
if [ "$VERIFIED" -eq 1 ]; then
    echo
    echo "Verified: keytool opened the keystore with the store password."
fi
echo
echo "Both paths are gitignored, so the working tree stays clean."
echo "You can now run: flutter build appbundle --release"
