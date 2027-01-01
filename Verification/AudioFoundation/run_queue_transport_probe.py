#!/usr/bin/env python3
"""Exact production PlayQueue/reducer linked to hosted realtime output; synthetic media only."""
import argparse
import datetime
import hashlib
import json
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'Verification/AudioFoundation'
MODEL = ROOT / 'Packages/ClickWheelKit/Sources/ClickWheelUI'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def queue_fixture(scratch, evidence):
    """Execute exact production declarations, never a reimplemented queue/selector.

    Only unrelated iOS dependencies are shells. Whole source + extracted bytes are
    frozen in the manifest; sentinel changes fail closed rather than guess scope.
    """
    text = (MODEL / 'LibrarySettings.swift').read_text()
    start = text.index('struct PlayQueue: Codable {')
    assert text.endswith('}\n#endif\n') and text.count('struct PlayQueue: Codable {') == 1
    queue = text[start:-len('#endif\n')]
    assert queue.endswith('}\n') and queue.count('private var inserted') == 1 and queue.count('private var edited') == 1
    loop_start = text.index('    enum Loop: String, Codable {')
    loop_end = text.index('\n    var pins:', loop_start)
    loop = text[loop_start:loop_end]
    filter_start = text.index('enum CollectionFilter: Equatable, Codable {')
    filter_end = text.index('\n    var isSearch:', filter_start)
    collection = text[filter_start:filter_end] + '\n}\n'
    extension = (MODEL / 'PlayQueueTransition.swift').read_text()
    assert extension.startswith('#if os(iOS)\n') and extension.endswith('#endif\n')
    extension = extension[len('#if os(iOS)\n'):-len('#endif\n')]
    shells = ('import Foundation\n'
              '// Fixture-only dependencies: no media, settings I/O, or selection policy.\n'
              'struct Track { let id: String }\n'
              'struct AlbumID: Equatable, Codable { let value: String }\n'
              'struct LibrarySettings {\n' + loop +
              '\n var shuffle = false\n var loop = Loop.off\n}\n')
    generated = shells + collection + queue + extension
    path = scratch / 'ActualPlayQueue.swift'
    path.write_text(generated)
    records = {name: digest(value.encode()) for name, value in
               [('complete_queue_declaration', queue), ('loop_declaration', loop),
                ('collection_cases', collection), ('actual_overload', extension), ('compiled_source', generated)]}
    (evidence / 'queue-extraction.json').write_text(json.dumps(dict(
        hashes=records, method='Exact declarations; only outer iOS guard removed from overload',
        shells=['Track.id', 'AlbumID Codable payload', 'LibrarySettings fields shuffle/loop'],
        limits='No full Track/CollectionFilter/LibrarySettings model integration or iOS execution'), indent=2) + '\n')
    # Small, non-media generated input is retained so reviewers can inspect bytes.
    (evidence / 'ActualPlayQueue.swift').write_text(generated)
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--evidence', type=pathlib.Path, default=ROOT / '.agent/evidence/queue-transport/probe')
    args = parser.parse_args()
    evidence = args.evidence.resolve(); evidence.mkdir(parents=True, exist_ok=True)
    free_before = shutil.disk_usage(ROOT).free
    if free_before < 2 * 1024**3:
        raise SystemExit('Less than 2 GiB free; no compilation started')
    swift = [SOURCE / name for name in ['PCMStream.swift', 'EngineAdapterProbe.swift', 'PassFrameDomain.swift',
        'PassCheckpoint.swift', 'PassPCMReader.swift', 'RealtimeTransportOwner.swift', 'RealtimeQueueOwner.swift', 'QueueTransportProbe.swift']]
    models = [MODEL / name for name in ['History.swift', 'LibrarySettings.swift', 'PlayQueueTransition.swift', 'TransportTransition.swift']]
    c_names = ['RenderProbeBridge', 'CommandFenceBridge', 'RealtimeRenderBridge', 'RealtimeTestDriver', 'RealtimeEngineHost']
    files = swift + models + [SOURCE / (name + suffix) for name in c_names for suffix in
        (['.m', '.h'] if name == 'RealtimeEngineHost' else ['.c', '.h'])] + [SOURCE / 'RealtimeProbeImports.h', pathlib.Path(__file__).resolve()]
    revisions = [dict(path=str(p.relative_to(ROOT)), sha256=digest(p.read_bytes())) for p in files]
    (evidence / 'source-revision.json').write_text(json.dumps(dict(files=revisions), indent=2) + '\n')
    checks = []

    def run(name, command, expected=0):
        print(name, flush=True)
        started = datetime.datetime.now(datetime.timezone.utc).isoformat()
        result = subprocess.run([str(x) for x in command], cwd=ROOT, capture_output=True, timeout=300)
        (evidence / (name + '.stdout.log')).write_bytes(result.stdout)
        (evidence / (name + '.stderr.log')).write_bytes(result.stderr)
        item = dict(name=name, command=[str(x) for x in command], started_at_utc=started,
                    exit_code=result.returncode, expected_exit_code=expected)
        checks.append(item)
        (evidence / (name + '.json')).write_text(json.dumps(item, indent=2) + '\n')
        if result.returncode != expected:
            raise RuntimeError(name + ': ' + result.stderr.decode(errors='replace')[-12000:])
        return result.stdout

    with tempfile.TemporaryDirectory(prefix='klang-queue-transport-') as temporary:
        scratch = pathlib.Path(temporary)
        actual_queue = queue_fixture(scratch, evidence)
        objects = []
        flags = ['-std=c11', '-Wall', '-Wextra', '-Werror', '-O1', '-g', '-fsanitize=thread']
        for name in c_names:
            objc = name == 'RealtimeEngineHost'
            path = SOURCE / (name + ('.m' if objc else '.c'))
            obj = scratch / (name + '.o')
            language = ['-fblocks', '-fno-objc-arc', '-target', 'arm64-apple-macos14.0'] if objc else []
            run(name + '-compile', ['xcrun', 'clang', *flags, *language, '-c', path, '-o', obj])
            objects.append(obj)
        common = ['-parse-as-library', '-swift-version', '6', '-strict-concurrency=complete', '-warnings-as-errors',
            '-module-cache-path', scratch / 'module-cache', '-D', 'COMMAND_FENCE_PROBE',
            '-import-objc-header', SOURCE / 'RealtimeProbeImports.h']
        inputs = swift + [MODEL / 'History.swift', MODEL / 'TransportTransition.swift', actual_queue]
        binary = scratch / 'queue-probe'
        link = [*objects, '-framework', 'AVFAudio', '-framework', 'Foundation']
        run('probe-compile', ['xcrun', 'swiftc', *common, '-sanitize=thread', *inputs, *link, '-o', binary])
        report = json.loads(run('queue-transport-tsan', [binary]))
        (evidence / 'queue-report.json').write_text(json.dumps(report, indent=2) + '\n')
        for flag, name, assertion in [
            ('KLANG_QUEUE_NEGATIVE_EARLY_COMMIT', 'early-commit', 'unconfirmed queue committed'),
            ('KLANG_QUEUE_NEGATIVE_SKIP_INVALIDATION', 'missing-invalidation', 'cancelled incoming reached output'),
            ('KLANG_QUEUE_NEGATIVE_CLEAR_SLEEP', 'cleared-sleep', 'Resume cleared pending end-of-track sleep')]:
            negative = scratch / name
            run(name + '-compile', ['xcrun', 'swiftc', *common, '-sanitize=thread', '-D', flag, *inputs, *link, '-o', negative])
            out = run(name, [negative], expected=1)
            if out or assertion not in (evidence / (name + '.stderr.log')).read_text():
                raise RuntimeError('Specific negative failed to detect ' + assertion)
        sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
        run('ios26-typecheck', ['xcrun', 'swiftc', '-typecheck', *common, '-target', 'arm64-apple-ios26.0-simulator', '-sdk', sdk, *inputs])
        allocated = sum(p.stat().st_size for p in scratch.rglob('*') if p.is_file())
        scratch_path = str(scratch)
    for item in revisions:
        if digest((ROOT / item['path']).read_bytes()) != item['sha256']:
            raise RuntimeError('Source changed during verification: ' + item['path'])
    summary = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(), checks=checks,
        policy_groups=len(report['checks']), codec_fixtures=len(report['decodes']),
        maximum_sample_error=max(x['maximumSampleError'] for x in report['decodes']),
        scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
        removed_scratch_logical_bytes=allocated, free_before=free_before, free_after=shutil.disk_usage(ROOT).free)
    (evidence / 'verification-summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps({k:v for k,v in summary.items() if k != 'checks'}), flush=True)


if __name__ == '__main__':
    main()
