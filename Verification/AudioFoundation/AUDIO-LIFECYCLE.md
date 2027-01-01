# Common hosted history / SQLite / media lifecycle

This is an explicit verification-only integration after decoder/refill. Production
continues to construct the existing Playback. All media and SQLite used by this
gate are temporary synthetic fixtures, never the installed application library.

## Ownership and confirmation

AudioLifecycleOwner is the only control entry point for a root. MainActor retains
the existing queue/reducer/bridge producer ownership; RefillDecoder owns decoder
resources, and HistoryRecorder/HistoryStore and StagedMediaDeletion retain their
existing actor isolation. open() loads durable deletion intents before reads.

There is still one KlangRealtimePop consumer. Numeric validation checks a whole
engine-output-return receipt through an additive whole-receipt service API; the
previous two-argument numeric consumer remains supported. The queue validates a
value copy, then history
projects the ordered spans/ACKs into another value copy. Only after every validator
succeeds do all copies commit. A rejected tail cannot publish a partial prefix.
Actual successful command publications register exact history intents, including
new sequence IDs on Late retries. A Late Arm keeps its pass binding. Internal
queue invalidation flushes history without inventing a pause or skip event.

The history projector keeps at most 32 staged checkpoints plus one terminal
checkpoint. It performs no SQLite work from receipt acceptance. Explicit bounded
drain calls transfer stable batches into the bounded Recorder FIFO. Rejected
admission leaves the original checkpoint staged. Applied render position and
acknowledged durable position are distinct. Failed/unknown writes do not release
the terminal fence; the exact sealed batch ID must receive a commit receipt.
No timer, background retry or loop waits indefinitely for storage recovery.
Commands before the first decoded domain exists are rejected synchronously,
without publication or epoch closure. The first host output remains held until
the initial pump returns.

## Leases and deletion

Each decoder open acquires a registered permit from the same lifecycle actor.
Hash/preflight/replay/converter/read checks observe revocation. Copied packets
and opened results recheck their permit before Arm/PCM publication. Reader/file/
borrowed buffers are dropped before release; stale opened readers remain leased
until reset. Cancellation and graph stop join the outstanding decoder task.

Deleting any current/prepared/queued participant deliberately closes the whole
isolated epoch. The injected host action must detach/join its callback driver and
actually stop the engine. Coordinator graph-stop confirmation drains valid whole
receipts, closes readers and releases permits. History seals its accepted prefix
and requires the exact terminal commit before the deletion actor may stage files.
An unrelated track outside the queue can be deleted while playback continues.
There is no automatic selection/restart after deletion.

The prior persisted requested → fenced → staged → historyDeleted → settingsRemoved
→ filesRemoved → complete order remains authoritative. Explicit retries keep the
same operation UUID and terminal ticket. Reopen loads unfinished operations before
reader admission. Reopening is exercised only after the previous owner is stopped;
multiple mutation owners for one root remain unsupported.

## Restore

SQLite supplies pass metadata/domain/frame/revision. The caller provides that
exact restore record; the initial decoder uses its pass ID and revalidates media
under a permit before replay. The host must be held until the initial pump returns.
A restore publishes an initial seek at output frame zero before any source PCM,
then waits for invalidate ACK, exact refill and Resume ACK. It creates a new
session/timeline with restartUnconfirmedTail; no elapsed wall time is credited.

## Verification and limits

Run the isolated iOS package copy with a lead-owned simulator:

~~~sh
python3 Verification/AudioFoundation/run_lifecycle_probe.py --destination <simulator-UUID>
~~~

The runner preserves the complete production package, compiles strict Swift 6
with warnings as errors and TSAN, and exports primary results/source hashes.
Compiled terminal and receipt negatives must fail their specific assertions.
The task record reports actual executed tests and the independent review.

This establishes hosted output-return confirmation only. Production activation,
hardware audibility/clocks/routes/background/interruptions, process-kill/power-loss,
eager replay optimization, MP3, crossfade/EQ and physical acceptance remain open.
The hosted output domain remains 48 kHz. AX/OpenAI work stays deferred.
