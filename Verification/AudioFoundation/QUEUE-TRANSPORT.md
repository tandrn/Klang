# Hosted PlayQueue / transport integration

Opt-in verification only. Production Playback, package sources, settings files,
the application target, Classic/Modern views and user media are unchanged.

## Authority and receipt transaction

RealtimeQueueOwner is one MainActor owner of the complete actual PlayQueue value,
TransportTransition and a private numeric RealtimeTransportOwner. Both UI modes
would consume its same versioned reducer snapshot; this gate tests stale snapshot
rejection without connecting either UI. The numeric owner exposes only immutable
state through the coordinator. There remains one receipt consumer.

Numeric parsing first validates the entire successful engine-output receipt in
a value copy. It then presents a bounded ordered batch of typed ACK/Late/boundary
confirmations and the final numeric snapshot to the semantic consumer. The
consumer also works in value copies; throwing rejects both copies and closes the
epoch. No source candidate, partial receipt or early event prefix can commit.
No callbacks into Swift were added to the render thread: this handoff is control
code after KlangRealtimePop, with at most 8 receipts of at most 256 events/service.

The actual PlayQueue overload selects a candidate once on a full value copy.
ready schedules that exact reducer token and maps it to a monotonically allocated
numeric pass token. Neither decoder readiness, Arm publication, Arm ACK nor muted
incoming consumption commits current/queue. The first confirmed positive-gain
boundary commits the full proposedQueue, including source and private inserted/
edited metadata. Repeat-one gets a new pass even when the track ID is unchanged.

Each new API command first services confirmed receipts. Delayed UI state cannot
choose a neighbor. An edit is retained as a semantic operation rather than a queue
computed from an old current. A boundary earlier in the same receipt commits
before the edit ACK, so playNext/move/shuffle operate on the rendered current.

## Bounded command policy

One numeric/semantic intent may be in flight. Competing requests return Busy
without selection or optimistic mutation. Decoder failure is UUID scoped before
scheduling; after Arm, cancellation requires a render invalidation. Old decoder
readiness cannot consume a replacement proposal. Busy applies to repeated external
requests as well; no unbounded request buffering or background retry task exists.

Queue/source/shuffle/repeat/sleep edits, pause and seek use the existing Invalidate
fence. At its confirmed ACK the incoming proposal is cancelled and numeric
generation advances. The graph remains paused. The caller supplies PCM for the
confirmed active pass/source with the new generation and explicitly requests
Resume. This gate does not provide a production decoder/refill coordinator or
automatic seamless continuation after edits. Seek changes confirmed source only
at ACK; it does not perform fast decoder seeking.

For a paused manual skip, resume before preparing/scheduling the new transition;
ready rejects a paused context. A Resume from paused cancels an unarmed proposal
through replace, so it must be prepared again. A repeated Resume while already
playing retains an armed plan, including when its boundary shares the receipt.
request(.advance(.next/.previous)) invalidates an existing auto proposal first and
retains the requested direction. Its matching ACK establishes the actual current;
the next explicit Resume ACK prepares that manual plan once. The caller then
supplies/arms the selected pass. Other edits supersede this deferred direction.

End-of-track sleep suppresses automatic preparation, including repeat-one, while
manual next/previous remains selectable. The caller knows the synthetic current
tail and submits finishCurrent at that output frame; the matching ACK confirms
paused state and consumes that one-shot policy. Pending end-of-track sleep survives
Resume after edits/pause/seek/manual skips; only explicit disable or finishCurrent
clears it. Starvation silence alone is never reported as EOF or stopped.

A sleep deadline is an explicit pause command in the hosted engine-output frame
domain. The caller holds the external host, services any Arm ACK using only a safe
outgoing prefix, then reserves the deadline before releasing further callbacks
and incoming PCM. If admission is Busy/fails, keep the host held or stop it. While
the deadline is pending, all competing semantic requests remain Busy; cancellation
requires stopping the epoch. This conservative one-intent policy deliberately
does not implement an interactive production sleep timer.
An unpublished deadline, including hostile Full capacity, synchronously closes
admission and throws; the numeric owner's ordinary Full retry may not move that
exact fence. A sequence-injection fixture tests this otherwise unreachable capacity
branch under the coordinator's normal sole-producer/one-intent contract.

Date conversion uses the explicit fixed-rate outputAnchor; a boundary's Date is
derived from its confirmed output frame, never receipt service arrival. Deadline
is rounded down to an output frame and must not precede the known admission end.
The bounded horizon is 24 hours and its ACK timeout is remaining output duration
plus one second, rather than the ordinary one-second publication timeout. Late
deadline ACK closes the epoch without replay; hardware scheduling guarantees or
arbitrary host races are not inferred from the held-host test. Restored deadline
contexts must be explicitly reserved in a new epoch; initialization rejects them.

Unknown ACK/fault/rejected semantic batches use the existing stop/admission gate.
Confirmed prefix stays authoritative; semantic stopped state is published after
actual quiescent engine.stop. The external host must detach/join before destroy.
SQLite/lifecycle recovery and restoring the whole coordinator are subsequent work.

## Executed inputs and verification

Run from repository root:

~~~sh
python3 Verification/AudioFoundation/run_queue_transport_probe.py
~~~

The runner extracts the exact complete PlayQueue declaration from LibrarySettings,
the exact Loop enum and CollectionFilter cases, and the exact PlayQueueTransition
overload without its outer iOS guard. It compiles these with the actual portable
TransportTransition. Sentinel changes fail closed. Generated bytes and extraction
hashes are retained alongside whole production-source hashes for inspection.

Only dependencies irrelevant to queue policy are explicit fixtures: Track.id,
AlbumID Codable payload and LibrarySettings shuffle/loop fields. No fake selector,
alternate queue algorithm or order-only reconstruction is used. This proves the
actual queue mutation/selection and reducer against dependency shells; full
LibrarySettings/CollectionFilter/Track integration and iOS execution are not
claimed. iOS26 typecheck compiles these same hosted inputs and shells.

Scenarios cover stable previews/shuffle, manual wraps, repeat-one pass identity,
private metadata sync, decoder failure, Busy, ordered edits on three sides of a
boundary, muted incoming, rapid seek/refill/resume, repeated Resume, EOF/deadline
sleep, delayed receipts/UI, receipt overflow and rejecting a semantic batch.
Six actual PCM/ALAC/FLAC/AAC fixtures at 44.1/48/96kHz are decoded in one realtime
manual graph according to the real queue; both output channels are compared with
a differently chunked oracle. All new C/ObjC/Swift hosted execution is under TSAN.

Three separately compiled causal negatives commit at scheduling, replace
invalidation with Resume, and restore the reviewed premature sleep reset. They
must fail the specific early-current, stale-PCM and pending-sleep assertions;
any arbitrary nonzero exit is insufficient. The numeric-owner
change also requires the existing realtime adapter runner as a fresh regression.
Primary logs, exits, source manifests and summaries are under
.agent/evidence/queue-transport. Temporary builds and synthetic media are removed
only from invocation-owned temporary directories.

The engine still confirms output returned to the host, not hardware delivery or
audibility. Production activation, durable history/media lifecycle, hardware
clocks/deadlines/routes/background/interruptions, MP3, fast seek, crossfade/EQ,
UI and physical acceptance remain open. AX/OpenAI work is not resumed.
