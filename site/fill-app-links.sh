#!/usr/bin/env bash
# Fills the placeholders in the invite page and the app-link association files
# before site/ is published (run by .github/workflows/site-deploy.yml).
#
#   APPLE_TEAM_ID              secret: 10-character Apple team ID (iOS universal links)
#   ANDROID_KEYSTORE_BASE64    secret: upload key, its SHA-256 goes in assetlinks.json
#   ANDROID_KEYSTORE_PASSWORD  secret
#   PLAY_SIGNING_SHA256        var, optional: Google Play app signing key SHA-256
#                              (Play Console > App integrity > App signing),
#                              comma separated if several
#   SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY  vars: the join page shows the group name
#   APP_STORE_URL              var, optional: App Store listing link
set -euo pipefail
cd "$(dirname "$0")"

if [ -z "${APPLE_TEAM_ID:-}" ]; then
  echo "::warning::APPLE_TEAM_ID is not set, so iPhones won't open invite links in the app"
fi

prints=()
if [ -n "${ANDROID_KEYSTORE_BASE64:-}" ]; then
  jks="$(mktemp)"
  echo "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$jks"
  upload=$(keytool -list -v -keystore "$jks" -storepass "$ANDROID_KEYSTORE_PASSWORD" -alias upload \
    | sed -n 's/^[[:space:]]*SHA256: //p' | head -1)
  rm -f "$jks"
  if [ -n "$upload" ]; then prints+=("$upload"); fi
fi
IFS=',' read -ra extra <<< "${PLAY_SIGNING_SHA256:-}"
for p in "${extra[@]}"; do
  p=$(echo "$p" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')
  if [ -n "$p" ]; then prints+=("$p"); fi
done
if [ ${#prints[@]} -eq 0 ]; then
  echo "::warning::No Android signing fingerprints, so Android won't open invite links in the app"
  ANDROID_SHA256_LIST='[]'
else
  ANDROID_SHA256_LIST=$(printf '%s\n' "${prints[@]}" | jq -R . | jq -sc .)
fi
echo "Android fingerprints: $ANDROID_SHA256_LIST"
export ANDROID_SHA256_LIST

python3 - <<'PY'
import os, pathlib
subs = {
    "__APPLE_TEAM_ID__": os.environ.get("APPLE_TEAM_ID", ""),
    "__ANDROID_SHA256_LIST__": os.environ["ANDROID_SHA256_LIST"],
    "__SUPABASE_URL__": os.environ.get("SUPABASE_URL", ""),
    "__SUPABASE_PUBLISHABLE_KEY__": os.environ.get("SUPABASE_PUBLISHABLE_KEY", ""),
    "__APP_STORE_URL__": os.environ.get("APP_STORE_URL", ""),
}
for f in ["join.html", ".well-known/apple-app-site-association", ".well-known/assetlinks.json"]:
    p = pathlib.Path(f)
    text = p.read_text()
    for k, v in subs.items():
        text = text.replace(k, v)
    p.write_text(text)
PY

jq . .well-known/apple-app-site-association .well-known/assetlinks.json > /dev/null
rm -f "$0" # nothing to publish
