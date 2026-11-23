# Practice — conversation and pronunciation (foundation spec, 23 Nov 2026)

Why: the learner (placement B2 overall, speaking 3.0 and writing 3.5, works in English meetings) says
the app "only translates expressions". Practice adds speaking both ways and pronunciation work. This
file is the contract between the foundation commit and the two parallel builders (Conversation,
Pronunciation). Hard rules from `DECISIONS.md` apply: Claude only via `ClaudeCLI`, data local, mic
only after the TCC grant, with a typed fallback everywhere.

## 1. Where it lives

- Route `.practice` ("Practice", `waveform`), in the sidebar's Learn group right after Review
  (⌘3; Placement, Exams and Library moved to ⌘4–⌘6).
- Home: one more phrase in the "Also today" line, **talk with Tena** (no tile; full-bleed.md).
- `PracticeRoot` owns inner navigation (`PracticeDestination`: `.hub`, `.conversation(scenario)`,
  `.pronunciation(drill)`). It calls `env.voice.prepare()` on appear and `env.voice.stop()` on leave/close.
- The hub (`PracticeHub`) is a paper rest screen: `displayL` title, one line, then each mode as a
  `displayM` heading over four rows (title + one line) on 1 pt ink-12 % rules, a privacy caption at
  the bottom. Snapshots `practice`, `main-practice`.

## 2. Modes

**Conversation** (`ConversationScenario`): `meeting`, `smallTalk`, `interview`, `toeflSpeaking`.
Tena plays the other person. Turn loop: Tena speaks (`env.voice.say`) → mic opens
(`transcriber.listen(.conversation)`, or `.toefl` with the 15 s prep / 45 s answer clock) → the
learner's text goes to Claude (`env.claude.structured`, slim prompt with scenario, level and the
last turns) → next line + optional per-turn fix. End of session: a short rubric (fluency,
grammar, vocabulary, task) → `score` 0...1 and 2-3 concrete fixes. Typing is always available
in the same box.

**Pronunciation** (`PronunciationDrill`): `shadowing`, `minimalPairs`, `readAloud`, `stressIntonation`.
Targets the Spanish-speaker contrasts: /ɪ/–/iː/ (ship/sheep), /b/–/v/, /θ/–/s/–/t/, /ʃ/–/tʃ/,
/æ/–/ʌ/–/ɑ/, initial /s/+consonant (no "e-spain"), final consonants and -ed, /j/–/dʒ/, word
stress (PREsent/preSENT) and rising/falling intonation. Scoring is local: compare recognised
words with the target (unbiased recognition, see §4), per-word confidence, `speakingRate`,
`averagePause`, and the pitch track for intonation. Claude is optional here (tips on a whole
session only).

## 3. Data model

`practice_session` (migration `practice_v1`, `PracticeSessionRecord`, `PracticeStore`): `mode`,
`kind` (scenario/drill raw value), `startedAt`, `endedAt`, `turns` (turns or attempts),
`typedTurns`, `learnerWords`, `score` (0...1 or nil), `xp`, `detail` (JSON owned by the mode:
turns with text + feedback, or attempts with target/heard/confidences). One row per finished
session. Each mode has an empty, already-registered schema function
(`ConversationSchema.register`, `PronunciationSchema.register`) for any extra tables.

## 4. Shared services

**Speech-to-text** — `LiveTranscribing` (`LiveTranscriber` real, `ScriptedTranscriber` for automation),
one instance per screen from `env.makeTranscriber()`.
- SFSpeechRecognizer en-US, on-device when supported, streaming `partial`.
- End of turn by silence: `EndOfUtterance` (Core, tested) watches when the partial last changed;
  `ListenOptions.silence / maxDuration / noSpeechTimeout`, presets `.conversation` (1.6 s),
  `.toefl` (4 s, 45 s cap), `.drillWord` (0.8 s), `.drillLine` (1.2 s). `finish()` = manual done.
- After the end it calls `endAudio` and waits up to 2 s for the **final** result, which is the
  only one with real confidences. `SpokenUtterance` carries words with confidence/start/duration,
  `speakingRate`, `averagePause`, `pitch` frames.
- `contextualStrings` biases recognition. Drills that score pronunciation must leave it empty,
  or the recogniser "corrects" sheep to ship.
