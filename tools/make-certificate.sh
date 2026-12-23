#!/bin/zsh
# Makes a free code signing certificate in the login keychain, once. With it, new builds keep their macOS permissions.
# The certificate is trusted by nothing: it only gives the app a stable identity on this Mac.
set -euo pipefail
name="G12 Driver Signing"
if security find-identity -p codesigning | grep -q "\"$name\""; then echo "Already there: $name"; exit 0; fi
dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
umask 077
cat > "$dir/c.cnf" <<C
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$name
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$dir/c.cnf" -keyout "$dir/key.pem" -out "$dir/cert.pem" 2>/dev/null
/usr/bin/openssl rand -hex 16 > "$dir/pass"
/usr/bin/openssl pkcs12 -export -inkey "$dir/key.pem" -in "$dir/cert.pem" -name "$name" -out "$dir/id.p12" -passout "file:$dir/pass"
# -x: the key cannot be exported again. -T: only codesign may use it.
security import "$dir/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$(<"$dir/pass")" -x -T /usr/bin/codesign
security find-identity -p codesigning | grep "$name"
