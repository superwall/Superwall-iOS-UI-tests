#!/bin/bash
#
# Records the products test mode shows (`/v1/products`) into `Fixtures/`.
#
# The app runs against the dev backend, whose subscriptions API doesn't know
# the test apps' API keys, so `TEST_RUNNER_SWK_FIXTURES=record` can't record
# this request: it would save the "invalid API key" answer. The production
# subscriptions API knows the same keys, so this asks it instead and saves the
# answer where the app looks for the dev one.
#
# Usage:
#   scripts/record-test-mode-products.sh [API key...]
#
# Without arguments it records the default UI test API key
# (`Constants.defaultAPIKey`). Run it again after changing the app's products
# or entitlements on the dashboard.

set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$#" -eq 0 ]; then
  set -- "$(grep -A1 'static let defaultAPIKey' "UI Tests/Helpers/Constants.swift" | grep -oE 'pk_[0-9a-f]+' | head -1)"
fi

path="/subscriptions-api/public/v1/products"
live_host="subscriptions-api.superwall.com"
recorded_host="subscriptions-api.superwall.dev"

for api_key in "$@"; do
  body=$(mktemp)
  content_type=$(curl --silent --show-error --fail --max-time 30 \
    --header "Authorization: Bearer $api_key" \
    --output "$body" --write-out '%{content_type}' \
    "https://$live_host$path")

  python3 - "$api_key" "$body" "$content_type" "Fixtures/$recorded_host$path" <<'PY'
import base64, gzip, hashlib, json, os, sys

api_key, body_path, content_type, target_prefix = sys.argv[1:5]
body = open(body_path, "rb").read()
count = len(json.loads(body)["data"])

# Same file name as `Fixtures.relativePath(for:method:apiKey:)` gives the
# app's request: the method, the (empty) query and the Authorization header.
digest = hashlib.sha256(f"GET||Bearer {api_key}".encode()).hexdigest()[:12]
target = f"{target_prefix}~get-{digest}.json.gz"
recording = {
    "body": base64.b64encode(body).decode(),
    "contentType": content_type,
    "status": 200,
}
os.makedirs(os.path.dirname(target), exist_ok=True)
with open(target, "wb") as file:
    # A fixed timestamp, so recording the same answer twice gives the same file.
    with gzip.GzipFile(fileobj=file, mode="wb", mtime=0) as compressed:
        compressed.write(json.dumps(recording, indent=2, sort_keys=True).encode())
print(f"Recorded {count} products for {api_key[:10]}... at {target}")
PY
  rm -f "$body"
done
