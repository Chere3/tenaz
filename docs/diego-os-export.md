# Diego OS export (`tenaz-export/1`)

Diego OS is Diego's personal system on his own server. It collects data from his apps into an event log, and it reads Tenaz's activity to cross it with other signals (for example, last night's sleep). Tenaz has no server and keeps none. A separate command reads the local database **read-only** and an hourly agent pushes one file over ssh. The app's behavior does not change. This is the one opt-in exception to "data stays local" (`DECISIONS.md`, rule 5).

| Piece | Where |
|---|---|
| Builder: database to document, pure and read-only | `Sources/TenazCore/Export/DiegoOSExport.swift` (document `DiegoOSExportDocument.swift`, opener `DiegoOSExportDatabase.swift`, reasons `DiegoOSExportReasons.swift`) |
| Command `tenaz-export` | `Sources/TenazCore/Export/DiegoOSExportCommand.swift`, executable shell `Sources/TenazExport/main.swift` |
| Push | `scripts/diego-os/push.sh` (installed as `~/Library/Application Support/Tenaz/bin/diego-os-push.sh`) |
| Agent | `scripts/diego-os/com.diego.tenaz.diego-os-export.plist` (template for `~/Library/LaunchAgents/`) |
| Install and uninstall | `scripts/diego-os/install.sh`, `scripts/diego-os/uninstall.sh` |
| Tests | `Tests/TenazCoreTests/Export/` (golden file `Tests/TenazCoreTests/Fixtures/diego-os-export-golden.json`) |

## Rules

1. **Read-only.** `tenaz.sqlite` is opened with `SQLITE_OPEN_READONLY` (GRDB `Configuration.readonly`) plus `PRAGMA query_only = 1`. All reads happen in one read transaction, so every section comes from the same snapshot. The command never builds `TenazDatabase` (its init migrates), and it never writes, migrates or vacuums. If the database is locked, the command exits 3. If the database can't be opened read-only, it exits 4: the file is missing, or it is in WAL mode and its `-wal`/`-shm` files are gone. If a migration or column the export reads is missing (an older app, or a migration still running), it exits 5. Each case waits for the next hourly run.
2. **No free text.** Every query names its columns, and none of them holds text. The command never reads `review_log.answerText`, `writing_entry.prompt`, `writing_entry.text` or `writing_entry.metrics`, or any `gradeJSON` field except the numeric `score`. It never reads `exam_response.answer`, `exam_progress.notes`, `claude_job`, `grade_run`, `error_ledger`, `integrity_event.detail`, `exam_attempt.integrityJSON`, `practice_session.detail`, the note and card content (`note.*`), `reading_log.note`, `if_then_plan`, `weekly_review`, `quest.title`, `library_item`, `penalty_rule.params` or `app_meta`. Real card ids embed the headword (`<deck>-<headword>:<type>`), so `card_id` goes out as an HMAC. An intrusion `reason` goes out only when it is one of the code's fixed literals (listed below).
3. **Off by default, with a kill switch.** Nothing runs until `scripts/diego-os/install.sh` has been run. If `~/Library/Application Support/Tenaz/DISABLE_DIEGO_OS_EXPORT` exists, both `push.sh` and `tenaz-export` exit 0 silently, before they read or send anything. The command reads the Release data folder (`Application Support/Tenaz`); it reads `TenazDev` only with `--variant dev`, and `push.sh` never passes that flag.
4. **One destination.** The only network use is `ssh` to Diego's server over his Tailscale tailnet (host, user and pinned host keys are in a local `diego-os-server.conf`, see `scripts/diego-os/server.conf.example`). There is no HTTP, no telemetry and no other host.

## Command

```
tenaz-export --out <file.json> [--variant release|dev] [--db <path>] [--last-days <n>] [--stages <path>]
```

- `--out`: written atomically. The JSON goes to a 0600 temporary file in the same folder, which is then renamed into place.
- `--db`: another database file (tests, manual checks). The default is `<Application Support>/<Tenaz|TenazDev>/tenaz.sqlite`.
- `--last-days`: keep only events of the last *n* days and set `window.truncated`. `push.sh` passes 120 when the full export gzips past 20 MB.
- `--stages`: the stage config. The default is `stages.json` beside the binary, which `install.sh` copies from `Content/config/stages.json`.
- The card-id key is `~/Library/Application Support/Tenaz/diego-os-export.key`: 64 hex characters (32 random bytes, 0600) that `install.sh` creates once. Both variants use it, and it never leaves the Mac.
- stdout gets one line of counts: `reviews=… intrusions=… exam_attempts=… band_history=… writing=… contract_ledger=… truncated=…`.

| Exit | Meaning |
|---|---|
| 0 | exported, or switched off by `DISABLE_DIEGO_OS_EXPORT`, or `--help` |
| 1 | other error (for example writing the output) |
| 2 | bad arguments |
| 3 | database busy (locked) |
| 4 | database unavailable: missing, or not openable read-only (for example its WAL files are gone) |
| 5 | schema not ready: a required migration or column is missing |
| 6 | missing config: `stages.json` or the card-id key is missing or invalid |

## Transport (`push.sh`)

1. `tenaz-export --out <private temp folder>/export.json`.
2. `gzip -9 -n`. If the result is larger than 20,000,000 bytes, it exports again with `--last-days 120`. If the result is still larger than 50,000,000 bytes, it fails with `too_large` before sending.
3. `sha256` of the `.json.gz`. Before sending, it checks `gzip -t` and that `plutil` reads `schema` as `tenaz-export/1`.
4. The file goes to the server on ssh's stdin with no remote command: the server forces its own (`diego-os ingest-tenaz`). It takes two hops, because the server's tailnet port 22 is Tailscale SSH (which never reads `authorized_keys`) and no other tailnet port reaches the server (its `tailscale0` has no address):
   - The outer ssh goes to `HOP` and only opens a port forward, `-W 127.0.0.1:2222`. It runs no command and offers no key (`PubkeyAuthentication=no`): Tailscale's SSH policy admits this Mac. Its host key is pinned under the tailnet IP and MagicDNS name.
   - The inner ssh reaches an OpenSSH that runs as an ordinary user on the server's `127.0.0.1:2222` (user unit `diego-os-tenaz-sshd`, config in `~/.config/diego-os/tenaz-sshd/`). That server takes only this key, with `restrict,from="127.0.0.1",command="… diego-os ingest-tenaz"`, and also sets `ForceCommand`. Its own host key is pinned under `INGEST_ALIAS` (`-o HostKeyAlias`).
   The inner ssh uses the contract's options (`-i ~/.ssh/diego_os_tenaz_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=20 -o UserKnownHostsFile=~/.ssh/diego_os_known_hosts -o StrictHostKeyChecking=yes`), plus five additions:
   - `-F /dev/null`: no `~/.ssh/config` or `/etc/ssh/ssh_config`. A `Host *` block, an `Include`, a proxy, a forward or connection sharing there cannot change where the file goes or how.
   - `-o IdentityAgent=none`: no ssh agent either, not even one from the environment. A password manager's agent, for example, may be locked or prompt while nobody is there.
   - `-T`: stdin is a file, so no TTY is requested.
   - `-o ServerAliveInterval=15 -o ServerAliveCountMax=4`: a dead link (the Mac slept mid-transfer) ends in about a minute.
   - A 300-second watchdog: launchd never starts a second copy while one runs, so a hung ssh would block every later run. It marks the run before it stops ssh, so the log says `ssh_timeout`.
5. Success means ssh exits 0 and the reply is exactly one line, `OK <sha256> <bytes>`, with this file's sha256 and size. Anything else fails. On error the server answers `ERR <code>` (`too_large`, `bad_gzip`, `bad_json`, `bad_schema`, `io`).

`--dry-run` does steps 1 to 3 and stops: no network. There are no retries. When there is no network, or the Mac just woke, the next hourly run tries again. The full history goes every run (the server deduplicates), and a file goes even when nothing changed: its arrival is the server's sign of life.

**Log.** `~/Library/Logs/Tenaz/diego-os-export.log` gets one line per run with the time, the status, the counts per section, the bytes and the sha256, and nothing else. Raw ssh or exporter output is shown only on a terminal. Example:

```
2026-01-08T12:00:03-0600 status=ok reviews=6 intrusions=2 exam_attempts=1 band_history=7 writing=1 contract_ledger=3 truncated=false bytes=1311 sha256=<64 hex>
```

The statuses are a closed set:
- Success: `ok`, `dry-run`.
- Exporter failures: `error:export_usage`, `error:export_busy`, `error:export_db_unavailable`, `error:export_schema_not_ready`, `error:export_config`, `error:export_failed`, `error:export_no_output`, `error:export_summary`.
- Local checks: `error:missing_binary`, `error:tmp`, `error:gzip`, `error:too_large`, `error:bad_gzip`, `error:bad_json`, `error:sha256`, `error:missing_ssh_files`, `error:missing_server_conf`.
- Transfer: `error:ssh_auth` (the key is not authorized), `error:ssh_host_key`, `error:ssh_unreachable`, `error:ssh_tailscale_check` (Tailscale's `check` SSH action wants a browser login for the hop), `error:ssh_timeout`, `error:ssh`.
- Server answers: `error:server_<code>` for the codes above, `error:server_unknown`, `error:bad_reply`.

## Contract `tenaz-export/1`

What Tenaz really has. Timestamps are Unix milliseconds (UTC) and enums are their raw values. An optional field is **left out** when Tenaz has no value: never `null`, never a made-up 0. Lists are sorted by id (text ids by byte order). Keys are sorted, and the output is pretty-printed UTF-8. The same database and context always give the same bytes. JSON numbers follow Foundation's `JSONEncoder`, so a whole-number float has no fraction: a band of 4.0 is written `4`, and parsers should read these fields as floats.

### Top level

| Field | Source |
|---|---|
| `schema` | `"tenaz-export/1"` |
| `export_id` | a new UUID v4 (lowercase) per run |
| `generated_at_ms` | when the export ran (= `window.to_ms`) |
| `timezone` | `TimeZone.current.identifier` of the Mac |
| `app.bundle_id` | `com.chere3.tenaz` (release) or `com.chere3.tenaz.dev` (dev) |
| `app.version`, `app.build` | `CFBundleShortVersionString` and `CFBundleVersion` of `/Applications/Tenaz.app` (where `scripts/install-tenaz.sh` installs it), read only when its `CFBundleIdentifier` matches. Left out otherwise, and always for dev, which has no fixed install. The database does not record the app version. |
| `app.variant` | `release` or `dev` |
| `db.migrations` | `grdb_migrations.identifier`, sorted (a set) |
| `window.from_ms` | truncated: `to_ms` minus 120 days. Otherwise the oldest exported timestamp, or `to_ms` when there is none. |
| `window.to_ms` | = `generated_at_ms` |
| `window.truncated` | true only for a `--last-days` export |
| `counts` | lengths of `reviews`, `intrusions`, `exam_attempts`, `band_history`, `writing`. The contract has no count for `contract_ledger`, so the log line carries it instead. |

With `--last-days`, every list keeps the rows whose own timestamp is at or after `window.from_ms` (`exam_attempts` by `started_at_ms`). The snapshot is always the current state.

### `reviews` (`review_log`, one row per answered card)

| Field | Source |
|---|---|
| `id` | `id` |
| `ts_ms` | `ts` |
| `card_id` | the first 128 bits of HMAC-SHA256(card-id key, `cardId`), as 32 hex characters. It is stable for as long as the key exists, and it means nothing without the key (the vocabulary bank is public, so a plain hash could be reversed). |
| `rating` | `rating`: 1 again, 2 hard, 3 good, 4 easy |
| `state_before`, `state_after` | `stateBefore`, `stateAfter`: `new`, `learning`, `review`, `relearning` |
| `duration_ms` | `durationMs` |
| `input_mode` | `inputMode`: `typed`, `choice`, `spoken`, `rubric` |
| `surface` | `surface`: `overlay`, `gate`, `session`, `exam`, `notification` |
| `elapsed_days`, `scheduled_days` | `elapsedDays`, `scheduledDays` (fractional days) |
| `app_focus_ok` | `appFocusOk`, left out when NULL. Nothing in the app sets it yet, so today it is always absent. |

### `intrusions` (`intrusion_log`)

| Field | Source |
|---|---|
| `id`, `ts_ms` | `id`, `ts` |
| `surface` | `overlay`, `gate` |
| `trigger` | `unlock`, `idleReturn`, `appSwitch`, `fading`, `funAppSpeedBump`, `manual`, `smoke` |
| `decision` | `allow`, `defer`, `deny` |
| `outcome` | `shown`, `deferred`, `deferredMidway`, `deferredMeeting`, `snoozed`, `skipped`, `completed`, `timeout`, `timeoutIdle`, `timeoutAbandoned`, `killed`, `meetingClaimUncorroborated`, `earlyInput` |
| `duration_ms` | `durationMs`, left out when NULL (a decision that never showed has none) |
| `reason` | `reason`, but only when the stored string is exactly one of the values below. Anything else, such as the interpolated `paused until 9:41 PM`, is left out. |

Reason values: `camera in use`, `microphone in use`, `meeting app in front`, `calendar event now`, `presentation or video playing`, `Focus mode on`, `can't read idle time`, `you're away`, `kill switch: DISABLE_OVERLAYS file`, `kill switch: defaults key`, `kill switch: hotkey (until 04:00)`, `needs Calendar access or the detection-only acknowledgement`, `paused`, `in a meeting`, `snoozed`, `quiet hours`, `daily cap reached`, `too soon after the last batch`, `call or chat app in front`, `3 gates today`, `less than 2 h since the last gate`, `exam in progress`, `not now`, `nothing due`, `watchdog`, `app quit`, `screen locked`, `paused 1 h`, `overlay is off`, `gate is off`, and `trigger <trigger> is off` for each trigger above.

### `exam_attempts` (`exam_attempt`, with `band_history` and `exam_response`)

| Field | Source |
|---|---|
| `id` | `id` (a UUID) |
| `kind` | `placement`, `daily` (the Daily Check), `weekly` (Weekly Mock), `monthly` (Monthly Full Mock) |
| `started_at_ms` | `startedAt` |
| `finished_at_ms` | `endedAt`, left out while running |
| `status` | `running`, `done`, `void` (left or aborted, not scored), `abandoned` |
| `band` | the attempt's latest `band_history` row with skill `overall`. It is left out until every Claude grade is in, and for running, void and abandoned attempts. |
| `sections` | one entry per skill the attempt touched, sorted by `section` (described below) |

Each `sections` entry:
- `section`: the skill, `grammar`, `listening`, `reading`, `speaking` or `writing`.
- `band`: the attempt's latest `band_history` row for that skill.
- `score` and `max`: the sums of `scoreRaw` and `scoreMax` over the skill's tasks that were scored locally (`scoreSource` `objective`, `wer` or `local`). An objective task scores correct units out of units, Listen & Repeat scores 0 to 5 out of 5, and an empty writing or speaking answer scores 0 out of 5. Claude-graded tasks never store a score (their result is the band), so a skill with only those has no `score` or `max`.

A skill with no score and no band is not listed, so running and void attempts have `[]`.

### `band_history` (`band_history`)

| Field | Source |
|---|---|
| `id`, `ts_ms` | `id`, `ts` |
| `skill` | `reading`, `listening`, `writing`, `speaking`, `grammar`, `overall`, `public` |
| `band` | `band` (TOEFL-style 1 to 6 in 0.5 steps) |
| `source` | `kind`: `placement`, `daily`, `weekly`, `monthly`, or `promotion` |

### `writing` (`writing_entry`)

| Field | Source |
|---|---|
| `id`, `ts_ms` | `id`, `ts` (when the entry was saved) |
| `kind` | `surface`: `gate`, `write` (the Write screen), `exam` |
| `word_count` | `wordCount` |
| `grade` | the numeric `score` in `gradeJSON` (0 to 5, the mean of the criterion medians), only when `gradeStatus` is `graded` |

### `snapshot` (current state, as the app computes it)

| Field | Source |
|---|---|
| `cards_by_state` | card rows counted by `state`. This counts every card, including the cards of notes not yet introduced (import creates every card type as `new`) and of suspended notes. |
| `mastered_words` | the engine's mastered-notes count (`ReviewStore.learningSnapshot`): per note, on its primary card (L, else C), stability of at least 21 days and the last 3 ratings not Again |
| `stage` | `index`: `mascot_state.stage`. `name`: its name in `stages.json`. With no row yet (before the app's first settle), the app's defaults: 0, `Egg`. |
| `vitality` | `mascot_state.vitality` as of the app's last update, default 80. The export cannot settle missed days, because settling writes. |
| `scales` | the Scales balance, `SUM(scales_event.amount)` (`GamificationEngine.scalesBalance`) |
| `recovery_mode` | today's `day_stat.penaltyEvents` ≥ 3 (`PenaltyPolicy`). Today is the 04:00 learning day in the Mac's calendar. |
| `verified_band` | the public band (`ExamStore.publicBand`), the highest `band` with skill `public`. The placement sets it, and only promotions raise it, which need verified monthly mocks. Like the app, it does not filter on `band_history.verified`. Left out before the placement. |

### `contract_ledger` (`penalty_event`, every row)

| Field | Source |
|---|---|
| `id` | `id` |
| `ts_ms` | `ts`. For missed-day rows this is when the app settled the day, not the end of that day. |
| `kind` | `cost` (`overlaySkip`, `gateSkip`, `overlayTimeout`, `gateTimeoutAbandoned`, `missedMinimum`, `meetingClaimUncorroborated`, `examStake`), or the rule kind `ruleId` (`extraCards`, `repairTask`, `strictGate`, `forgottenWordReturns`, `funAppSpeedBump`, …) when `cost` is `none` |
| `vitality_delta`, `scales_delta` | `vitality`, `scales`: signed, after the daily caps. A refunded row nets to 0 and 0, as in the app. Waived rows and task rows are 0 and 0 too. |

### Requested fields that do not exist in Tenaz

- `writing[].duration_ms`: no writing time is stored anywhere, so it is left out.
- `writing[].kind` `repair`: the repair task's paragraph is written in the Write sheet or the gate, so it is not a separate kind. `kind` is the surface: `gate`, `write`, `exam`.
- `exam_attempts[].kind` `mock`: the mocks are `weekly` and `monthly`.
- `exam_attempts[].sections`: Tenaz has no band per blueprint section, so sections are skills (above).
- `app.version` and `app.build` are not in the database. They come from the installed bundle, when there is one.
- `intrusions[].reason` is a free string in Tenaz, so only the closed list above is exported.
- `reviews[].card_id` is real but not opaque, so it goes out as an HMAC.
- `snapshot.verified_band` is the app's public band.
- `band_history[].source` is the `kind` column.
- `contract_ledger` maps to `penalty_event`.

## Example

The real output of the exporter for the synthetic test fixture (`DiegoOSExportFixture`), trimmed to the first entry of each list. The full file is `Tests/TenazCoreTests/Fixtures/diego-os-export-golden.json`.

```json
{
  "app" : {
    "build" : "1",
    "bundle_id" : "com.chere3.tenaz",
    "variant" : "release",
    "version" : "0.1.0"
  },
  "band_history" : [
    {
      "band" : 4,
      "id" : 1,
      "skill" : "reading",
      "source" : "placement",
      "ts_ms" : 1767720300000
    }
  ],
  "contract_ledger" : [
    {
      "id" : 1,
      "kind" : "missedMinimum",
      "scales_delta" : -20,
      "ts_ms" : 1767884400000,
      "vitality_delta" : -10
    }
  ],
  "counts" : {
    "band_history" : 7,
    "exam_attempts" : 1,
    "intrusions" : 2,
    "reviews" : 6,
    "writing" : 1
  },
  "db" : {
    "migrations" : [
      "exams_v1",
      "exams_v2_progress",
      "exposure_v1",
      "practice_v1",
      "progress_v1",
      "v1_base",
      "v1_intrusions",
      "v2_gamification",
      "v2_scheduling",
      "v_integrity_event"
    ]
  },
  "exam_attempts" : [
    {
      "band" : 4,
      "finished_at_ms" : 1767720300000,
      "id" : "4f6c2a10-5d1e-4b7a-9c3e-2a8b7d6e5f40",
      "kind" : "placement",
      "sections" : [
        {
          "band" : 4,
          "max" : 6,
          "score" : 5,
          "section" : "grammar"
        },
        {
          "band" : 3.5,
          "section" : "writing"
        }
      ],
      "started_at_ms" : 1767718800000,
      "status" : "done"
    }
  ],
  "export_id" : "3f2a6c1e-8b4d-4e7f-9a10-5c6d7e8f9a0b",
  "generated_at_ms" : 1767895200000,
  "intrusions" : [
    {
      "decision" : "defer",
      "id" : 1,
      "outcome" : "deferred",
      "reason" : "camera in use",
      "surface" : "overlay",
      "trigger" : "idleReturn",
      "ts_ms" : 1767628800000
    }
  ],
  "reviews" : [
    {
      "card_id" : "0c4960251059780ba822519d84ddf291",
      "duration_ms" : 4200,
      "elapsed_days" : 0,
      "id" : 1,
      "input_mode" : "typed",
      "rating" : 3,
      "scheduled_days" : 0,
      "state_after" : "learning",
      "state_before" : "new",
      "surface" : "session",
      "ts_ms" : 1767625200000
    }
  ],
  "schema" : "tenaz-export/1",
  "snapshot" : {
    "cards_by_state" : {
      "learning" : 1,
      "new" : 2,
      "relearning" : 1,
      "review" : 1
    },
    "mastered_words" : 1,
    "recovery_mode" : true,
    "scales" : 25,
    "stage" : {
      "index" : 3,
      "name" : "Juvenile"
    },
    "verified_band" : 4,
    "vitality" : 72
  },
  "timezone" : "America/Mexico_City",
  "window" : {
    "from_ms" : 1767625200000,
    "to_ms" : 1767895200000,
    "truncated" : false
  },
  "writing" : [
    {
      "grade" : 3.25,
      "id" : 1,
      "kind" : "gate",
      "ts_ms" : 1767801600000,
      "word_count" : 31
    }
  ]
}
```

## Operating it

```bash
cp scripts/diego-os/server.conf.example "$HOME/Library/Application Support/Tenaz/diego-os-server.conf"   # then fill it in, chmod 600
scripts/diego-os/install.sh                    # build, install, keys, pinned host key, agent (runs once now)
"$HOME/Library/Application Support/Tenaz/bin/diego-os-push.sh" --dry-run   # build and validate, no network
launchctl print "gui/$(id -u)/com.diego.tenaz.diego-os-export" | head
tail ~/Library/Logs/Tenaz/diego-os-export.log
touch ~/Library/Application\ Support/Tenaz/DISABLE_DIEGO_OS_EXPORT      # pause (rm it to resume)
scripts/diego-os/uninstall.sh                  # remove everything; asks before deleting either key
```

The server must authorize the public key that `install.sh` prints. Until then every real run logs `status=error:ssh_auth`, and `--dry-run` checks everything else. Re-run `install.sh` after changing the exporter: the agent runs the installed copy, never this checkout.

**Server requirement.** The key's forced command must be enforced by OpenSSH, never by Tailscale SSH: Tailscale SSH lets tailnet devices in without a key (method `none`) and never reads `authorized_keys`, so a file sent straight to it would land in a login shell. That is why the push hops to the ingest sshd. Tailscale's SSH policy must `accept` (not `check`) this Mac as `diego` on the server, or every unattended run fails with `ssh_tailscale_check` once the check expires. To check the setup, run the push's `ssh` command with `-v` and `</dev/null`: the inner connection must print `remote software version OpenSSH` and `Authenticated … using "publickey"`, and the server answers `ERR bad_gzip`. Keep the kill switch on until it does.
