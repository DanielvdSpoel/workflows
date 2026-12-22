#!/usr/bin/env bash
# Tests sign.sh with throwaway keys made here. Nothing leaves this machine and no real key is needed.
# Usage: sign.test.sh [unsigned.aab]; without a bundle it signs a small stand-in.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
script=$here/sign.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNNER_TEMP=$tmp/runner
mkdir "$RUNNER_TEMP"

bundle=$tmp/unsigned.aab
if [ $# -gt 0 ]; then
  cp "$1" "$bundle"
else
  python3 - "$bundle" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for name in ("BundleConfig.pb", "base/manifest/AndroidManifest.xml", "base/dex/classes.dex", "BUNDLE-METADATA/map/proguard.map"):
        z.writestr(name, name * 100)
PY
fi

password="throwaway \$pass'word"
keystore() { # <file> <type> <key password>
  STORE_PASS=$password KEY_PASS=$3 keytool -genkeypair -keystore "$1" -storetype "$2" -storepass:env STORE_PASS \
    -keypass:env KEY_PASS -alias upload -keyalg RSA -keysize 2048 -validity 2 -dname "CN=Throwaway" 2> /dev/null
}
# What keytool makes today (one password for both), and the old format with two.
keystore "$tmp/one.p12" PKCS12 "$password"
keystore "$tmp/two.jks" JKS "another password"

fail() { echo "FAIL ($scenario): $1"; cat "$tmp/log"; exit 1; }
sign() { # <keystore> <store password> <alias> <key password>
  rm -f "$tmp/signed.aab"
  local b64=""
  if [ -n "${STORE_B64_RAW:-}" ]; then b64=$(cat "$1"); elif [ -n "$1" ]; then b64=$(base64 -w0 "$1"); fi
  ANDROID_UPLOAD_KEYSTORE_B64=$b64 ANDROID_UPLOAD_KEYSTORE_PASSWORD=$2 ANDROID_UPLOAD_KEY_ALIAS=$3 \
    ANDROID_UPLOAD_KEY_PASSWORD=$4 "$script" "${input:-$bundle}" "$tmp/signed.aab" > "$tmp/log" 2>&1
}
clean() {
  [ -z "$(ls -A "$RUNNER_TEMP")" ] || fail "left something behind: $(ls -AR "$RUNNER_TEMP")"
  if grep -qF -e "$password" -e "another password" "$tmp/log"; then fail "shows a password"; fi
}
signs() {
  sign "$@" || fail "did not sign"
  clean
  local want
  want=$(STORE_PASS=$password keytool -list -v -keystore "$1" -storepass:env STORE_PASS -alias upload 2> /dev/null |
    sed -nE 's/^[[:space:]]*SHA256: //p')
  [ "$(tail -n 1 "$tmp/log")" = "$want" ] || fail "expected the fingerprint $want"
  jarsigner -verify "$tmp/signed.aab" > "$tmp/log"
  grep -q '^jar verified\.$' "$tmp/log" || fail "jarsigner -verify"
  python3 "$here/same_bundle.py" "$bundle" "$tmp/signed.aab" || fail "not the same bundle"
}
refuses() { # <message> <sign arguments>
  local message=$1; shift
  if sign "$@"; then fail "signed"; fi
  grep -q "$message" "$tmp/log" || fail "expected: $message"
  [ ! -e "$tmp/signed.aab" ] || fail "left a bundle behind"
  clean
}

scenario="one password"
signs "$tmp/one.p12" "$password" upload "$password"
scenario="two passwords"
signs "$tmp/two.jks" "$password" upload "another password"

scenario="already signed"
cp "$tmp/signed.aab" "$tmp/signed-before.aab"
input=$tmp/signed-before.aab refuses "already signed" "$tmp/one.p12" "$password" upload "$password"

scenario="a key is missing"
refuses "ANDROID_UPLOAD_KEYSTORE_B64 is empty" "" "$password" upload "$password"
refuses "ANDROID_UPLOAD_KEY_PASSWORD is empty" "$tmp/one.p12" "$password" upload ""
scenario="wrong password, alias or keystore"
refuses "Can't open the upload key" "$tmp/one.p12" "wrong" upload "wrong"
refuses "Can't open the upload key" "$tmp/one.p12" "$password" other "$password"
printf 'not base64!' > "$tmp/not-a-key"
refuses "Can't open the upload key" "$tmp/not-a-key" "$password" upload "$password"
STORE_B64_RAW=yes refuses "is not base64" "$tmp/not-a-key" "$password" upload "$password"
refuses "jarsigner could not sign" "$tmp/two.jks" "$password" upload "wrong"

scenario="a changed bundle is noticed"
python3 - "$bundle" "$tmp/changed.aab" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as a, zipfile.ZipFile(sys.argv[2], "w") as b:
    for i, name in enumerate(a.namelist()):
        b.writestr(name, b"other" if i == 0 else a.read(name))
PY
sign "$tmp/one.p12" "$password" upload "$password"
if python3 "$here/same_bundle.py" "$tmp/changed.aab" "$tmp/signed.aab" > "$tmp/log" 2>&1; then fail "same_bundle.py missed it"; fi

echo "sign.sh: all scenarios passed."
