#!/bin/bash

KEYCLOAK_URL="https://<old_keycloak_url>/auth"
REALM="OECD"
KC_USER=""
KC_PASSWORD=''
ACCESS_TOKEN=$(source ./get_token.sh)

curl -s -X GET "$KEYCLOAK_URL/admin/realms/$REALM/users/$(echo "$user" | jq -r '.id')/groups" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" | jq -c '[.[] | .path]'