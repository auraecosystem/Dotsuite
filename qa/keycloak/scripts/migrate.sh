#!/bin/bash

# get realm data from old kc, store in local realm.json file
./get_realm.sh

# get users from old kc (not exported in the realm),
# store in local users.json file
./get_users.sh

# set realm in new kc from local file
./set_realm.sh

# set users in new kc from local file and group requets to old kc,
# groups are not exported with user in old kc (get_user_groups.sh)
./set_users.sh