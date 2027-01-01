#!/usr/bin/env python3
"""Run the isolated realtime history/SQLite/media lifecycle with the actual iOS package."""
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
PACKAGE = ROOT / 'Packages/ClickWheelKit'
SWIFT = ['PCMStream.swift', 'EngineAdapterProbe.swift', 'PassFrameDomain.swift',
         'PassCheckpoint.swift', 'PassPCMReader.swift', 'RealtimeTransportOwner.swift',
         'RealtimeQueueOwner.swift', 'RefillDecoder.swift', 'DecoderRefillCoordinator.swift',
         'DecoderRefillTests.swift', 'CommandFenceHarness.swift', 'ConfirmedHistoryDelivery.swift',
         'AudioLifecycleOwner.swift', 'AudioLifecycleTests.swift']
BRIDGE = ['RenderProbeBridge', 'CommandFenceBridge', 'RealtimeRenderBridge', 'RealtimeTestDriver', 'RealtimeEngineHost']


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--destination', required=True, help='Lead-owned simulator UUID; never infer a shared destination')
    parser.add_argument('--evidence', type=pathlib.Path, default=ROOT / '.agent/evidence/lifecycle-owner/primary')
    parser.add_argument('--only', action='append')
    parser.add_argument('--negative', choices=['terminal', 'receipt'])
    parser.add_argument('--no-tsan', action='store_true')
    args = parser.parse_args()
    evidence = args.evidence.resolve(); evidence.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(ROOT).free < 3 * 1024**3:
        raise SystemExit('Less than 3 GiB free; compilation not started')
    production = [p for p in PACKAGE.rglob('*') if p.is_file()
                  and not any(part in {'.build', '.swiftpm', '.DS_Store'} for part in p.relative_to(PACKAGE).parts)]
    inputs = production + [SOURCE / x for x in SWIFT] + [SOURCE / (x + ext) for x in BRIDGE for ext in ['.h', '.m' if x == 'RealtimeEngineHost' else '.c']]
    inputs += [pathlib.Path(__file__), SOURCE / 'RealtimeProbeImports.h']
    revisions = [dict(path=str(p.relative_to(ROOT)), sha256=digest(p)) for p in sorted(set(inputs))]
    (evidence / 'source-revision.json').write_text(json.dumps(dict(files=revisions), indent=2) + chr(10))
    checks = []

    def run(name, cmd, cwd, expected=0, timeout=900):
        print(name, flush=True)
        start = datetime.datetime.now(datetime.timezone.utc).isoformat()
        result = subprocess.run([str(x) for x in cmd], cwd=cwd, capture_output=True, timeout=timeout)
        (evidence / (name + '.stdout.log')).write_bytes(result.stdout)
        (evidence / (name + '.stderr.log')).write_bytes(result.stderr)
        record = dict(name=name, command=[str(x) for x in cmd], cwd=str(cwd), started_at_utc=start,
                      exit_code=result.returncode, expected_exit_code=expected)
        checks.append(record)
        (evidence / (name + '.json')).write_text(json.dumps(record, indent=2) + chr(10))
        accepted = expected if isinstance(expected, list) else [expected]
        if result.returncode not in accepted:
            raise RuntimeError(name + ' failed: ' + (result.stdout + result.stderr).decode(errors='replace')[-10000:])
        return result

    scratch_path = None
    try:
        with tempfile.TemporaryDirectory(prefix='klang-lifecycle-ios-') as temporary:
            scratch = pathlib.Path(temporary); scratch_path = str(scratch)
            package = scratch / 'ClickWheelKit'
            shutil.copytree(PACKAGE, package, ignore=shutil.ignore_patterns('.build', '.swiftpm', '.DS_Store'))
            copied = [dict(path=str(p.relative_to(PACKAGE)), sha256=digest(p)) for p in production]
            assert all(digest(package / x['path']) == x['sha256'] for x in copied)
            tests = package / 'Tests/AudioLifecycleTests'; tests.mkdir()
            for name in SWIFT:
                prefix = chr(10).join(['@testable import ClickWheelUI', 'import KlangRefillBridge', ''])
                (tests / name).write_text(prefix + (SOURCE / name).read_text())
            bridge = package / 'Sources/KlangRefillBridge'; headers = bridge / 'include'; headers.mkdir(parents=True)
            for name in BRIDGE:
                shutil.copy2(SOURCE / (name + '.h'), headers)
                shutil.copy2(SOURCE / (name + ('.m' if name == 'RealtimeEngineHost' else '.c')), bridge)
            (headers / 'KlangRefillBridge.h').write_text(chr(10).join([
                '#include "RenderProbeBridge.h"', '#include "RealtimeEngineHost.h"', '#include "RealtimeTestDriver.h"', '']))
            manifest = (package / 'Package.swift').read_text()
            define = '' if args.negative is None else ', .define("KLANG_LIFECYCLE_NEGATIVE_' + args.negative.upper() + '")'
            addition = '''
        .target(name: "KlangRefillBridge", publicHeadersPath: "include",
                cSettings: [.unsafeFlags(["-fno-objc-arc", "-Werror", "-Wall", "-Wextra"])],
                linkerSettings: [.linkedFramework("AVFAudio"), .linkedFramework("AudioToolbox")]),
        .testTarget(name: "AudioLifecycleTests", dependencies: ["ClickWheelUI", "KlangRefillBridge"],
                    swiftSettings: [.define("COMMAND_FENCE_PROBE")''' + define + ''',
                                    .unsafeFlags(["-strict-concurrency=complete", "-warnings-as-errors"])]),
'''
            assert manifest.count('    targets: [') == 1
            (package / 'Package.swift').write_text(manifest.replace('    targets: [', '    targets: [' + addition))
            (evidence / 'staged-package.swift').write_text((package / 'Package.swift').read_text())
            (evidence / 'production-copy.json').write_text(json.dumps(dict(files=copied, original_sources_modified=False,
                staging='Only test files gain two explicit module imports; original package Sources are exact bytes'), indent=2) + chr(10))
            result_path = scratch / 'lifecycle.xcresult'
            command = ['xcodebuild', 'test', '-scheme', 'ClickWheelKit-Package',
                       '-destination', 'platform=iOS Simulator,id=' + args.destination,
                       '-destination-timeout', '60', '-derivedDataPath', scratch / 'DerivedData',
                       '-resultBundlePath', result_path, '-parallel-testing-enabled', 'NO',
                       '-maximum-concurrent-test-simulator-destinations', '1',
                       '-collect-test-diagnostics', 'never', '-enableCodeCoverage', 'NO',
                       '-enableThreadSanitizer', 'NO' if args.no_tsan else 'YES',
                       'COMPILER_INDEX_STORE_ENABLE=NO', 'SWIFT_TREAT_WARNINGS_AS_ERRORS=YES',
                       'SWIFT_STRICT_CONCURRENCY=complete', '-quiet']
            for test in args.only or ['AudioLifecycleTests']:
                command.append('-only-testing:' + test)
            execution_error = None
            try:
                run('ios-tests', command, package, expected=65 if args.negative else 0)
            except RuntimeError as error:
                execution_error = error
            if result_path.exists():
                for kind in ['summary', 'tests']:
                    result = run('results-' + kind, ['xcrun', 'xcresulttool', 'get', 'test-results', kind, '--path', result_path], ROOT)
                    (evidence / ('test-results-' + kind + '.json')).write_bytes(result.stdout)
                console = run('console', ['xcrun', 'xcresulttool', 'get', 'log', '--path', result_path, '--type', 'console'], ROOT, expected=[0, 1])
                if console.returncode == 1 and console.stderr.decode().strip() != 'Error: No console log available':
                    raise RuntimeError('Unexpected console export failure')
                run('action-log', ['xcrun', 'xcresulttool', 'get', 'log', '--path', result_path, '--type', 'action'], ROOT)
            if execution_error:
                raise execution_error
            summary = json.loads((evidence / 'test-results-summary.json').read_text())
            diagnostics = (evidence / 'console.stdout.log').read_text() + (evidence / 'action-log.stdout.log').read_text() + json.dumps(summary)
            if any(text in diagnostics for text in ['WARNING: ThreadSanitizer', 'ThreadSanitizer: data race', 'Swift runtime failure']):
                raise RuntimeError('Unexpected sanitizer/runtime diagnostic')
            if args.negative:
                logs = (evidence / 'test-results-tests.json').read_text()
                target = 'deletion advanced without terminal commit' if args.negative == 'terminal' else 'confirmed output missing from SQLite'
                if target not in logs or summary.get('failedTests', 0) < 1:
                    raise RuntimeError('Negative did not fail its specific causal assertion: ' + target)
            elif summary.get('failedTests') != 0 or summary.get('passedTests', 0) == 0 or summary.get('skippedTests', 0) != 0:
                raise RuntimeError('Missing executed passing tests')
            assert all(digest(ROOT / x['path']) == x['sha256'] for x in revisions)
            allocated = sum(p.stat().st_size for p in scratch.rglob('*') if p.is_file())
        final = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(), checks=checks,
                     actual_ios_models=True, production_sources_preserved=True, tsan=not args.no_tsan,
                     test_summary=summary, scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
                     scratch_logical_bytes=allocated, source_files=len(revisions), user_media_accessed=False)
        (evidence / 'verification-summary.json').write_text(json.dumps(final, indent=2) + chr(10))
        print(json.dumps(dict(passed=summary.get('passedTests'), failed=summary.get('failedTests'), evidence=str(evidence))), flush=True)
    finally:
        (evidence / 'scratch-cleanup.json').write_text(json.dumps(dict(path=scratch_path,
            removed=scratch_path is None or not pathlib.Path(scratch_path).exists()), indent=2) + chr(10))


if __name__ == '__main__':
    main()
