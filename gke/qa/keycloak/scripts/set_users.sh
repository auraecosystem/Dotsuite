#!/bin/bash

KEYCLOAK_URL="https://<new_keycloak_url>"
REALM="OECD"
KC_USER=""
KC_PASSWORD=''

LOG_FILE="users.log"
> "$LOG_FILE"

jq -c '.[]' users.json | while read -r user; do  
  USER_GROUPS=$(source ./get_user_groups.sh)
  USER=$(echo "$user" | jq --argjson groups "$USER_GROUPS" '. + {groups: $groups}')

  USER_ID=$(echo "$user" | jq -r '.id')
  EMAIL=$(echo "$user" | jq -r '.email // empty')

  ACCESS_TOKEN=$(source ./get_token.sh)
  CURL_OUTPUT=$(curl -s \
    -X POST "$KEYCLOAK_URL/admin/realms/$REALM/users" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$USER" | jq -r '.errorMessage')

  if [ -z "$CURL_OUTPUT" ]; then
    CURL_OUTPUT="Migrated successfully"
  fi
  echo "$USER_ID,$EMAIL,$CURL_OUTPUT" >> "$LOG_FILE"
done