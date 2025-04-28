#!/bin/bash

KEYCLOAK_URL="https://<old_keycloak_url>/auth"
REALM="OECD"
KC_USER=""
KC_PASSWORD=''
ACCESS_TOKEN=$(source ./get_token.sh)

curl -s -X GET "$KEYCLOAK_URL/admin/realms/$REALM/users" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" | jq . > users.json