#!/bin/bash
set -euo pipefail
umask 077
app="$1"
if [[ -n "${ATOLL_SIGNING_IDENTITY:-}" ]]; then
    codesign --force --sign "$ATOLL_SIGNING_IDENTITY" "$app"
    exit
fi

# A local development identity stays outside the checkout. No system trust changes.
store="$HOME/Library/Application Support/Atoll/Signing"
mkdir -p "$store"
chmod 700 "$store"
scratch=$(mktemp -d "$store/session.XXXXXX")
keychain="$scratch/Atoll.keychain-db"
cleanup() {
    if [[ -e "$keychain" ]]; then
        /usr/bin/security delete-keychain "$keychain" >/dev/null
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
identity="$store/Atoll.p12"
if [[ ! -e "$identity" ]]; then
    cat > "$scratch/cert.conf" <<'CONF'
[req]
distinguished_name = subject
prompt = no
x509_extensions = extensions
[subject]
CN = Atoll Local Development
[extensions]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
    /usr/bin/openssl req -new -x509 -sha256 -newkey rsa:3072 -nodes -days 3650 \
        -config "$scratch/cert.conf" -keyout "$scratch/key.pem" -out "$scratch/cert.pem" 2>"$scratch/key.log"
    /usr/bin/openssl pkcs12 -export -inkey "$scratch/key.pem" -in "$scratch/cert.pem" \
        -out "$scratch/Atoll.p12" -passout pass:
    ln "$scratch/Atoll.p12" "$identity"
fi

# Limit the import to an isolated, short-lived keychain used only by codesign.
/usr/bin/security create-keychain -p '' "$keychain"
/usr/bin/openssl pkcs12 -in "$identity" -passin pass: -nodes -nocerts -out "$scratch/sign.pem"
/usr/bin/openssl pkcs12 -in "$identity" -passin pass: -nokeys -out "$scratch/leaf.pem"
/usr/bin/security import "$scratch/leaf.pem" -k "$keychain" >/dev/null
/usr/bin/security import "$scratch/sign.pem" -k "$keychain" -T /usr/bin/codesign -x >/dev/null
/usr/bin/security set-key-partition-list -S apple-tool: -s -k '' "$keychain" >/dev/null
leaf=$(/usr/bin/security find-certificate -Z "$keychain" | awk '/SHA-1 hash:/ {print $3}')
[[ "$leaf" =~ ^[A-Fa-f0-9]{40}$ ]]
codesign --force --keychain "$keychain" --sign "$leaf" --timestamp=none \
    -r="designated => identifier \"app.atoll.island\" and certificate leaf = H\"$leaf\"" "$app"
codesign --verify --strict -R="identifier \"app.atoll.island\" and certificate leaf = H\"$leaf\"" "$app"
