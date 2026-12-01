#!/bin/bash

KEYCLOAK_URL="https://<old_keycloak_url>/auth"
REALM="OECD"
KC_USER=""
KC_PASSWORD=''
ACCESS_TOKEN=$(source ./get_token.sh)

curl -s -X POST "$KEYCLOAK_URL/admin/realms/$REALM/partial-export?exportClients=true&exportGroupsAndRoles=true" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" | jq . > realm.json
