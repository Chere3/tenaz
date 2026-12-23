#!/bin/bash
# Installs the hourly, read-only Tenaz export to Diego OS (docs/diego-os-export.md; DECISIONS.md, the
# opt-in exception to rule 5). Nothing runs until this script has been run. Re-running it updates the
# binary and the agent and keeps both keys.
#   1. builds tenaz-export (release) and copies it, stages.json and push.sh to
#      ~/Library/Application Support/Tenaz/bin/ (so the agent never depends on this checkout);
#   2. creates the card-id key (32 random bytes, 0600) if it is missing;
#   3. creates ~/.ssh/diego_os_tenaz_ed25519 if it is missing (ed25519, no passphrase because it runs
#      unattended, 0600) and prints only its public key;
#   4. writes ~/.ssh/diego_os_known_hosts with the server's pinned host key (checked against its
#      fingerprint, never fetched with ssh-keyscan);
#   5. installs the LaunchAgent com.diego.tenaz.diego-os-export and bootstraps it (it runs once now).
# Undo with scripts/diego-os/uninstall.sh; pause with ~/Library/Application Support/Tenaz/DISABLE_DIEGO_OS_EXPORT.
set -euo pipefail
umask 077

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LABEL="com.diego.tenaz.diego-os-export"
SUPPORT="$HOME/Library/Application Support/Tenaz"
BIN_DIR="$SUPPORT/bin"
CARD_KEY="$SUPPORT/diego-os-export.key"
SSH_KEY="$HOME/.ssh/diego_os_tenaz_ed25519"
KNOWN_HOSTS="$HOME/.ssh/diego_os_known_hosts"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SERVER_CONF="$SUPPORT/diego-os-server.conf" # host, user and pinned host keys; see server.conf.example
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

log() { printf '[diego-os install] %s\n' "$*"; }
die() { printf '[diego-os install] ERROR: %s\n' "$*" >&2; exit 1; }

[[ -r "$SERVER_CONF" ]] || die "missing $SERVER_CONF; copy scripts/diego-os/server.conf.example there and fill it in"
# shellcheck source=/dev/null
source "$SERVER_CONF"
for name in HOP INGEST_USER INGEST_PORT INGEST_ALIAS HOST_NAMES HOST_KEY HOST_FINGERPRINT INGEST_KEY INGEST_FINGERPRINT; do
  [[ -n "${!name:-}" ]] || die "$SERVER_CONF does not set $name"
done

# Copy to a temporary name beside the target, then rename: never a half-written file in place.
place() { # place <source> <target> <mode>
  cp "$1" "$2.new.$$"
  chmod "$3" "$2.new.$$"
  mv -f "$2.new.$$" "$2"
}

# 1. Binary, stage config and push script
log "Building tenaz-export (release)"
if ! build_log="$(cd "$ROOT" && swift build -c release --product tenaz-export 2>&1)"; then
  printf '%s\n' "$build_log" >&2
  die "swift build failed"
fi
built="$(cd "$ROOT" && swift build -c release --product tenaz-export --show-bin-path)/tenaz-export"
[[ -x "$built" ]] || die "build product not found: $built"
mkdir -p "$BIN_DIR"
place "$built" "$BIN_DIR/tenaz-export" 0755
place "$ROOT/Content/config/stages.json" "$BIN_DIR/stages.json" 0644
place "$ROOT/scripts/diego-os/push.sh" "$BIN_DIR/diego-os-push.sh" 0755
log "Installed tenaz-export, stages.json and diego-os-push.sh in $BIN_DIR"

# 2. Card-id key (HMAC for opaque card ids; it never leaves this Mac)
if [[ -e "$CARD_KEY" ]]; then
  [[ "$(tr -d '\n' <"$CARD_KEY")" =~ ^[0-9a-f]{64}$ ]] || die "$CARD_KEY exists but is not 64 hex characters; fix or remove it"
  log "Card-id key already there; keeping it"
else
  od -An -tx1 -N32 /dev/urandom | tr -d ' \n' >"$CARD_KEY.new.$$"
  printf '\n' >>"$CARD_KEY.new.$$"
  chmod 600 "$CARD_KEY.new.$$"
  mv -f "$CARD_KEY.new.$$" "$CARD_KEY"
  log "Created the card-id key $CARD_KEY"
fi

# 3. SSH client key
mkdir -p "$HOME/.ssh"
if [[ -e "$SSH_KEY" ]]; then
  log "SSH key already there; keeping it"
else
  ssh-keygen -q -t ed25519 -N "" -C "tenaz-diego-os-export" -f "$SSH_KEY"
  log "Created the SSH key $SSH_KEY"
fi
chmod 600 "$SSH_KEY"
[[ -s "$SSH_KEY.pub" ]] || ssh-keygen -y -f "$SSH_KEY" >"$SSH_KEY.pub"

# 4. Pinned host key: one line per name, checked against the known fingerprint before it is used
staged="$KNOWN_HOSTS.new.$$"
: >"$staged"
for name in "${HOST_NAMES[@]}"; do printf '%s %s\n' "$name" "$HOST_KEY" >>"$staged"; done
fingerprints="$(ssh-keygen -l -E sha256 -f "$staged" | awk '{print $2}' | sort -u)"
if [[ "$fingerprints" != "$HOST_FINGERPRINT" ]]; then
  rm -f "$staged"
  die "the pinned host key does not match $HOST_FINGERPRINT"
fi
ingest_fp="$(printf '%s %s\n' "$INGEST_ALIAS" "$INGEST_KEY" | ssh-keygen -l -E sha256 -f - | awk '{print $2}')"
if [[ "$ingest_fp" != "$INGEST_FINGERPRINT" ]]; then
  rm -f "$staged"
  die "the pinned ingest host key does not match $INGEST_FINGERPRINT"
fi
printf '%s %s\n' "$INGEST_ALIAS" "$INGEST_KEY" >>"$staged"
chmod 600 "$staged"
mv -f "$staged" "$KNOWN_HOSTS"
log "Pinned the server's host key ($HOST_FINGERPRINT) and the ingest's ($INGEST_FINGERPRINT) in $KNOWN_HOSTS"

# 5. LaunchAgent
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/Tenaz"
home_sed="$(printf '%s' "$HOME" | sed -e 's/[\\&#]/\\&/g')"
sed -e "s#__HOME__#$home_sed#g" "$ROOT/scripts/diego-os/$LABEL.plist" >"$PLIST.new.$$"
plutil -lint -s "$PLIST.new.$$" || die "the rendered LaunchAgent plist is invalid"
chmod 644 "$PLIST.new.$$"
mv -f "$PLIST.new.$$" "$PLIST"
domain="gui/$(id -u)"
launchctl bootout "$domain/$LABEL" >/dev/null 2>&1 || true
bootstrapped=0
for _ in 1 2 3 4 5; do
  if launchctl bootstrap "$domain" "$PLIST" 2>/dev/null; then bootstrapped=1; break; fi
  sleep 1 # a bootout just before can take a moment to finish
done
((bootstrapped)) || die "launchctl bootstrap $domain $PLIST failed"
log "LaunchAgent $LABEL loaded: every hour, and once now (log: ~/Library/Logs/Tenaz/diego-os-export.log)"

log "Until the server authorizes the key below, each run fails with status=error:ssh_auth (expected)."
log "Check without sending: \"$BIN_DIR/diego-os-push.sh\" --dry-run"
log "Public key for Diego OS:"
cat "$SSH_KEY.pub"
