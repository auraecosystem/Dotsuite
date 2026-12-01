#!/usr/bin/env bash
# POSIX-sh compatible: works with `bash script`, `sh script`, or `./script`.
set -eu

# ============================================================
#  SOLR SECURITY BOOTSTRAP  (idempotent / reproducible)
# ------------------------------------------------------------
#  Run AFTER the SolrCloud is deployed and its pod is running.
#  Re-runnable at any time: it recreates the secrets and
#  reloads security.json into ZooKeeper.
#
#  Usage:
#     ./bootstrap-solr-security.sh            # prompts for the password
#     ADMIN_PASS='xxxxx' ./bootstrap-solr-security.sh   # non-interactive
# ============================================================

# --- Configuration ---
NAMESPACE="qa"
BOOTSTRAP_SECRET="solr-security-bootstrap"          # operator: bootstrapSecurityJson (holds security.json)
AUTH_SECRET="solr-auth"                             # operator: basicAuthSecret (admin username/password)
SOLR_POD_LABEL="solr-cloud=solr-cloud,technology=solr-cloud"
SALT="staticsalt123"
SECURITY_FILE="$(mktemp)"
EXISTING_FILE="$(mktemp)"
trap 'rm -f "$SECURITY_FILE" "$EXISTING_FILE"' EXIT

echo "===================================================="
echo "   SOLR SECURITY BOOTSTRAP  (namespace: $NAMESPACE)"
echo "===================================================="

# --- 1. Admin password (env var for CI, otherwise prompt without echo) ---
if [ -z "${ADMIN_PASS:-}" ]; then
  printf 'Enter admin password for Solr: ' >&2
  stty -echo 2>/dev/null || true
  read -r ADMIN_PASS
  stty echo 2>/dev/null || true
  printf '\n' >&2
fi
if [ -z "$ADMIN_PASS" ]; then
  echo "Error: password cannot be empty." >&2
  exit 1
fi

# --- 2. Generate Solr's double-SHA256 credential string ---
HASH=$(printf '%s' "${SALT}${ADMIN_PASS}" | openssl dgst -binary -sha256 | openssl dgst -binary -sha256 | openssl base64)
B64_SALT=$(printf '%s' "$SALT" | openssl base64)
[ -n "$HASH" ] || { echo "Error: failed to hash password (openssl)." >&2; exit 1; }
CRED="${HASH} ${B64_SALT}"

# --- 3. Build security.json ---
#  blockUnknown=false because the operator's `probesRequireAuth` header is NOT
#  applied by this operator version, and the GKE LB health check also can't send
#  credentials. So the two read-only probe/health paths are made public (role:null);
#  the catch-all "all" -> admin rule keeps EVERYTHING else (delete, admin UI,
#  collections, config...) locked behind authentication.
cat > "$SECURITY_FILE" <<EOF
{
  "authentication": {
    "blockUnknown": false,
    "class": "solr.BasicAuthPlugin",
    "credentials": { "admin": "${CRED}" }
  },
  "authorization": {
    "class": "solr.RuleBasedAuthorizationPlugin",
    "permissions": [
      { "name": "probe-system", "collection": null, "path": "/admin/info/system", "role": null },
      { "name": "probe-health", "collection": null, "path": "/admin/info/health", "role": null },
      { "name": "read", "role": null },
      { "path": "/admin/ui", "role": ["analyst", "admin"] },
      { "name": "core-admin-read", "role": ["analyst", "admin"] },
      { "name": "collection-admin-read", "role": ["analyst", "admin"] },
      { "path": "/analysis/field", "role": ["analyst", "admin"] },
      { "path": "/analysis/document", "role": ["analyst", "admin"] },
      { "name": "security-read", "role": "admin" },
      { "name": "security-edit", "role": "admin" },
      { "name": "all", "role": "admin" }
    ],
    "user-role": { "admin": "admin" }
  }
}
EOF

