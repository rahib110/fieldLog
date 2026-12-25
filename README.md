# FieldLog

**Works without signal.** A small iOS app for field agents who visit shops all day — log a visit in seconds, see today's visits, and trust that nothing is lost when the network drops.

Built as the take-home for Mobile Application Developer – iOS. Native SwiftUI, no third-party dependencies.

| Today's visits | Log a visit | Empty state |
| --- | --- | --- |
| <img src="docs/03-today-visits.png" width="240" alt="Today's visits list with synced badges, outcome pills and a shopfront photo"> | <img src="docs/02-log-visit.png" width="240" alt="Log a visit form with shop name, outcome chips, note and photo"> | <img src="docs/01-empty.png" width="240" alt="Empty state"> |

**Screen recording:** [`docs/demo.mp4`](docs/demo.mp4) — 63 seconds. Logging a visit with a photo, the stub rejecting the first upload on purpose (503), the automatic retry turning the badge green, two more visits, then killing and relaunching the app with everything still there.

## What's in it

**Core (all done)**
- **Today's visits** — header with the date and Logged / Synced / Waiting counts, and a card per visit with shop name, outcome, note, time, photo thumbnail and sync badge.
- **Log a visit** — shop name (required), outcome (Order placed / Follow-up / No sale / Closed), optional note, optional photo. Saving writes to the phone immediately and returns to the list.
- **Saved on the phone** — visits live in `Application Support/FieldLog/visits.json`, written atomically; photos live next to it in `Photos/`. Everything is there after a restart.
- **Sync with retry** — each visit shows `Waiting`, `Syncing…`, `Synced` or `Retrying`. Uploads go over real HTTP to a local stub (`Stub/stub_server.py`). Failures are kept on disk and retried automatically with exponential backoff (1s → 2s → 4s → 8s → capped at 15s), plus a **Retry now** banner button and pull-to-refresh.

