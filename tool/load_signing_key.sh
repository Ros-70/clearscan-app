#!/usr/bin/env bash
# Used by CI. Turns the KEY and PASSWORD secrets into a key file for Gradle.
set -euo pipefail

if [ -z "${KEY:-}" ] && [ -z "${PASSWORD:-}" ]; then
  echo "::warning::No permanent signing key is set up; using the temporary one."
  exit 0
fi
if [ -z "${KEY:-}" ] || [ -z "${PASSWORD:-}" ]; then
  echo "::error::Set both SIGNING_KEY_BASE64 and SIGNING_KEY_PASSWORD, not just one."
  exit 1
fi

file="$RUNNER_TEMP/signing.p12"
(umask 077; printf '%s' "$KEY" | tr -d '[:space:]' | base64 --decode > "$file") || {
  echo "::error::SIGNING_KEY_BASE64 isn't valid. Copy it again."; exit 1; }
export PASSWORD
if ! listing=$(keytool -list -v -storetype PKCS12 -keystore "$file" -storepass:env PASSWORD 2>/dev/null); then
  echo "::error::The key didn't open. SIGNING_KEY_PASSWORD doesn't match the key."
  exit 1
fi
alias=$(sed -n 's/^Alias name: //p' <<< "$listing" | head -1 | tr -d '\r')
{
  echo "SIGNING_KEY_FILE=$file"
  echo "SIGNING_KEY_ALIAS=$alias"
} >> "$GITHUB_ENV"
echo "Permanent signing key loaded."
