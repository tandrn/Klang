# Staged media deletion

Verified 2027-01-01 as an opt-in, offline lifecycle gate. Production still uses
the existing Playback; the application does not construct StagedMediaDeletion.
The probe uses synthetic fixtures, real temporary files, SQLite and offline render.

## Ownership and admission

One lifecycle owner must mediate every read, import and mutation for one library
root. Call open() before admitting work after launch: it loads unfinished intents
and blocks their track IDs. Recovery requires explicit remove() calls; open() does
not silently finish pending operations. This contract assumes exclusive mutation
ownership; it does not defend against another process replacing paths concurrently.

Track IDs are exactly 64 lowercase hexadecimal characters. Paths derive from the
root, track ID and persisted operation UUID, never caller-supplied media paths.
There are at most 32 unfinished intents, 16 live reader permits and one removal
in flight. Admission rechecks state after awaiting SQLite. Completed intents remain
in SQLite as durable admission guards instead of accumulating in the RAM block set.

Every admitted reader/scan owns a registered MediaReadPermit. Deletion revokes
matching permits; unrelated readers retain theirs. PreparedPass checks cancellation
inside fingerprint, preflight, seek/replay and read work and before publication.
PCMStream also checks before each converter input read, limited to 2048 source
frames, including repeated reads during downsampling. CancellationError survives
the converter callback. The permit lock protects a boolean on the control side;
it is not a render-callback synchronization mechanism.

Revocation does not release a reader. The owner releases its permit only after
stopping supply and closing decoder/file resources and borrowed buffers.

## Durable ordering

| Persisted stage | Required action before advancing |
| --- | --- |
| requested | Commit a stable operation UUID and revision, then revoke permits |
| fenced | Stop queued/current/prepared supply, obtain an applied confirmed render ACK and drain terminal history; wait for all matching permits to be released |
| staged | Rename the track directory into the same root's .deletions/UUID.payload and fsync the affected directories |
| historyDeleted | Commit the tombstone, legacy baseline/pass purge and this stage atomically; related intervals/events/qualifications cascade |
| settingsRemoved | Successfully run the injected existing settings.remove action |
| filesRemoved | Unlink only this operation's staged payload and fsync its parent |
| complete | Verify both live and staged paths are absent, then commit completion |

The injected fence must be idempotent after an unknown reply or reopen. A rejected
ACK or failed terminal-history drain cannot advance requested. A failed realtime
graph would need a confirmed stop before supplying a successful fence; production
graph-stop/admission/retry behavior is outside this offline gate.

HistoryStore schema 2 adds the intent table through an additive v1 migration.
Transitions compare the prior operation/stage/revision and advance one stage only.
Repeating an already committed transition returns its existing revision. The
historyDeleted transaction prevents late history writes from resurrecting a track.

## Failure and retry

An incomplete operation returns completed=false with its persisted intent when
available and a notice. A commit whose reply was lost is read back for diagnosis;
that read alone does not report success. An explicit retry resolves the stable
intent without creating another operation or rolling back a tombstone. A call
walks a finite stage sequence; it starts no automatic retry loop. Filesystem and
SQLite latency and recursive unlink cost have no realtime deadline guarantee.

Rename never overwrites a destination. Both live and staged paths present is a
conflict. Missing media can still have orphan history/settings removed. Root,
staging and payload directory checks reject symlinks, including dangling links.
Unknown staging artifacts remain untouched. No rollback restores tombstoned media
or overwrites a replacement directory. Settings cleanup must itself be idempotent.

## Verification

From repository root:

~~~sh
python3 Verification/AudioFoundation/run_media_deletion_probe.py
python3 Verification/AudioFoundation/run_history_delivery_probe.py
python3 Verification/AudioFoundation/run_frame_mapping_probe.py
python3 Verification/AudioFoundation/run_command_fence_probe.py
python3 Verification/AudioFoundation/run_engine_probe.py
~~~

The deletion probe checks current/prepared supply, rejected ACK, terminal-history
I/O, late PCM/history, unrelated playback and cancellation during useful hash,
preflight, seek, read and converter-input work: 8/8 cases. Specific negatives skip
the fence or converter input check and must fail their causal assertions.

Package tests passed 57/57 on Mac and 27/27 on iOS Simulator, including five deletion
tests with 28 before/after action/commit faults, reopen/retry, admission limits,
symlinks/conflicts/unknown artifacts and v1 migration. iOS exercises the actual
LibrarySettings read/remove/write path and preservation of unrelated settings.

After the final converter cancellation fix, fresh regressions passed history20,
frame21/504 seek renders, command189/9 policy groups and engine6/5 observation
cases, plus same-format12. PCM error is zero. Both C stress runs passed TSAN with
1,280,000 frames; command stress also preserves 60,000 ordered events with no loss.
All four specific regression negatives and iOS26 typechecks passed. Source hashes
still match the completed independent review, which closed the converter-input P2
and reported no new actionable findings. No code fix was needed during final runs.

Primary reports, logs and source hashes are local under .agent/evidence/media-deletion,
with fresh results in the four *-final-regression directories and a combined
final-regression-summary.json. Mac/iOS package and deletion results were retained
and rechecked against unchanged sources, not rerun during final regression work.
See [verification status](../../docs/VERIFICATION.md) for the public summary.

Injected faults and reopen do not establish process-kill or power-loss recovery.
Production lifecycle integration, realtime ACK/deadlines, hardware routes,
background/interruptions, MP3, crossfade/EQ, UI and physical sound acceptance remain
open. This gate does not switch playback, install an app or access user media.
