#!/usr/bin/env bash
# Compute the OIDC JWKS from the kind cluster's SA signing public key, write
# it (and a hand-rolled discovery doc) into the nginx volume so LocalStack STS
# can verify SA tokens.
#
# We don't use the kube-apiserver's /openid/v1/jwks endpoint because it's only
# served when --service-account-issuer is HTTPS. Reading sa.pub directly works
# regardless.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HTML_DIR="${ROOT}/nginx/html"
ISSUER="${ISSUER_URL:-http://oidc.irsa.local/}"
CLUSTER="${CLUSTER:-irsa-local}"

mkdir -p "${HTML_DIR}"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT

echo "reading sa.pub from ${CLUSTER}-control-plane..."
docker exec "${CLUSTER}-control-plane" cat /etc/kubernetes/pki/sa.pub > "${TMP}/sa.pub"

# kid = base64url(SHA256(PKIX-DER public key)) — matches what kube-apiserver uses
KID=$(openssl rsa -in "${TMP}/sa.pub" -pubin -outform DER 2>/dev/null \
        | openssl dgst -sha256 -binary | base64 | tr '+/' '-_' | tr -d '=\n')

# n = base64url(modulus bytes). For a 2048-bit key the modulus is always 256
# bytes with high bit set, so any leading "00" from openssl is ASN.1 sign
# padding and should be dropped.
MOD_HEX=$(openssl rsa -in "${TMP}/sa.pub" -pubin -modulus -noout 2>/dev/null | sed 's/Modulus=//')
while [ "${MOD_HEX:0:2}" = "00" ]; do MOD_HEX="${MOD_HEX:2}"; done
N=$(printf '%s' "${MOD_HEX}" | xxd -r -p | base64 | tr '+/' '-_' | tr -d '=\n')

# e = AQAB (65537), the standard RSA public exponent
E="AQAB"

cat > "${HTML_DIR}/keys.json" <<EOF
{
  "keys": [
    {
      "use": "sig",
      "kty": "RSA",
      "kid": "${KID}",
      "alg": "RS256",
      "n": "${N}",
      "e": "${E}"
    }
  ]
}
EOF

cat > "${HTML_DIR}/openid-configuration.json" <<EOF
{
  "issuer": "${ISSUER}",
  "jwks_uri": "${ISSUER}keys.json",
  "response_types_supported": ["id_token"],
  "subject_types_supported": ["public"],
  "id_token_signing_alg_values_supported": ["RS256"],
  "claims_supported": ["sub", "iss", "aud", "exp", "iat"]
}
EOF

docker exec oidc nginx -s reload

echo "discovery: ${ISSUER}.well-known/openid-configuration"
echo "jwks:      ${ISSUER}keys.json"
echo "kid:       ${KID}"
