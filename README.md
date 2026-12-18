# Field Visits — works without signal

A small Flutter app for a field agent who visits shops all day. Log a visit,
see today's visits, and trust that nothing is lost when the network drops.

**Demo video:** [docs/demo.mp4](docs/demo.mp4) (≈1 min, iOS simulator)

<img src="docs/screenshot.png" width="280" alt="Today's visits, both synced">

The video shows: log a visit online (syncs at once) → turn the signal off →
log a visit with a shop photo (saved, "No connection, retry in …") → kill and
relaunch the app (visit, photo and retry count are all still there) → turn the
signal back on → it syncs.

## What it does

| Requirement | Where |
|---|---|
| Today's visits screen | `lib/screens/visits_screen.dart` |
| Log a visit form (shop, outcome, note, photo) | `lib/screens/log_visit_screen.dart` |
| Saved on the phone, survives restarts (SQLite) | `lib/data/visit_store.dart` |
| Per-visit sync state (waiting / syncing / synced / failed + retry time) | `lib/widgets/sync_badge.dart` |
| Sync to a stub endpoint, retry on failure | `lib/sync/sync_service.dart`, `lib/data/visit_api.dart` |
| Photo of the shop front (stretch) | `lib/data/photo_storage.dart` |
| Tests for sync and retry (stretch) | `test/sync_service_test.dart` |
| Screen recording (stretch) | `docs/demo.mp4` |

## How "nothing is lost" works

1. **Phone first.** Saving a visit writes it to SQLite and returns. The network
   is never on the save path, so saving works the same with or without signal.
2. **Outbox.** Every visit that is not `synced` is in the outbox. The sync
   service uploads them one at a time, oldest first, and writes each state
   change (`syncing`, `synced`, `failed`) to the database before moving on.
   If the app is killed mid-upload, the visit is still `syncing` on disk and
   is simply sent again on next launch.
3. **Retry with backoff.** A failed upload records the error, the attempt
   count and the next try time: 2s, 4s, 8s … capped at 5 min, with ±20%
   jitter so a fleet of phones does not retry in lockstep. A timer wakes up
   for the soonest retry. There is also a 30s heartbeat and a retry when the
   app comes back to the foreground, so a returning network is noticed.
4. **No duplicates.** Each visit has a client-made UUID, sent as the
   `Idempotency-Key`. Sending the same visit twice (e.g. the response was lost)
   must not create two records on the server. The stub stores ids in a set to
   show this.
5. **Errors that will never succeed** (HTTP 4xx other than 408/429) are not
   retried on their own; the visit stays `failed` and the agent can tap it to
   retry by hand.
6. **One pass at a time.** A second sync request while one is running does not
   start a parallel upload; it schedules one more pass right after, which
   picks up anything logged in between.
7. **Storage moved under us.** On iOS the app's data folder can change path
   (e.g. after an update). Photos are stored by *relative* path, and if SQLite
   reports the database was moved or became read-only, the store reopens it at
   its current location and retries the write once. (This was found while
   recording the demo: a dev reinstall moved the folder under a running app
   and the save failed. It now recovers.)

## The sync endpoint

`FakeVisitApi` (in `lib/data/visit_api.dart`) is a local stub. It fails every
call when "offline", and fails 30% of online calls at random to act like weak
signal, so you will see retries even with the switch on.

The **Signal (simulated)** switch at the top of the list turns the stub on and
off. It is remembered across restarts so you can test "offline, kill app,
reopen".

`HttpVisitApi` is a real implementation (JSON POST, idempotency header,
timeout, retryable vs. not-retryable status codes). To use a backend, change one
line in `lib/main.dart`:

```dart
final api = HttpVisitApi(Uri.parse('https://your-server/visits'));
```

## Run it

```bash
flutter pub get
flutter run
```

```bash
flutter test
```

14 tests cover: backoff growth and cap, jitter bounds, sync success, failure
recording, no retry before backoff, forced retry, one failure not blocking
others, non-retryable errors, recovery of a visit stuck in `syncing` after a
crash, no concurrent double upload, a visit logged mid-sync, no duplicates on
the server, and SQLite data surviving close and reopen.

## Limits / next steps

- Photos are kept on the phone; only `has_photo` is sent. A real backend would
  take the image as a separate upload (multipart or pre-signed URL) with its
  own retry.
- No real connectivity listener (e.g. `connectivity_plus`); the heartbeat,
  backoff timer and app-resume cover it for now.
- Sync runs only while the app is open. Background sync would need
  `workmanager` (Android) / BGTaskScheduler (iOS).
- Only today's visits are shown; older unsynced visits still sync.