# --- 4. Create / replace both secrets (same password on both sides) ---
echo "Creating secret '$BOOTSTRAP_SECRET' (security.json)..."
kubectl -n "$NAMESPACE" delete secret "$BOOTSTRAP_SECRET" --ignore-not-found
kubectl -n "$NAMESPACE" create secret generic "$BOOTSTRAP_SECRET" \
  --from-file=security.json="$SECURITY_FILE"

echo "Creating secret '$AUTH_SECRET' (admin credentials)..."
kubectl -n "$NAMESPACE" delete secret "$AUTH_SECRET" --ignore-not-found
kubectl -n "$NAMESPACE" create secret generic "$AUTH_SECRET" \
  --type=kubernetes.io/basic-auth \
  --from-literal=username=admin \
  --from-literal=password="$ADMIN_PASS"

# --- 5. Load security.json into ZooKeeper ---
#  The operator only bootstraps /security.json when it is ABSENT, so we load it
#  directly to guarantee the real config is applied (overwrites any empty "{}").
POD=$(kubectl -n "$NAMESPACE" get pod -l "$SOLR_POD_LABEL" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
if [ -z "$POD" ]; then
  echo "Error: no Solr pod found (label $SOLR_POD_LABEL). Deploy the SolrCloud first." >&2
  exit 1
fi

# --- 5b. Merge existing users into new security.json ---
#  Preserve credentials and user-role mappings added via the API or UI,
#  so re-running the bootstrap does not wipe analyst accounts.
if kubectl -n "$NAMESPACE" exec "$POD" -- \
     sh -c 'solr zk cp zk:/security.json file:/tmp/existing-security.json -z "$ZK_HOST" 2>/dev/null' &&
   kubectl cp "$NAMESPACE/$POD:/tmp/existing-security.json" "$EXISTING_FILE" 2>/dev/null; then
  if command -v jq >/dev/null 2>&1; then
    if jq empty "$EXISTING_FILE" 2>/dev/null; then
      jq -s '
        .[0] as $new | .[1] as $old |
        $new |
        .authentication.credentials = (($old.authentication.credentials // {}) * $new.authentication.credentials) |
        .authorization["user-role"] = (($old.authorization["user-role"] // {}) * $new.authorization["user-role"])
      ' "$SECURITY_FILE" "$EXISTING_FILE" > "${SECURITY_FILE}.tmp" && mv "${SECURITY_FILE}.tmp" "$SECURITY_FILE"
      echo "  (merged with existing users from ZooKeeper)"
    else
      echo "  WARNING: existing security.json from ZooKeeper is not valid JSON — skipping merge." >&2
      echo "  Existing users (if any) will be overwritten." >&2
    fi
  else
    echo "  WARNING: jq not found — existing users will be overwritten." >&2
    echo "  Install jq to preserve users when re-running the bootstrap." >&2
  fi
fi

echo "Loading security.json into ZooKeeper via pod $POD ..."
loaded=false
i=1
while [ "$i" -le 12 ]; do
  if kubectl -n "$NAMESPACE" exec -i "$POD" -- \
       sh -c 'cat > /tmp/security.json && solr zk cp file:/tmp/security.json zk:/security.json -z "$ZK_HOST" 2>/dev/null' < "$SECURITY_FILE"; then
    loaded=true
    break
  fi
  echo "  pod not exec-ready (likely restarting), retrying in 10s... ($i/12)"
  sleep 10
  i=$((i + 1))
done
if [ "$loaded" != true ]; then
  echo "Error: could not load security.json into ZooKeeper after several attempts." >&2
  exit 1
fi

echo "----------------------------------------------------"
echo "Done."
echo "  - secret/$BOOTSTRAP_SECRET and secret/$AUTH_SECRET created"
echo "  - security.json loaded into ZooKeeper (auth active, Solr reloads live)"
echo "  - public (no-auth): /admin/info/system, /admin/info/health"
echo "  - everything else requires the 'admin' (or 'analyst') role"
echo "===================================================="
