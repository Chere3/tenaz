#!/bin/bash
# Sends Tenaz's read-only export to Diego OS on the server (docs/diego-os-export.md). The LaunchAgent
# com.diego.tenaz.diego-os-export runs the installed copy hourly (scripts/diego-os/install.sh).
#
#   push.sh [--dry-run]
#
# 1. tenaz-export writes the JSON into a private temporary folder (Release data only);
# 2. gzip -9; if that passes 20 MB, it exports only the last 120 days instead (window.truncated);
# 3. sha256 of the .json.gz;
# 4. the .json.gz goes to the server over Tailscale on ssh's stdin, with no remote command (the server
#    forces its own); the reply must be exactly "OK <sha256> <bytes>" for this file, anything else fails.
# --dry-run builds and validates the file and stops before step 4: no network at all.
# No retries: when there is no network (or the Mac just woke), the next hourly run tries again.
# The log line holds only the time, the status, the counts per section, the bytes and the sha256.
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077

SUPPORT="$HOME/Library/Application Support/Tenaz"
# Kill switch: silent, exit 0, nothing read or sent (tenaz-export checks the same file).
if [[ -e "$SUPPORT/DISABLE_DIEGO_OS_EXPORT" ]]; then exit 0; fi

BIN="$SUPPORT/bin/tenaz-export"
SSH_KEY="$HOME/.ssh/diego_os_tenaz_ed25519"
KNOWN_HOSTS="$HOME/.ssh/diego_os_known_hosts"
SERVER_CONF="$SUPPORT/diego-os-server.conf" # host, user and port of the server; see server.conf.example
LOG_DIR="$HOME/Library/Logs/Tenaz"
LOG="$LOG_DIR/diego-os-export.log"
TRUNCATE_ABOVE=20000000 # gzip bytes; above this, only the last 120 days go
MAX_BYTES=50000000      # the server answers ERR too_large above this
TRUNCATED_DAYS=120
SSH_WATCHDOG=300 # seconds for the whole transfer

dry_run=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    -h | --help) echo "usage: push.sh [--dry-run]"; exit 0 ;;
    *) echo "push.sh: unknown argument $arg (usage: push.sh [--dry-run])" >&2; exit 2 ;;
  esac
done

counts="" bytes="" sha=""

# One line per run; every field is a closed value (no paths, no messages, no data). Never fails.
log() {
  local line
  line="$(date +%Y-%m-%dT%H:%M:%S%z) status=$1${counts:+ $counts}${bytes:+ bytes=$bytes}${sha:+ sha256=$sha}"
  { mkdir -p "$LOG_DIR" && printf '%s\n' "$line" >>"$LOG"; } 2>/dev/null || true
  printf '%s\n' "$line"
}

fail() {
  log "error:$1"
  exit 1
}

# Raw tool output stays out of the log; it is shown only to a person at a terminal.
show() { if [[ -t 2 && -s "$1" ]]; then cat "$1" >&2; fi; }

tmp="$(mktemp -d "$(getconf DARWIN_USER_TEMP_DIR)tenaz-diego-os.XXXXXX")" || fail tmp
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' HUP INT TERM # stopped (bootout, logout): still remove the temporary export

# Runs tenaz-export (extra arguments pass through) and gzips the result. Its summary line is checked
# against its exact shape, so only counts can reach the log.
export_json() {
  local rc=0 summary shape
  rm -f "$tmp/export.json" "$tmp/export.json.gz"
  summary="$("$BIN" --out "$tmp/export.json" "$@" 2>"$tmp/export.err")" || rc=$?
  show "$tmp/export.err"
  case "$rc" in
    0) ;;
    2) fail export_usage ;;
    3) fail export_busy ;;
    4) fail export_db_unavailable ;;
    5) fail export_schema_not_ready ;;
    6) fail export_config ;;
    *) fail export_failed ;;
  esac
  if [[ ! -s "$tmp/export.json" ]]; then
    # Exit 0 without a file: the kill switch appeared in the meantime.
    if [[ -e "$SUPPORT/DISABLE_DIEGO_OS_EXPORT" ]]; then exit 0; fi
    fail export_no_output
  fi
  shape='^reviews=[0-9]+ intrusions=[0-9]+ exam_attempts=[0-9]+ band_history=[0-9]+ writing=[0-9]+ contract_ledger=[0-9]+ truncated=(true|false)$'
  [[ "$summary" =~ $shape ]] || fail export_summary
  counts="$summary"
  gzip -9 -n -c "$tmp/export.json" >"$tmp/export.json.gz" || fail gzip
  bytes="$(stat -f %z "$tmp/export.json.gz")" || fail gzip
}

[[ -x "$BIN" ]] || fail missing_binary
export_json
if ((bytes > TRUNCATE_ABOVE)); then export_json --last-days "$TRUNCATED_DAYS"; fi
((bytes <= MAX_BYTES)) || fail too_large

