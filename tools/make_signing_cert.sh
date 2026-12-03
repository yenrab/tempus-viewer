#!/bin/sh
# Makes a self-signed code-signing identity in the login Keychain, once per machine (development only).
#
# Why: an ad hoc signature changes with every build, so macOS treats each rebuilt viewer as a new app and asks again
# for the network keys it keeps in the Keychain. A signature from a fixed certificate gives every build the same
# designated requirement, so "Always Allow" lasts across rebuilds. viewer/build.sh signs with this identity when it
# exists and falls back to ad hoc otherwise. A shipped viewer is signed with a real Developer ID instead (OI-12).
#
#     tools/make_signing_cert.sh            # makes the identity if it is missing
#
# To remove it: Keychain Access > login > My Certificates > "TEMPUS Viewer Development" > Delete.
set -eu
NAME="${VIEWER_SIGN_IDENTITY:-TEMPUS Viewer Development}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" > /dev/null 2>&1; then
    echo "the identity \"$NAME\" is already in the login Keychain"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2> /dev/null
# The Keychain reads only the older PKCS#12 algorithms.
pw=$(openssl rand -hex 16)
openssl pkcs12 -export -legacy -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$NAME" \
    -passout "pass:$pw" -out "$tmp/id.p12" 2> /dev/null \
  || openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$NAME" \
       -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$pw" -out "$tmp/id.p12"
# -T: codesign may use the private key without asking each time.
security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$pw" -T /usr/bin/codesign > /dev/null
echo "made the identity \"$NAME\" in the login Keychain"