**Stretches (all three done)**
- **Shopfront photo** — picked with `PhotosPicker`, downscaled to a ≤1200 px JPEG before saving, shown on the card, uploaded as base64, and saved as a `.jpg` by the stub.
- **Tests** — 11 unit tests + 1 end-to-end UI test (see [Tests](#tests)).
- **Screen recording** — [`docs/demo.mp4`](docs/demo.mp4).

## Run it

Requirements: macOS with Xcode and an iOS simulator runtime installed (built and tested with **Xcode 27.3 / iOS 27.3 simulator**, iPhone 18 Pro). Python 3 is only used for the stub (standard library, no packages). [XcodeGen](https://github.com/yonaskolb/XcodeGen) is optional — the generated `FieldLog.xcodeproj` is committed.

```bash
./run.sh
```

That one command:

1. starts the sync stub on `http://127.0.0.1:8080` (unless it is already running),
2. picks a booted iPhone simulator, or the newest available one,
3. builds the app, boots the simulator, installs and launches it.

Stop the stub afterwards with `./run.sh stop`.

### What you'll see

The stub is deliberately flaky: **the first upload of every new visit is rejected with `503 Simulated network blip`** and the next attempt succeeds. That's on purpose, so the retry path is visible immediately:

- save a visit → the badge shows **Retrying** (red) with a banner *"1 visit waiting to sync — Saved on this phone. Retrying automatically."* and the reason *"Simulated network blip — retry to sync"*,
- about a second later the automatic retry succeeds → the badge turns **Synced** (green) and the banner disappears.

The stub logs every attempt to `.stub-data/stub.log`, and accepted visits land in `.stub-data/received/` (JSON + JPG) so you can confirm a visit really made it across.

Want it to accept everything first time? `FIELDLOG_FAIL_FIRST=0 ./run.sh`. To simulate no signal completely, stop the stub (`./run.sh stop`) or run it with `--offline`; visits stay queued as **Retrying** with *"No connection to the sync server"* and sync automatically once the stub is back (or tap **Retry now**).

Environment overrides: `FIELDLOG_STUB_PORT` (default `8080`), `FIELDLOG_FAIL_FIRST` (default `1`). `./run.sh --help` lists all commands.

### Running in Xcode instead

Open `FieldLog.xcodeproj` (or regenerate it with `xcodegen generate` after editing `project.yml`), run the `FieldLog` scheme on any iPhone simulator, and start the stub separately:

```bash
python3 Stub/stub_server.py            # add --fail-first 0 to skip the simulated blip
```

The app points at `http://127.0.0.1:8080` by default; set the `FIELDLOG_SYNC_URL` environment variable in the scheme to change it.

## Tests

```bash
./run.sh test        # 11 unit tests + 1 UI test
./run.sh test unit   # unit tests only
./run.sh test ui     # UI test only
```

`run.sh test` starts the stub automatically. Unit tests never touch it (they use `FakeSyncAPI`), while the UI test runs against the real stub. Full logs go to `.stub-data/test.log`.

**Unit tests** (`FieldLogTests/VisitStoreTests.swift`, `RemoteSyncAPITests.swift`):

- a visit (with photo) is saved, synced, and restored by a brand-new store reading the same file — i.e. a relaunch;
- automatic retry after a failed upload succeeds, with 2 attempts and the right payload;
- a failed sync is persisted with its error and attempt count, survives relaunch, and succeeds on manual retry;
- a visit left as `syncing` on disk (app killed mid-upload) is queued again on next launch and synced;
- waiting visits upload oldest-first, while the list is newest-first;
- only today's visits are shown; older ones stay on disk;
- blank shop names are rejected;
- retry backoff values are 1, 2, 4, 8, then capped at 15 seconds;
- photo store save/load/delete, and photo downscaling to 1200 px;
- a closed port surfaces as `SyncError.unreachable` with a readable message.

**UI test** (`FieldLogUITests/FieldLogUITests.swift`): launches the app on the simulator, fills the form, saves, waits for the badge to move through the rejected first attempt and the automatic retry to **Synced**, then terminates and relaunches the app and checks the visit and its synced state are still shown.

## How it works

```text
LogVisitView ──► VisitStore (@MainActor, @Observable — the single source of truth)
                   │ 1. append visit, persist to disk atomically
                   │ 2. run a sync pass: oldest waiting visit first
                   ▼
                 SyncAPI (protocol)
                 ├── RemoteSyncAPI ── HTTP POST /visits ──► Stub/stub_server.py
                 └── FakeSyncAPI (unit tests)
```

**Write path.** `logVisit` trims input, saves the photo (if any), appends the visit as `pending`, writes the JSON file atomically, and starts a sync pass. The UI reads only from the store, so the card appears instantly whether or not there is a network.

**Sync pass.** One pass runs at a time; each waiting visit (`pending` or `failed`) is attempted once, oldest first, and the result is persisted after every attempt. If anything is still waiting when the pass ends, the next pass is scheduled with `RetryPolicy` backoff; a clean pass resets the backoff. **Retry now** resets it and runs immediately. If a visit is logged while a pass is already uploading, the pass picks it up before finishing.

**Why nothing is lost.** The visit is on disk before any network call. Retries are keyed by visit `id`, and the stub is idempotent: re-posting an accepted visit returns the same receipt with `"duplicate": true` instead of creating a second record, so a retry after a lost response is safe. A crash during an upload leaves the visit as `syncing` on disk; the next launch normalises it back to `pending` and `start()` syncs it. Storage failures surface as a red banner instead of being swallowed, and if a photo can't be written the visit is still saved without it.

**What syncs.** Every pending/failed visit is synced, including ones from previous days; the list simply shows today's. `PhotoStore.prepareForUpload` resizes picked images to at most 1200 px on the long edge and re-encodes them as JPEG (quality 0.75) before saving and uploading.

### The local stub (`Stub/stub_server.py`)

Python 3 standard library only.

| Endpoint | What it does |
| --- | --- |
| `GET /health` | Liveness + counters (`received`, `offline`, `failFirst`) |
| `GET /visits` | Visits accepted so far |
| `POST /visits` | Accepts `{id, shopName, outcome, note, createdAt, photoJPEGBase64?}` → `201 {serverID, receivedAt, duplicate:false}` |

Flags: `--fail-first N` (default `1`), `--offline` (reject everything with 503), `--port`, `--host`, `--out-dir` (default `.stub-data/received` when started by `run.sh`).

### Project layout

```text
FieldLog/
  FieldLogApp.swift            app entry + live dependency wiring (FIELDLOG_SYNC_URL)
  Models/Visit.swift           Visit, VisitOutcome, SyncStatus
  Store/VisitStore.swift       observable store: local-first writes, sync passes, backoff
  Store/VisitPersistence.swift atomic JSON file persistence
  Store/PhotoStore.swift       JPEG photo files + downscaling
  Sync/SyncAPI.swift           SyncAPI protocol, VisitUpload/SyncReceipt, RemoteSyncAPI
  Sync/RetryPolicy.swift       exponential backoff
  Views/                       TodayVisitsView, VisitCard, LogVisitView, SyncBadge, Theme
  Assets.xcassets              app icon + accent color
FieldLogTests/                 unit tests + FakeSyncAPI
FieldLogUITests/               end-to-end UI test
Stub/stub_server.py            local sync stub
Scripts/make_icon.swift        draws the app icon with CoreGraphics
project.yml                    XcodeGen spec (FieldLog.xcodeproj is committed too)
run.sh                         one-command build/run/test/stop
docs/                          screenshots + demo.mp4
```

### Decisions worth knowing

- **SwiftUI + Observation, iOS 17+, no packages.** Fastest path to a native iOS app with the least setup; `@Observable` keeps the store simple and testable.
- **JSON file instead of SwiftData/Core Data.** The data is tiny, and an atomically-written JSON file is easy to inspect, test with a temp file, and reason about for crash safety.
- **A real local HTTP stub instead of an in-app fake.** The app exercises real `URLSession` requests, status codes, timeouts and response decoding, and you can watch uploads arrive in the stub log/files. The `SyncAPI` protocol still lets unit tests swap in `FakeSyncAPI`.
- **PhotosPicker rather than the camera.** It works in the simulator and needs no camera hardware, while the storage/upload path is the same either way.
- **Simulated blip by default.** The stub's `--fail-first 1` behaviour is a deliberate teaching aid so retry is visible on the very first visit; set `FIELDLOG_FAIL_FIRST=0` for a "normal" server.

## What I'd do next

- **Connectivity-driven sync + background sync.** Today retries run on an in-memory timer while the app is alive. In production I'd observe `NWPathMonitor`, persist a `nextAttemptAt` per outbox item, and use `BGProcessingTask` / background `URLSession` so queued visits sync when the app is backgrounded or the network returns.
- **A real backend contract.** Auth (Keychain-stored token), HTTPS, server-assigned IDs, conflict handling for edits, and multipart photo upload with progress instead of base64 JSON.
- **Visit history.** A day picker/search over previous days (all visits are already persisted; only today's are surfaced), edit/delete, and a "pending from earlier days" view.
- **UX polish.** Camera capture alongside the photo library, upload progress per visit, haptics/animations on sync transitions, Dynamic Type and VoiceOver pass, localization.
- **More test coverage.** UI tests for the photo picker, offline banner + manual retry, and delete; tests for the stub itself; an integration test running `RemoteSyncAPI` against a real in-process HTTP stub.

## One thing I'd change

If I started again, I'd **separate the outbox from the visit**. Right now sync metadata (`syncStatus`, `syncAttempts`, `lastSyncError`, `serverID`, `syncedAt`) lives on the `Visit` record itself. That was quick and works well for one device, but it mixes "what the agent recorded" with "what the sync engine is doing", and every retry rewrites the whole visits file. I'd keep `Visit` immutable as the local record of truth and add an `OutboxEntry` (visit id, attempts, next attempt date, last error) managed by an actor — that makes connectivity-driven retries, background sync, and eventual server reconciliation much cleaner.

## Notes / where I stopped

- Everything in the brief is implemented: all core items and all three stretches.
- Verified on the iPhone 18 Pro simulator (iOS 27.3): `./run.sh` builds and launches; `./run.sh test` passes all 11 unit tests and the UI test; the photo flow was driven end-to-end in the simulator (picker → preview → saved → uploaded → shown on the card) and is recorded in `docs/demo.mp4`.
- Built with an AI coding assistant from the brief; every claim above was checked in the simulator or with tests.
- Deliberately out of scope for the ~60 minute box: real authentication/backend, editing or deleting visits, a history screen, background execution, and App Store signing/device deployment.