# Validate what is about to leave: a sound gzip of JSON with the contract's schema.
gzip -t "$tmp/export.json.gz" 2>/dev/null || fail bad_gzip
schema="$(plutil -extract schema raw -o - "$tmp/export.json" 2>/dev/null)" || fail bad_json
[[ "$schema" == "tenaz-export/1" ]] || fail bad_json
sha="$(shasum -a 256 "$tmp/export.json.gz" | awk '{print $1}')" || fail sha256
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || fail sha256

if ((dry_run)); then
  log dry-run
  exit 0
fi

[[ -r "$SSH_KEY" && -r "$KNOWN_HOSTS" ]] || fail missing_ssh_files
[[ -r "$SERVER_CONF" ]] || fail missing_server_conf
# shellcheck source=/dev/null
source "$SERVER_CONF" 2>/dev/null || fail missing_server_conf
[[ -n "${HOP:-}" && -n "${INGEST_USER:-}" && -n "${INGEST_PORT:-}" && -n "${INGEST_ALIAS:-}" ]] || fail missing_server_conf

# Two hops (docs/diego-os-export.md, "Transport"). The server's tailnet port 22 is Tailscale SSH, which
# never reads authorized_keys, and no other tailnet port reaches it. So the outer ssh only opens a
# port forward (-W, no remote command, no key: Tailscale's own policy admits this Mac) to the ingest
# sshd on the server's 127.0.0.1. The inner ssh authenticates there with this key, which the server
# restricts to its forced `diego-os ingest-tenaz`; both host keys are pinned.
# The contract's options, plus: -F /dev/null (no ~/.ssh/config or /etc/ssh/ssh_config, so no Host *,
# Include, proxy, forward or multiplexing can change where this goes), IdentityAgent=none (no agent
# from the environment either), -T (no TTY request) and keepalives (a dead link ends in about a
# minute). The watchdog keeps a hung transfer from blocking every later run: launchd never starts a
# second copy while one is still running.
hop="ssh -F /dev/null -o BatchMode=yes -o ConnectTimeout=20 -o IdentityAgent=none -o PubkeyAuthentication=no"
hop+=" -o UserKnownHostsFile=$KNOWN_HOSTS -o StrictHostKeyChecking=yes -W 127.0.0.1:$INGEST_PORT $HOP"
ssh -F /dev/null -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=20 \
  -o UserKnownHostsFile="$KNOWN_HOSTS" -o StrictHostKeyChecking=yes -o HostKeyAlias="$INGEST_ALIAS" \
  -o IdentityAgent=none -o ServerAliveInterval=15 -o ServerAliveCountMax=4 -T \
  -o ProxyCommand="$hop" -p "$INGEST_PORT" "$INGEST_USER@127.0.0.1" \
  <"$tmp/export.json.gz" >"$tmp/reply" 2>"$tmp/ssh.err" &
ssh_pid=$!
# It leaves a mark before it stops ssh: a killed ssh exits 255, which says nothing about why.
(sleep "$SSH_WATCHDOG" && { : >"$tmp/timed-out"; kill -TERM "$ssh_pid"; }) >/dev/null 2>&1 &
watchdog=$!
ssh_rc=0
wait "$ssh_pid" || ssh_rc=$?
pkill -TERM -P "$watchdog" >/dev/null 2>&1 || true
kill -TERM "$watchdog" >/dev/null 2>&1 || true
show "$tmp/ssh.err"
show "$tmp/reply"

reply="$(head -c 200 "$tmp/reply")"
lines="$(wc -l <"$tmp/reply" | tr -d ' ')"
if ((ssh_rc == 0)) && [[ "$reply" == "OK $sha $bytes" ]] && ((lines <= 1)); then
  log ok
  exit 0
fi
if [[ "$reply" =~ ^ERR\ (too_large|bad_gzip|bad_json|bad_schema|io)$ ]]; then fail "server_${BASH_REMATCH[1]}"; fi
if [[ "$reply" == ERR* ]]; then fail server_unknown; fi
if ((ssh_rc == 0)); then fail bad_reply; fi
# Tailscale's `check` SSH action wants a browser login on the hop; an unattended run can only wait.
if grep -q "Tailscale SSH requires an additional check" "$tmp/ssh.err"; then fail ssh_tailscale_check; fi
if [[ -e "$tmp/timed-out" ]]; then fail ssh_timeout; fi
if grep -q "Permission denied" "$tmp/ssh.err"; then fail ssh_auth; fi
if grep -qE "Host key verification failed|REMOTE HOST IDENTIFICATION HAS CHANGED" "$tmp/ssh.err"; then fail ssh_host_key; fi
if grep -qE "timed out|not responding|No route to host|Network is unreachable|Connection refused|Could not resolve|Connection closed|Connection reset" "$tmp/ssh.err"; then
  fail ssh_unreachable
fi
fail ssh
