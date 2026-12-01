#!/bin/bash

KEYCLOAK_URL="https://<new_keycloak_url>"
REALM="OECD"
KC_USER=""
KC_PASSWORD=''
ACCESS_TOKEN=$(source ./get_token.sh)

curl -s -X POST "$KEYCLOAK_URL/admin/realms" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d @realm.json