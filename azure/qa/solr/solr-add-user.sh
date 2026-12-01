#!/usr/bin/env bash
set -e

# --- Configuration ---
# The Solr host of ../ingress.yaml, the same name as on GKE: it reaches this cluster once its DNS record
# points at the qa ingress IP (Azure README, step 3.2).
SOLR_URL="https://solr-qa.siscc.org/solr"

# --- Prompt for Credentials on Execution ---
read -p "Enter Solr Admin Username: " ADMIN_USER
read -s -p "Enter Solr Admin Password: " ADMIN_PASS
echo "" # Just a blank line for terminal spacing
read -p "Enter Username of the Analyst to Create/Update: " TARGET_USER
read -s -p "Enter Password for this Analyst: " TARGET_PASS
echo ""

echo "----------------------------------------"
echo "Connecting to Solr..."

# 1. Create the user or update their password
curl -u "${ADMIN_USER}:${ADMIN_PASS}" \
  -H 'Content-type:application/json' \
  -X POST \
  -d "{\"set-user\": {\"${TARGET_USER}\": \"${TARGET_PASS}\"}}" \
  "${SOLR_URL}/admin/authentication"

echo "✓ Password set successfully."

# 2. Bind them to the restricted 'analyst' role
curl -u "${ADMIN_USER}:${ADMIN_PASS}" \
  -H 'Content-type:application/json' \
  -X POST \
  -d "{\"set-user-role\": {\"${TARGET_USER}\": [\"analyst\"]}}" \
  "${SOLR_URL}/admin/authorization"

echo "✓ Role 'analyst' assigned successfully to ${TARGET_USER}."
echo "Done!"