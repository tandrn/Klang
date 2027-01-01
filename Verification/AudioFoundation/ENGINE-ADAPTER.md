# Engine adapter preparation probe

2027-01-01. An isolated executable for AUDIO-FOUNDATION gates 1/3/4. It does not
belong to the application target. Classic and Modern still use the existing Playback.

From the repository root:

~~~sh
python3 Verification/AudioFoundation/run_engine_probe.py
~~~

The runner requires the installed Apple toolchain, makes short diagnostic fixtures,
and removes its own temporary compiler outputs after exporting logs. It does not
access a music library, install software, start an audio device or use a simulator.
It typechecks against the simulator SDK with an iOS 26 deployment target; that is
not iOS execution. Primary results live in .agent/evidence/engine-adapter/.

## Measured path

AVAudioFile → AVAudioConverter → four fixed PCM slots → AVAudioSourceNode → mixer → offline output.

File reading and conversion run on the serial control owner. Each file gets a new
converter, normal SRC priming and an explicit EOS drain. Known file length is
checked before another read: this SDK can throw eofErr when reading at exact EOF.
Mono duplicates explicitly into stereo. The engine graph keeps a common Float32
stereo rate across all seams; converters normalize the inputs before the callback.
No amplitude detection trims leading, trailing or interior silence.

The matrix uses PCM 44.1 kHz mono / 96 kHz stereo, ALAC 48 kHz stereo, FLAC 44.1 kHz
stereo, and AAC in M4A at 44.1 kHz mono / 48 kHz stereo, plus a >6 s PCM fixture.
Each chain renders at 44.1/48/96 kHz with independent 509/1024-frame decode partitions,
997-frame oracle partitions, and 257-frame output requests. Native-rate decoder
checks compare with the generated source: exact frame counts, bounded lossless
quantization error, and separately bounded lossy waveform error. SRC duration may
round by one output frame per file. This is not a listening-quality assessment.

The full decoded oracle is explicitly capped and only exists in this test. The
adapter path owns four slots of at most 1024 stereo frames, one 2048-frame input
buffer and one output buffer. Decoder/framework internals and the test oracle are
outside the reported bridge byte count; no whole-track adapter cache is implied.

MP3 fixture creation is attempted through the system encoder. If unavailable,
the report says **MP3 decoding untested**, not unsupported. ADTS AAC, WAV/AIFF
container variants, arbitrary channel layouts, damaged and very large files are
future import-matrix checks. No external audio is fetched or user media copied.
Numeric AVAudioConverter.primeInfo is not used as codec trimming metadata;
this PCM conversion property is distinct from compressed-file packet tables.

## What constitutes a confirmed interval

The C callback copies supplied source frames and emits primitive candidate spans
through a preallocated SPSC ring. It does not allocate, lock, decode, read files,
call actors/SQLite, or create tasks. One control producer and one render consumer
own the PCM ring; the observation ring has the reverse ownership. The Swift
callback wrapper is only exercised offline and is not a realtime-safety proof.

Source supply alone is insufficient. The control owner promotes candidates only
after an output request succeeds, the requested frame count and output timeline
match, and the source error counter has not changed. Fault injection after source
supply demonstrated that the mixer can return success despite that source error.
All candidates of that request are then discarded and the epoch is closed.
Neither scheduled/consumed buffers nor UI elapsed time serve as confirmation.

Positive software gain credits even zero-valued content samples. Gain zero emits
a muted span without credit. Missing PCM emits silence plus an explicit underrun
span; it does not advance the source cursor. Observation overflow latches the
first lost output tick and a loss counter; later records cannot fabricate a
continuous tail. Recovery requires closing that epoch and creating a new bridge.
Intentional EOF silence is outside the pass and never becomes a heard interval.

The delivery oracle splits confirmed spans at token boundaries and at exactly
five seconds of sample time. It checks the first incoming frame even when the
boundary lies inside a render quantum. This verifies the deadline calculation,
not durable SQLite cadence or background delivery: no HistoryRecorder batch is
submitted here. Concurrent C FIFO stress runs under ThreadSanitizer; it verifies
sample/order integrity and explicit observation loss, not realtime deadlines.

## Integration decisions still required

The prototype's source cursor is **normalized PCM**, not encoded packets or the
original-rate decoder domain. The next isolated [fixed-pass adapter](FRAME-MAPPING.md)
now fixes a normalization rate and measured EOF length, and implements exact
seek/restore by replaying from origin with bounded buffers. Its separate runner checks
terminal frames, JSON restoration, source attribution and the 75% reducer. Production
integration still needs to carry that domain into History and keep it fixed across
actual routes; the offline reset and rate-planning checks do not verify hardware routes.

Realtime output confirmation needs a post-render bridge, source-error fence,
shared timeline for both decks, epochs for graph/route resets, and output latency
handling. A source callback precedes downstream rendering. The synchronous offline
promotion above must not be copied into a realtime product as proof of audibility.
Background cadence needs a bounded, render-driven drain; a UI timer is insufficient.
On starvation, invalid output or loss, freeze exact history at confirmed frames,
emit a coverage gap and reopen only with a proven new mapping. Preserve batch IDs
across HistoryRecorder retries and publish durable positions only after commit.

### Commands and boundaries

Keep graph/decode/transport mutation with one control owner and an ordered command
channel to the render owner. Each command needs generation, effective output fence
and acknowledgement. The render owner resolves commands and boundary records in
one order: a command effective before or at the first positive incoming frame can
cancel that transition; after that frame it targets the incoming active token even
if MainActor has not applied the UI commit. Invalidating the UI snapshot alone is
insufficient once PCM is queued. Deadline/cancellation must remove or mute obsolete
PCM before it can render. Do not overwrite a new queue with an old prepared copy.
The original mixed-format probe only observes boundaries. A separate
[command/cancellation probe](COMMAND-FENCE.md) now exercises the bounded command channel,
exact cancellation PCM fence and confirmed ACK/boundary ordering with the existing
TransportTransition reducer. Admission, backpressure and offline confirmation limits
are explicit; realtime/production command integration remains a later gate.

### Media deletion

Deletion must share that owner and generation fence. Invalidate prepared/current
tokens, stop further supply for the track, acknowledge the final render fence and
drain confirmed terminal intervals before accepting a removal. Persist a deletion
intent and stage before asynchronous file/store work; the durable tombstone blocks
late checkpoints. Clear legacy settings through the existing library removal path,
and remove history/baseline/qualifications and media consistently. A partial file or
store failure remains a pending/failed operation with its stage retained for retry;
never report success or resurrect the track through a late callback. The ordering,
crash recovery and UI state need a dedicated integration test with injected partial
failures. The history tombstone alone does not implement this transaction.

No production activation until these cases, actual import formats and bounded
resource use pass in the app; then background/interruption/routes and audible seams
need physical iPhone evidence. Crossfade, EQ response and UI regressions are separate.
