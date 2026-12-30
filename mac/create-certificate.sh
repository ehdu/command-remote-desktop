#!/bin/bash
# Creates, once, a local certificate used only to sign Command Remote Desktop.
# Without it, macOS forgets the screen and accessibility permissions at every build.
# It lives in its own keychain, in this folder: the login keychain is not touched.
# The assinatura.* names stay as they are: renaming them would lose the certificate of existing installations.
set -euo pipefail
cd "$(dirname "$0")"
KC="$PWD/assinatura.keychain-db"
[ -f "$KC" ] && { echo "already exists"; exit 0; }
umask 077
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
openssl rand -hex 24 > assinatura.senha
P=$(cat assinatura.senha)
cat > "$T/c.cnf" <<'C'
[req]
distinguished_name=dn
x509_extensions=v3
prompt=no
[dn]
CN=Command Remote Desktop Local
[v3]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$T/k.pem" -out "$T/c.pem" -config "$T/c.cnf" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$T/k.pem" -in "$T/c.pem" -out "$T/c.p12" -passout "pass:$P"
security create-keychain -p "$P" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$P" "$KC"
security import "$T/c.p12" -k "$KC" -P "$P" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$P" "$KC" >/dev/null
echo CREATED