- Permission: `status` mirrors `SpeechRecorder`; `requestAccess()` only from a main-window button,
  never in automation. Anything but `.ready` → typed path.
- **Half duplex**: never listen while Tena speaks (her voice would be transcribed). Barge-in =
  a key/button that calls `voice.stop()` and then `listen`.

**Text-to-speech** — `TenaVoicing` (`TenaVoice` real, `SilentTenaVoice` in automation) at `env.voice`.
- Live Kokoro-82M through `KokoroHelper`: `scripts/tts/serve.py`, bundled to
  `Resources/tts/` (serve.py, pyproject.toml, uv.lock), started with
  `uv run --frozen --project <bundle>/tts` and `UV_PROJECT_ENVIRONMENT=<app support>/tts-venv`
  (never writes into the bundle). JSON lines over stdin/stdout; WAVs cached by
  sha256(model|voice|speed|text) in `<app support>/audio-cache/live`. Never downloads a model
  (looks in `$TENAZ_KOKORO_DIR`, `~/.cache/tenaz/kokoro`, `~/.jarvis/models/kokoro`).
- Replies are split by `SentenceChunker`; all sentences are requested at once and play in order.
  A sentence not ready within 4 s, or the helper not ready (no uv, no model, first-run install,
  crash), is spoken by the best installed system voice (`SystemSpeaker`).
- `stop()` cuts audio immediately and makes the pending `say` return false; late results are
  ignored (they stay cached).
- **Measured** (M-series, this Mac): repo run 0.5 s for 30 chars, 1.2 s for 92 chars (about 4×
  real time); from the built app warm start 0.95 s, cached line 0 s, 66 new chars 2.0 s. First
  run installs the venv (about 5 min; start limit 600 s), during which Tena uses the system
  voice. Decision: Kokoro live with system fallback. Check with `--tenaz-selftest voice`.

## 5. Gamification

`PracticeStore.finish(session, engine:)` saves the row and applies `PracticeCredit.event(for:)`,
which is the existing `.productionDone(Production)` (no new event):
- clears when conversation has ≥ 3 learner turns and ≥ 25 words, or pronunciation ≥ 8 attempts;
- `refId = "practice.<mode>.<kind>"` (anti-farming shrinks repeats of the same scenario/drill
  the same day); `quality = score` (0.5 when unscored); `kind = .spoken`, or `.written` when
  most turns were typed.
- Effect: 15–40 XP by quality, one production toward the daily minimum, quests' productions,
  Tena's spirit. It adds **no** correct retrievals, so a session alone never qualifies the day
  (10 correct + 1 production). Do not route drill items through `.reviewAnswered` (it moves
  combo, review counts, vitality and the repair task).

## 6. Privacy

Audio is never saved. Transcripts stay in the local database. Only text (the learner's
transcript and the dialogue) is sent to `claude` via `ClaudeCLI`; nothing else leaves the Mac.

## 7. Who touches what

Both builders: add files only inside your folders; add snapshot entries in your own
`*Snapshots.swift` (merged into `SnapshotRegistry` already); add selftests as
`Tenaz/App/SelfTest+Conversation.swift` / `SelfTest+Pronunciation.swift` plus one `case` line each
in `SelfTest.swift`. Never edit shared files listed below; propose changes instead.

- Conversation: `Tenaz/Features/Conversation/`, `Sources/TenazCore/Conversation/`,
  `Tests/TenazCoreTests/Conversation/`, content under `Content/conversation/` if needed.
- Pronunciation: `Tenaz/Features/Pronunciation/`, `Sources/TenazCore/Pronunciation/`,
  `Tests/TenazCoreTests/Pronunciation/`, content under `Content/pronunciation/` if needed.
- Shared (foundation-owned): `Sources/TenazCore/Practice/*`, `Tenaz/Features/Practice/*`,
  `Tenaz/Services/Speech/*`, `scripts/tts/serve.py`, `Route.swift`, `SidebarGroup.swift`,
  `MainWindow.swift`, `AppEnvironment.swift`, `Migrations.swift`, `SnapshotRegistry.swift`,
  Home, `project.yml`. Never commit `Tenaz.xcodeproj` (generated, untracked).
