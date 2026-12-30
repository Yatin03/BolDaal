#!/bin/zsh
# Run once: creates a self-signed "BolDaal Dev" code-signing certificate in the login keychain.
set -euo pipefail
if security find-certificate -c "BolDaal Dev" >/dev/null 2>&1; then echo "Already exists"; exit 0; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT  # the private key stays only in the keychain
pass=$(uuidgen)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=BolDaal Dev" \
    -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
/usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -out "$tmp/id.p12" -passout "pass:$pass"
security import "$tmp/id.p12" -k ~/Library/Keychains/login.keychain-db -P "$pass" -T /usr/bin/codesign
