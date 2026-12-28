#!/bin/sh
# Rotate the passkey shared by Komodo Core and Periphery.
# Usage: rotate_komodo_passkey.sh
#
# Rewrites KOMODO_PASSKEY (komodo.env) and PERIPHERY_PASSKEYS
# (komodo-periphery.env), then restarts the komodo user service.
# The whole compose stack restarts, Traefik included.
# The new key is never printed.

set -eu
umask 077

KOMODO_DIR="$HOME/.config/komodo"
CORE_ENV="$KOMODO_DIR/komodo.env"
PERIPHERY_ENV="$KOMODO_DIR/komodo-periphery.env"
SERVICE_NAME="komodo"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"

for cmd in openssl systemctl; do
  command -v "$cmd" > /dev/null 2>&1 || { echo "ERROR: $cmd is not installed"; exit 1; }
done

# Check both files before touching either one
grep -q '^KOMODO_PASSKEY=' "$CORE_ENV" || { echo "ERROR: no KOMODO_PASSKEY in $CORE_ENV"; exit 1; }
grep -q '^PERIPHERY_PASSKEYS=' "$PERIPHERY_ENV" || { echo "ERROR: no PERIPHERY_PASSKEYS in $PERIPHERY_ENV"; exit 1; }

BACKUP_DIR="$(mktemp -d "$KOMODO_DIR/.rotate.XXXXXX")"
cp -p "$CORE_ENV" "$BACKUP_DIR/core"
cp -p "$PERIPHERY_ENV" "$BACKUP_DIR/periphery"

DONE=false
CHANGED=false
cleanup() {
  status=$?
  if ! $DONE && $CHANGED; then
    echo ">>> Failed — restoring the previous passkey..."
    cat "$BACKUP_DIR/core" > "$CORE_ENV"
    cat "$BACKUP_DIR/periphery" > "$PERIPHERY_ENV"
    systemctl --user restart "$SERVICE_NAME" || echo "ERROR: restart failed, check: journalctl --user -u $SERVICE_NAME"
  fi
  rm -rf "$BACKUP_DIR"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

NEW_KEY="$(openssl rand -hex 32)"
CHANGED=true

# Written through a heredoc and redirect: keeps file mode, key stays out of `ps`
replace() { # <variable> <source> <target>
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      "$1="*) printf '%s=%s\n' "$1" "$NEW_KEY" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$2" > "$3"
}
replace KOMODO_PASSKEY "$BACKUP_DIR/core" "$CORE_ENV"
replace PERIPHERY_PASSKEYS "$BACKUP_DIR/periphery" "$PERIPHERY_ENV"

echo ">>> Restarting $SERVICE_NAME..."
systemctl --user restart "$SERVICE_NAME"
DONE=true

echo ">>> Passkey rotated."
echo "    Check that the server shows OK in the Komodo UI."
