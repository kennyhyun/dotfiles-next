#!/bin/sh
# Change the Komodo local admin password.
# Usage: reset_komodo_admin_password.sh [username]
#
# KOMODO_INIT_ADMIN_* only applies when the database has no users, so the
# password is changed with the km CLI inside komodo-core. No restart needed.
# The INIT_ADMIN_PASSWORD in komodo.env is replaced with a random value so
# that neither the old nor the current password stays on disk.
#
# km takes the password as an argument: it is visible in the process list
# while the command runs.

set -eu
umask 077

CORE_ENV="$HOME/.config/komodo/komodo.env"
[ -f "$CORE_ENV" ] || { echo "ERROR: $CORE_ENV not found"; exit 1; }

USERNAME="${1:-$(sed -n 's/^KOMODO_INIT_ADMIN_USERNAME=//p' "$CORE_ENV")}"
USERNAME="${USERNAME:-admin}"

if [ -t 0 ]; then
  trap 'stty echo' EXIT
  trap 'exit 1' INT TERM HUP
  stty -echo
fi
printf 'New password for %s: ' "$USERNAME"; IFS= read -r PASSWORD; echo
printf 'Repeat: '; IFS= read -r REPEAT; echo
if [ -t 0 ]; then stty echo; fi

[ "$PASSWORD" = "$REPEAT" ] || { echo "ERROR: passwords do not match"; exit 1; }
[ "${#PASSWORD}" -ge 12 ] || { echo "ERROR: use at least 12 characters"; exit 1; }

# Output is dropped so the password cannot be echoed back
podman exec komodo-core km update user "$USERNAME" password -y -- "$PASSWORD" > /dev/null 2>&1 || {
  echo "ERROR: km failed; komodo.env was not changed"; exit 1; }

if grep -q '^KOMODO_INIT_ADMIN_PASSWORD=' "$CORE_ENV"; then
  RANDOM_VALUE="$(openssl rand -hex 32)"
  NEW="$(sed "s/^KOMODO_INIT_ADMIN_PASSWORD=.*/KOMODO_INIT_ADMIN_PASSWORD=$RANDOM_VALUE/" "$CORE_ENV")"
  printf '%s\n' "$NEW" > "$CORE_ENV"
fi

echo ">>> Password changed for $USERNAME. Log in to the UI to confirm."
