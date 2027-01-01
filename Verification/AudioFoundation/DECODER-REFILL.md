# Isolated decoder/refill coordination with actual iOS models

Verification only. Production Playback, the application target, complete package
sources and the installed library remain unchanged. Only synthetic scratch media
is opened. The runner stages the entire ClickWheelKit package, preserving source
bytes, then adds separate C/ObjC and XCTest targets in that temporary copy.
Track, AlbumID, CollectionFilter, LibrarySettings, PlayQueue, TransportTransition
and its PlayQueue overload execute as their real iOS types. There is no extraction
or dependency model shell in this gate.

## Ownership and bounded work

DecoderRefillCoordinator is a MainActor control owner composed over the existing
RealtimeQueueOwner. That owner remains the only receipt consumer and command
producer. RefillDecoder is an actor owning AVAudioFile, AVAudioConverter and all
borrowed PassPCMReader buffers. Only immutable coordinates and copied stereo
packets cross the actor boundary. No Swift callback or allocation was added to
the render thread.

There is one pump and one decode task at a time, at most two readers, one retained
packet per reader, at most 257 frames per packet at the default configuration,
and at most four packet publications per pump. The existing C ring has four
1024-frame slots. Full leaves the exact packet and supply cursor unchanged for a
later explicit pump. It never consumes another reader block merely to retry.
Reader cursor and prebuffer position are supply facts, never playback confirmation.

Commands cancel the currently executing decode task and advance request revision
only after transport admission succeeds. Busy changes no intent or queue state.
Cancellation is checked during file hashing, preflight, replay seek, read and each
converter input request. A completed task may still return a result; the revision
is checked before and after receipt service following every await. Obsolete
successes and errors cannot schedule a candidate, supply PCM, cancel a replacement,
or close the newer command's epoch.

## Invalidation, refill, skip and EOF

An accepted edit first invalidates render supply. Matching whole-receipt ACK fixes
the actual current, numeric pass token, generation and source frame. The decoder
then releases old readers and opens the surviving pass at that exact coordinate.
If a boundary preceded the ACK in the same receipt, the surviving incoming pass is
used. The complete pass domain is retained across refill and must match after
reopening, including SHA-256, rate, frameCount and passID. Media changes fail closed.

Refill buffers at least one callback worth of frames, or the exact remaining tail,
before publishing Resume. Counting packets is insufficient: replay seek may return
a short first block after dropping its prefix. Resume ACK establishes playing.
New-generation PCM can wait in the paused C ring and gains source credit only
when actually returned by successful engine output.

Manual next/previous retains a direction through invalidate/refill. The existing
queue owner selects exactly once after Resume ACK, from the confirmed current.
The coordinator then prepares that actual candidate and supplies it after the
short outgoing prebuffer, without waiting for the abandoned track's EOF. Repeated
Resume while already playing is idempotent and retains an armed candidate. It
publishes no competing command while a candidate decoder is preparing. Paused
seek validates the retained pass domain even after readers have been released,
and may remain paused until explicit Resume. For automatic transitions,
outgoing PCM is supplied to fixed EOF before incoming PCM. A published Arm grants
the future token: its PCM can be prebuffered before the ACK, while the C renderer
holds it until Arm actually applies. This closes short repeat-one buffer gaps
without early queue commit. Queue/current still commit on confirmed positive gain.

Decoded EOF does not stop playback or consume endOfTrack sleep. Terminal pause is
requested only once the confirmed source reaches fixed EOF and no incoming pass
exists. Starvation silence is never EOF. End-of-track sleep survives edits, pause,
seek, refill and Resume; confirmed finish consumes it. External premature finish
is rejected. Exact wall-clock deadlines remain the prior held-host reservation
API and are explicitly rejected by this new coordinator.

Candidate decoder failure before Arm cancels only that proposal, retains current,
and suppresses automatic retry until an explicit edit. Failure of the current
decoder/refill, changed media, invalid receipt, unknown command outcome or graph
fault closes render admission. The caller detaches/joins its callback host,
actually stops AVAudioEngine, then confirms graph stop and awaits reader reset.
The paused pump also releases invalidated readers. No implicit epoch restart is
attempted and no unbounded retry loop/background task exists.

## Reproduction and evidence

From repository root, choose a lead-owned simulator, preserving other runners:

~~~sh
python3 Verification/AudioFoundation/run_decoder_refill_probe.py --destination <simulator-UUID>
~~~

The runner uses a unique temporary package, DerivedData and xcresult, strict Swift
6 concurrency, warnings as errors and TSAN by default. Production copy hashes,
all input hashes, commands/exits, exported test trees/summary and action logs are
retained under .agent/evidence/decoder-refill. Invocation-owned temporary products
and generated media are removed; shared caches and installed Klang data are not.
If xcresult reports the exact known absence of a root console log, that result
is recorded explicitly; unexpected export failures fail the runner.

Compiled causal negatives can remove stale-completion rejection or discard a Full
packet. The runner requires actual failed XCTest cases with their specific stale
command / missing canonical PCM assertion, rather than accepting any nonzero exit.
The existing hosted queue runner is a regression for the additive queue-owner
inspection/stop interface; existing numeric realtime sources remain unchanged.
Final executed results and independent review status live in the task record.

## Remaining gates

The external host is explicitly driven by tests. This is not production scheduling,
AVAudioSession integration or proof of hardware delivery/audibility. PreparedPass
still does eager full-file preflight and replay from origin; latency/power/fast seek
are not accepted here. Full application Playback/UI activation, shared durable
HistoryRecorder/SQLite/media lifecycle and file leases, process-kill/power-loss
recovery, hardware clocks/deadlines/routes/background/interruptions, MP3/container
coverage, crossfade/EQ and physical listening acceptance remain separate work.
AX and OpenAI preparation remain deferred.
