# Hosted realtime render adapter

Isolated opt-in verification code; the application target and existing Playback
do not construct this engine. It runs a real AVAudioEngine in manual realtime mode
through a C host callback on a separate pthread, with synthetic local fixtures.
It opens no audio device or user library and changes no AVAudioSession settings.

## Render boundary and authority

RealtimeEngineHost creates the graph at one fixed output rate, with stereo float
noninterleaved source/mixer/output formats. It caches a copy of manualRenderingBlock
before admitting callbacks. The ObjC source block captures only the C bridge pointer;
the host render path invokes the cached block through a C function pointer. Neither
callback invokes Swift/actors, performs file/SQLite work, allocates or waits. The
test driver's pthread condition pacing is outside the render callback region.
Graph properties are not read or changed while callbacks can enter the engine.

Only the render wrapper drains KlangFencePop. Its raw ACKs/boundaries/source spans
remain candidates until the complete engine render block returns. Success requires:

- Successful engine status and OSStatus, no sticky source/bridge failure.
- Valid two-channel planar buffers and complete output byte counts.
- Contiguous valid integer engine source timestamps, beginning at zero per epoch.
- Exact source-call coverage of the requested output range, with no missing tail.
- Ordered, in-range events and exact output coverage by source/silence spans.
- Capacity to publish the whole receipt; a partial receipt is never visible.

The fixed graph has no downstream sample-rate conversion or time effects. External
host timestamps are not assumed to share the engine's frame-zero origin; command
coordinates use this adapter's cumulative engine-output frames. Hardware clock/
deadline translation is not implemented. Confirmation proves engine output returned
to the host callback, not downstream device delivery or physical audibility.

Any failed/partial block, invalid source time, source fault, concurrent host callback
or receipt loss closes the epoch and silences that failed output request. A mixer
can conceal an upstream error, so source failure is checked independently of engine
success. CannotDoInCurrentContext is terminal here; the adapter does not assume that
a failed block rolled back candidate commands or partially consumed source data.
Already published whole receipts remain the only confirmed prefix.
Failure cleanup restores the validated incoming host pointers and clears the full
requested range, even if an unsuccessful engine call shrinks returned byte counts
or changes buffer metadata. Successful output may not replace host buffer pointers.

## Bounds and control owner

The unchanged command bridge retains four 1024-frame stereo PCM slots, sixteen
outstanding commands and 256 candidate events. The new wrapper adds at most eight
whole receipts, each at most 256 events. Maximum callback length is configured in
1...1024 frames. The tested quantum is 257 frames; bridge storage is 219,160 bytes.
Decoder/oracle and test-driver allocations are outside that bridge-storage figure.
Callback work has finite frame/event/command bounds; it contains no retry loop.

RealtimeTransportOwner is serial MainActor control code with one logical intent
in flight. Overlapping semantic requests return Busy without changing transport.
The numeric owner demonstrates confirmed current/incoming token, generation,
playing state and canonical source position. Full PlayQueue/sleep/UI policy and
SQLite/lifecycle integration remain subsequent gates; this owner does not replace
the production facade or legacy history writer.

Command publication does not change the confirmed snapshot. An applied ACK must
match epoch, sequence, target token, requested fence and expected generation.
Boundary and ACK records are consumed in render order, so a command after the
incoming boundary acts on the incoming current even if the UI has not caught up.
Repeated Resume retains a pending incoming token. Muted source advances its exact
source position; starvation/paused silence never earns source-frame credit.

Default publication chooses the latest known admission end plus one maximum
quantum. That is a best-effort lead, not a deadline guarantee. A confirmed Late ACK
is known unapplied and can be replanned after consuming the whole ordered receipt.
Full publication is known unpublished and preserves the sequence. There are at
most three attempts per logical intent and one attempt per explicit service call.
No timer or autonomous retry loop is created; service drains at most eight receipts.
An ACK timeout has unknown application: stop rather than replay with a guessed
generation. Stale/Conflict/Obsolete also require stop/resynchronization here.

## Stop and reset

One atomic state word combines stopped admission and active callback state. A stop
request cannot observe quiescence and then race a newly admitted engine call. An
already admitted callback may finish and publish its complete successful receipt.
The control side service-checks quiescence before calling engine.stop; realtime
code never waits for the control owner. Stopped state is published only after the
actual graph stop and final receipt service. Busy in-flight stop remains pending.

Quiescence alone does not permit freeing a callback context: the external host
must be detached/joined before destroying engine blocks or bridge storage. The
test session enforces this order. A graph reset creates a new engine, bridge and
unique epoch; it cannot restart the old bridge. Only confirmed source coordinates
may be selected for restore. No unknown tail is joined across epochs.

## Verification and limits

Run from repository root:

~~~sh
python3 Verification/AudioFoundation/run_realtime_adapter_probe.py
~~~

The runner checks actual realtime-manual PCM/ALAC/FLAC/AAC decoding, mono/stereo and
44.1/48/96 kHz fixtures in one continuous 48 kHz graph, against a differently chunked
oracle. It verifies pause/seek/resume, before/at/after incoming boundary, delayed
control publication, late retry, backpressure, ACK timeout, starvation, receipt/
source failure, concurrent intent rejection, repeated Resume and new graph epoch.

The C hostile-engine tests separately establish no early receipt while a callback
is held, command publication after the callback admission snapshot, in-flight stop,
concurrent callback rejection, failed/partial/hidden-source/coverage/time failures,
all fixed channel bounds and exact PCM at three boundary fences. TSAN stress runs
10,000 callbacks / 640,000 frames / 30,000 ordered events. A separately compiled
negative accepts failed engine status and must fail the specific false-confirmation
assertion. The runner also compiles C/ObjC and typechecks Swift for iOS26 Simulator.
An additional negative restores the original partial-buffer cleanup defect; its
test requires nonzero PCM through the final requested frame and detects stale tail.
The actual C/ObjC/Swift realtime engine probe also runs with TSAN instrumentation.

Primary evidence and source hashes live under .agent/evidence/realtime-adapter.
Only invocation-owned temporary products and synthetic fixtures are removed. This
does not prove hardware scheduling deadlines, live route/interruption/background
handling, complete queue/history/media lifecycle integration, physical gapless,
fast seek, MP3, crossfade/EQ, UI or power-loss recovery. Production remains unchanged.

SDK basis: installed Xcode27.3/27C47 AVAudioEngine.h manual-rendering declarations
and AVAudioSourceNode.h timestamp/block contracts. The source block uses the
iOS13+ ObjC initializer for iOS26 compatibility; the callback body is inspected
and tested C code. New iOS27 graph connection APIs have availability-guarded fallback.
