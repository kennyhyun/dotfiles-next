#!/bin/sh

# install auditd (Linux audit daemon) with watch rules for long-lived keys
# debian/ubuntu (apt) and rhel family (dnf)
# Usage: install_auditd.sh [--uninstall]
#
# Records who (account, program) read or changed the watched paths. It only
# records; nothing sends alerts. Look at the events with:
#     sudo ausearch -k komodo_env -i
#     sudo ausearch -k ssh_keys -i
#
# Only paths that exist now get a rule: run this again after installing Komodo
# or gitlab-runner. Requires sudo. Idempotent (the rules file is rewritten).
#
# Not covered: reading container env vars (podman inspect), podman socket
# connections, and anything done by someone who already has root.

set -e

RULES_FILE="/etc/audit/rules.d/dotfiles-keys.rules"

[ "$(uname -s)" = "Linux" ] || { echo "auditd is Linux only; nothing to do."; exit 0; }

case "${1:-}" in
  "") ;;
  --uninstall)
    # Removes our rules only; the package stays.
    sudo rm -f "$RULES_FILE"
    sudo augenrules --load
    echo "Removed $RULES_FILE (auditd itself is still installed)."
    exit 0 ;;
  *) echo "Usage: $(basename "$0") [--uninstall]"; exit 1 ;;
esac

if [ -x /usr/sbin/auditctl ] || command -v auditctl >/dev/null 2>&1; then
  echo "auditd already installed."
elif command -v apt-get >/dev/null 2>&1; then
  echo "Installing auditd"
  sudo apt-get update
  sudo apt-get install -y auditd
else
  echo "Installing audit"
  sudo dnf install -y audit
fi

# Watch the keys of the user running this, also when started through sudo
USER_HOME="$HOME"
if [ -n "${SUDO_USER:-}" ]; then
  USER_HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
fi

# On a fresh machine the SSH keys are created after the package step
[ -d "$USER_HOME/.ssh" ] || { mkdir -m 700 "$USER_HOME/.ssh"; }

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
echo "# Written by dotfiles install_auditd.sh; edits are overwritten." > "$TMP"

watch() { # <path> <key>
  if sudo test -e "$1"; then
    printf -- '-w %s -p rwa -k %s\n' "$1" "$2" >> "$TMP"
  else
    echo "  skip (not found): $1"
  fi
}
watch "$USER_HOME/.config/komodo" komodo_env
watch "$USER_HOME/.ssh" ssh_keys
watch /etc/gitlab-runner/config.toml runner_token
watch /etc/sudoers sudoers
watch /etc/sudoers.d sudoers

sudo install -m 640 "$TMP" "$RULES_FILE"
sudo systemctl enable --now auditd
sudo augenrules --load

echo "auditd is recording (no alerts). Rules: $RULES_FILE"
echo "Log size limits: max_log_file / num_logs in /etc/audit/auditd.conf"
