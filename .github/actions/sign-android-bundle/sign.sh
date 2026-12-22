#!/usr/bin/env bash
# Signs an app bundle with the upload key and checks the result. The keystore and its password come from the environment
# (OpenBao keys of the same name): ANDROID_UPLOAD_KEYSTORE_B64 and ANDROID_UPLOAD_KEYSTORE_PASSWORD. There is no separate
# key password: a PKCS12 keystore, which is what keytool makes, has only one. The password is never an argument, and the
# keystore is on disk only in a temporary folder that goes away with this script, also when it fails.
# Usage: sign.sh <unsigned.aab> <signed.aab> <key alias>. The last line is the certificate's SHA-256 fingerprint (public).
set -euo pipefail
umask 077

in=$1
out=$2
alias=$3

fail() { echo "::error::$1" >&2; rm -f "$out"; exit 1; }

for name in ANDROID_UPLOAD_KEYSTORE_B64 ANDROID_UPLOAD_KEYSTORE_PASSWORD; do
  [ -n "${!name:-}" ] || fail "$name is empty."
done

dir=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sign.XXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' HUP INT TERM
# English output: the checks below read it.
tool() { local name=$1; shift; "$name" -J-Duser.language=en -J-Duser.country=US "$@"; }
fingerprint() { sed -nE 's/^[[:space:]]*SHA-?256: ([0-9A-F:]{95})$/\1/p' | head -n 1; }

# jarsigner would add a second signature to a signed bundle.
[ -f "$in" ] || fail "There is no $in."
tool keytool -printcert -jarfile "$in" > "$dir/signers" 2>&1 || true
if grep -q '^Signer #' "$dir/signers"; then fail "$in is already signed."; fi

keystore=$dir/upload.keystore
# printf is part of bash, so the value is in no process list.
printf '%s' "$ANDROID_UPLOAD_KEYSTORE_B64" | base64 --decode 2> /dev/null > "$keystore" || fail "ANDROID_UPLOAD_KEYSTORE_B64 is not base64."
key=$(tool keytool -list -v -keystore "$keystore" -storepass:env ANDROID_UPLOAD_KEYSTORE_PASSWORD \
  -alias "$alias" 2> /dev/null | fingerprint) || true
[ -n "$key" ] || fail "Can't open the upload key: wrong keystore, keystore password or alias."

# No input: with an old JKS keystore whose key has another password, jarsigner would ask for it.
tool jarsigner -keystore "$keystore" -storepass:env ANDROID_UPLOAD_KEYSTORE_PASSWORD \
  -digestalg SHA-256 -sigalg SHA256withRSA -signedjar "$out" "$in" "$alias" > "$dir/log" 2>&1 < /dev/null \
  || fail "jarsigner could not sign the bundle: $(grep -m 1 '^jarsigner' "$dir/log" || echo 'no reason given')"

# -verify also exits 0 for an unsigned file, so its answer has to be read.
tool jarsigner -verify "$out" > "$dir/verify" 2>&1 || fail "The signature is not valid."
grep -q '^jar verified\.$' "$dir/verify" || fail "The signature is not valid."
signer=$(tool keytool -printcert -jarfile "$out" | fingerprint)
[ "$signer" = "$key" ] || fail "The bundle is signed with another key than the upload key."

echo "Signed and verified. SHA-256 fingerprint of the certificate:"
echo "$signer"
