#!/bin/sh
# Creates a self-signed code signing identity in the login keychain and records its
# name in .codesign-identity, which the Makefile reads. An app signed with a stable
# identity keeps the same designated requirement across builds, so the keychain
# grants it access to Marge's items once instead of once per build.
#
# Usage: Scripts/make-signing-cert.sh ["Identity Name"]
set -eu

name="${1:-Marge Dev}"
keychain="$HOME/Library/Keychains/login.keychain-db"
openssl=/usr/bin/openssl

if security find-identity -v -p codesigning | grep -q "\"$name\""; then
    echo "Identity \"$name\" already exists."
else
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    "$openssl" req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
        -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -subj "/CN=$name" \
        -addext "keyUsage=critical,digitalSignature" \
        -addext "extendedKeyUsage=critical,codeSigning" \
        -addext "basicConstraints=critical,CA:false" >/dev/null 2>&1
    pass=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
    "$openssl" pkcs12 -export -name "$name" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
        -out "$tmp/identity.p12" -passout "pass:$pass"
    # codesign may use the key without a prompt. The first use still asks once on
    # recent macOS; choose Always Allow.
    security import "$tmp/identity.p12" -k "$keychain" -P "$pass" \
        -T /usr/bin/codesign -T /usr/bin/security >/dev/null
    echo "Created identity \"$name\" in the login keychain."
    # Trust it for code signing. This may ask for your password; the identity works
    # for local builds without it, so a refusal only skips the trust setting.
    security add-trusted-cert -p codeSign -k "$keychain" "$tmp/cert.pem" 2>/dev/null \
        || echo "Trust setting skipped. The identity still signs local builds."
fi

printf '%s\n' "$name" > .codesign-identity
echo "make app and make install now sign with \"$name\" (from .codesign-identity)."
