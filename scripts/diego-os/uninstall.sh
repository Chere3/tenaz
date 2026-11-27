#!/bin/bash
# Reverts scripts/diego-os/install.sh: stops and removes the LaunchAgent, the installed binary, stage
# config and push script, the pinned known_hosts file and the export log. The two keys stay unless you
# answer yes: the SSH key (also remove its public key from the server) and the card-id key (a new one
# changes every card_id Diego OS sees). A DISABLE_DIEGO_OS_EXPORT file you made is left alone.
set -euo pipefail

LABEL="com.diego.tenaz.diego-os-export"
SUPPORT="$HOME/Library/Application Support/Tenaz"
BIN_DIR="$SUPPORT/bin"
CARD_KEY="$SUPPORT/diego-os-export.key"
SSH_KEY="$HOME/.ssh/diego_os_tenaz_ed25519"
KNOWN_HOSTS="$HOME/.ssh/diego_os_known_hosts"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/Tenaz"

log() { printf '[diego-os uninstall] %s\n' "$*"; }

# yes/no on a terminal; with no terminal the answer is no (keep).
ask() {
  [[ -t 0 ]] || return 1
  local answer
  read -r -p "$1 [y/N] " answer
  [[ "$answer" == [yY] || "$answer" == [yY][eE][sS] ]]
}

if launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then log "Stopped $LABEL"; else log "$LABEL was not loaded"; fi
rm -f "$PLIST"
rm -f "$BIN_DIR/tenaz-export" "$BIN_DIR/stages.json" "$BIN_DIR/diego-os-push.sh"
rmdir "$BIN_DIR" 2>/dev/null || true
rm -f "$KNOWN_HOSTS"
rm -f "$LOG_DIR/diego-os-export.log"
rmdir "$LOG_DIR" 2>/dev/null || true
log "Removed the agent, the installed files, $KNOWN_HOSTS and the export log"

if [[ -e "$SSH_KEY" || -e "$SSH_KEY.pub" ]]; then
  if ask "Delete the SSH key $SSH_KEY and its .pub?"; then
    rm -f "$SSH_KEY" "$SSH_KEY.pub"
    log "Deleted the SSH key; also remove its public key from the server"
  else
    log "Kept the SSH key $SSH_KEY"
  fi
fi
if [[ -e "$CARD_KEY" ]]; then
  if ask "Delete the card-id key $CARD_KEY? A new key changes every card_id Diego OS sees."; then
    rm -f "$CARD_KEY"
    log "Deleted the card-id key"
  else
    log "Kept the card-id key $CARD_KEY"
  fi
fi
if [[ -e "$SUPPORT/DISABLE_DIEGO_OS_EXPORT" ]]; then log "Left your DISABLE_DIEGO_OS_EXPORT file in place"; fi
