# Ordered commands at a track boundary

Verification-only C command/PCM/event channels and an offline control-owner probe:

~~~sh
python3 Verification/AudioFoundation/run_command_fence_probe.py
~~~

No application target adopts this engine. The existing TransportTransition reducer
is compiled into the probe unchanged, alongside the previous fixed-pass PCM reader.

## Ownership, ordering and admission

One serial control producer owns file/decoder work, command sequence allocation and
UI-independent transport state. One render consumer owns active/incoming numeric
tokens, render generation and PCM consumption. There are four 1024-frame stereo PCM
slots, 16 outstanding commands (ring plus future pending storage together), and up to
256 candidate events. The callback does not allocate, lock, wait, access files or call
Swift/actors/SQLite. The offline Swift wrapper is not a realtime-safety proof.

Each command has a strictly increasing nonzero sequence, expected render generation
and absolute effective output frame within a unique epoch. The render owner orders
admitted commands by (effective frame, sequence), then resolves a possible first
positive incoming frame. All commands at that frame precede the boundary. A later
urgent command can have an earlier effective frame than an already pending future
deadline; it is not hidden behind the future command. Same-frame commands preserve
sequence order. Conflicting/stale commands return an explicit rejection ACK.

Admission takes one command-write snapshot on callback entry. Publication during that
callback is considered on the next callback. A requested frame already passed then
gets a Late ACK at the actual disposition frame, without retroactive success or state
changes. admissionEnd is a planning horizon, not a racy promise that a publication was
admitted. The owner must obtain a confirmed ACK. Deadline/latency policy and real device
callback lead time remain future gates; an input cannot cancel audio already supplied
by an in-flight callback. A future production owner must retry at a safe fence or stop
and close the graph on rejection, never report the original action as applied.

## Operations and PCM fences

- Arm installs one incoming token for the expected generation. Tokens strictly increase
  and are not reused within an epoch. Arm ACK alone does not change current/queue.
- Cancel removes that exact incoming token before its first positive frame. Already
  queued and later supplied PCM for the cancelled token is discarded. After the first
  positive frame, token-scoped cancel is Obsolete and cannot undo the new active pass.
- Invalidate resolves the active token at its fence, clears the incoming token, advances
  to the supplied next generation and pauses supply to output. Every queued old-generation
  slot, including a partially consumed slot, is discarded. This is the common barrier for
  semantic actions such as pause, seek, queue/library replacement or a deadline.
- Resume requires the current generation. Replacement decoder PCM must carry that
  generation and the active or newly armed token. Future-generation/token PCM waits for
  its fence/arm. Unknown/cancelled old tokens never become valid through a stale callback.
  Repeated Resume while already playing is idempotent on both owners and retains an
  armed reducer proposal until its first confirmed incoming frame.

The first positive-gain incoming frame emits Boundary before its Positive span, carrying
both tokens, epoch, generation, output frame and canonical pass sourceStart. A zero-gain
prefix does not commit; zero-valued content at positive gain does. Starvation/pause emits
Silence without source credit or cursor advance. EOF and duration stay in each prepared
pass domain; neither command fences nor output ticks redefine those coordinates.

## Confirmation and control owner

ACK, Boundary and source spans are candidate records until the offline output request
succeeds with matching frame count/timeline and no bridge fault. Event overflow is a
sticky fault: remaining output is gated, all candidates of that request are discarded
and the epoch closes. Acknowledgement loss is never interpreted as success. A full
command queue returns explicit backpressure before publication; it does not mutate
the transport. There is no silent fallback to UI-only cancellation.

The serial test owner consumes confirmed records in their render order. Boundary
commits the retained reducer proposal once. A following Invalidate ACK therefore
targets the incoming current even when the UI still displays the outgoing track.
An Invalidate before/at boundary cancels the proposal without committing it. Queue
edits are applied after this ordering; stale proposals/snapshots cannot overwrite them.
Rejected Arm clears its token-scoped reducer plan. Duplicated/old-epoch records are
ignored. This bounded fixture owner exercises [TransportTransition], not production
MainActor or the full PlayQueue/sleep/calendar policy integration.

## Evidence and remaining integration

The matrix checks command fences one frame before, at and after the boundary, including
boundaries inside and exactly on render quanta. It inspects actual offline PCM and
canonical source spans, not just ACK flags. Prefilled compressed/mixed-rate PCM uses
PreparedPass/PassPCMReader and retains original per-pass frame coordinates. The native
decoder and normalized oracle have the same earlier probe limitations.

A separately compiled negative bridge deliberately skips Invalidate while returning
an ACK. The runner requires failure specifically at cancellation PCM mismatch. Concurrent
C SPSC stress verifies sample/event order under TSAN; it is not a latency, deadline or
concurrent semantic-cancellation benchmark. iOS 26 SDK typecheck is not iOS execution.
Primary results/source hashes are exported to .agent/evidence/command-fence/; only the
invocation's own temporary compiler outputs and synthetic fixtures are removed.

Real post-render acknowledgement/latency, clock/deadline translation, command arrival
during hardware callbacks, graph reset recovery and complete PlayQueue policy execution
still require production integration. HistoryRecorder/SQLite cadence, staged media
deletion/file leases, long-file scan cancellation and physical-device acceptance remain
separate gates. No user media, installed application, FPS helpers or shared caches are
part of this probe.

[TransportTransition]: ../../Packages/ClickWheelKit/Sources/ClickWheelUI/TransportTransition.swift
