# Confirmed offline rendering → durable history

This gate is outside the application target. Production still uses Playback.
It joins the command-fence offline output harness to the real HistoryRecorder and
HistoryStore using synthetic fixtures and temporary SQLite databases.

## Input and ownership

FenceHarness.renderConfirmed constructs ConfirmedFenceRender only after a complete
successful offline output, the source-fault fence, frame length, sample cursor and
observation bounds checks. Raw callback observations are not confirmation.
The receipt carries epoch, actual output sample rate, output range and ordered events.

ConfirmedHistoryDelivery has one serialized control owner. MainActor isolation and
an explicit in-flight guard prevent overlapping deliveries across awaits. It validates
a receipt in a value copy before admitting any records. A missing or partial output
delivery closes the epoch at the prior confirmed prefix with an explicit gap. Whole
duplicates, stale epochs and deliveries to a closed epoch cannot add heard time.

Bindings fix pass ID, media SHA-256, sample rate, actual EOF frame count and metadata.
This gate requires output rate to match the fixed pass domain; hardware rate changes
need a new integration gate. Up to four bindings and sixteen command intents are kept.
Every published command is registered; only its matching successful confirmed ACK
can alter history generation or persist a transport event. Rejected Arm ACKs release
unused bindings, preserving an already armed or pending-referenced binding.

## Cadence and intervals

The deadline is five times the integer sample rate in confirmed source frames, not
wall time or UI ticks. A block crossing it is split at the exact sample. Adjacent
source/output spans in the same pass/generation are coalesced. There is also an early
checkpoint at 500 records, below the store's 1024-item bound.

Positive gain contributes heard intervals, including zero-valued PCM inside the
source. Muted source advances its own exact position and cadence without contributing
heard time. An armed incoming muted prefix does not change semantic current: its
binding advances, then first-positive Boundary commits the pass switch. Output silence
does not advance source position or cadence; unexpected starvation records a gap.

Pause/seek/resume and other accepted transport fences flush the confirmed tail at
the ACK frame. Pass boundaries flush the outgoing pass; EOF requires the exact
confirmed domain endpoint. Every flush restarts the five-second cadence. Failure
closes the epoch with its confirmed prefix and a gap, never the attempted output tail.
Checkpoint events persist muted positions; terminal events retain their semantic kind.

## Retry and durable authority

Recorder admission and SQLite durability are separate. Each service call attempts
one head at most three times (configurable down to one), with at most capacity+1 heads
per drain. IDs/payload never change between attempts. No timer or background retry is
started. An error retains the failed FIFO head and a notice; a later explicit call can
retry. This bounds work per call and retained memory, not the duration of an outage.

The queue retains up to eight batches by default, clamped to 1…32, plus one overflow
gap marker. New batches rejected by backpressure produce no heard intervals. The gap
is committed after the accepted prefix and before later accepted work. A deletion
tombstone discards that checkpoint and adds a gap, preserving the existing behavior;
media deletion coordination remains a separate stage.

Only Store.write's successful result returns a receipt with batch ID and durable
revision. A lost after-commit reply leaves the candidate unacknowledged; retry of the
same batch resolves it through the store's ID/fingerprint lookup without another
revision, interval or Qualification. Before-commit faults leave no partial records.
Applied render cursor and the last acknowledged durable cursor remain distinct.

Restore reads SQLite pass metadata, exact lastFrame, lastKind and revision; the
requested immutable domain/media identity must agree. Legacy snapshots may lack
the optional hash and remain readable, but this adapter does not accept them as an
exact media restore. A restarted owner uses a new session/timeline and explicitly
marks restartUnconfirmedTail. It never fills the interval to now or consults a stale
playback JSON position. Revalidating the media through PreparedPass remains required
before replaying a decoder; leases and staged deletion are a later gate.

## Verification

Run from repository root:

~~~sh
python3 Verification/AudioFoundation/run_history_delivery_probe.py
~~~

The runner uses one owned temporary scratch and removes it after exporting compact
primary logs, reports and source hashes to .agent/evidence/history-delivery. It checks
PCM/ALAC/FLAC/AAC delivery, 44.1/48/96 kHz cadence, deadlines inside render blocks,
pass boundaries one sample before/at/after the deadline, pause/seek/resume, muted
source, incoming muted prefix, rejected Arms, overflow, source/output failure,
duplicate/stale/missing delivery, commit faults and restart. A causal negative mode
prematurely accepts durable position and must fail the specific durability assertion.
iOS 26 typecheck is included; executed iOS package tests are reported separately.

This does not establish realtime post-render ACK, audio deadlines, hardware routes,
background/interruptions, MP3, crossfade/EQ or physical sound acceptance. Those gates
remain open. It does not activate the new engine, update the installed app or access
user audio. Staged media deletion is the next separate stage.
