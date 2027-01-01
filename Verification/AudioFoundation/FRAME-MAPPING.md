# Fixed pass frames, exact duration and replay mapping

This verification-only adapter is outside the app targets. Run from the repository root:

~~~sh
python3 Verification/AudioFoundation/run_frame_mapping_probe.py
~~~

## Pass contract

PassFrameDomain fixes passID, media SHA-256, integral normalization sample rate and
normalized PCM frame count. The half-open content range is 0..<frameCount; frameCount
itself is a valid terminal position with no following content. Exact duration is the
rational frameCount/sampleRate. Double seconds are a UI projection and user-request
input only. Qualification uses ceil(3*frameCount/4), without multiplying large counts.

PreparedPass fully drains AVAudioFile/AVAudioConverter at the chosen pass rate with
997-frame output blocks before creating the domain. This counts the decoder's exposed
content/edit range and SRC output, including content silence and the converter's EOS
drain. Native metadata seconds and a rounded native-to-output frame estimate never
become authority. An empty decode fails. PCM is discarded after counting; hashing uses
64 KiB reads. No whole-track PCM cache is retained. The cost is a full decode and file
hashing before readiness, which is explicitly unsuitable as a final long-file latency
policy. A file whose exact length is unavailable before EOF stays unprepared until
this scan completes; duration/denominator is never revised in a live pass.

PassCheckpoint carries the entire domain and a validated Int64 frame. Its Codable
decoder validates both domain and position; it preserves integers above 2^53. A
restore re-prepares at the saved rate and compares exact duration and digest before
acceptance. An identical relocated file is compatible; changed content, even with
unchanged decoded length, is rejected. A new transport pass gets a new passID.
Checkpoint is a candidate value, not evidence of a durable HistoryStore transaction.

## Seek and graph reset

PassPCMReader opens a fresh decoder/converter from the start and discards exactly
checkpoint.frame normalized output frames. A block crossing that point is returned
with an explicit offset; its discarded prefix is never enqueued or credited. The
fresh converter therefore reproduces priming and SRC filter state from uninterrupted
playback. Setting AVAudioFile.framePosition to a proportionally mapped native frame
would not establish the same state and is deliberately absent. Replay is O(position)
with bounded buffers, a correctness reference for a later indexed/preroll strategy.
decodedPosition is supply progress; only successfully confirmed render spans may
advance a heard position. Borrowed blocks must be consumed before the next next().

At EOF the reader verifies the original fixed frame count and returns nil. Terminal
restore replays/drains through EOF without supplying PCM. Fresh offline graphs restart
output ticks at zero while sourceStart remains the saved absolute pass frame. They
exercise reset mapping, not a real route change. The chosen pass rate remains fixed
across a route change: future graph integration must convert to hardware rate after
the fixed pass source, preserving these coordinates and opening a new output epoch.

boundaryBounds derives floor/ceil planning endpoints at another rate from the original
pass integer, using checked full-width arithmetic. Never rescale the previous rounded
result or use these bounds for history credit. Actual downstream route attribution,
latency and post-render confirmation remain integration gates; this helper does not
infer source consumption from elapsed output time.

## Verification and limits

The probe uses local generated diagnostic fixtures only: PCM, ALAC, FLAC, AAC/M4A,
44.1/48/96 kHz and mono/stereo, including >6 s and content silence. It compares seek
suffixes against uninterrupted PCM decoded with a different partition, then compares
actual offline AVAudioEngine output and C observations. It covers 12 positions, two
decode partitions and three pass rates, plus terminal silence/no-credit. A negative
control changes only sourceStart by one frame; the runner requires the exact coordinate
failure. Native payload checks are separate; normalized replay and oracle share the
same converter implementation, so this is not independent SRC-quality evidence.

The existing History union/qualification reducer consumes confirmed spans in the probe
and checks exact 75% qualification with no skipped-prefix credit. Separate range/JSON
restore checks cover repeated and discontiguous content. There is no Recorder/SQLite
delivery, durable checkpoint adoption, ordered command/cancellation channel, staged
deletion, production playback, realtime execution or physical-device acceptance here.
MP3 remains untested when the system encoder cannot create a diagnostic fixture.

The serial control owner must hold media immutable while a reader lives. Preflight
hashes before/after decoding and the opening replay check detect changes at those
boundaries; they are not a file lease against concurrent in-place mutation. Coordinated
asset deletion/replacement and interruption/cancellation during scans need their later
owner/generation gate. Unknown/lost output observations must close an epoch; they
cannot be repaired by extrapolating these saved source coordinates.

The runner exports commands, exit statuses, compact logs, the report and source hashes
to .agent/evidence/frame-mapping/. Temporary compiler outputs and generated fixtures
are removed by their owning invocation. iOS 26 SDK typecheck is not iOS execution.
