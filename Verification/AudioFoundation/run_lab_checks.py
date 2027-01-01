#!/usr/bin/env python3
"""Run a physical-device check in the separate Klang Lab container only.

Requires explicit user permission for devicectl device control in environments where
the Device panel is required. Never launches or installs the main Klang bundle.
"""
import argparse
import datetime
import hashlib
import json
import pathlib
import plistlib
import subprocess

BUNDLE = 'com.danielzanyshov.KlangLab'
CHECKS = {
    'codecs': ([], 'KLANG_DEVICE PASS'),
    'library': (['--verify-library'], 'KLANG_LIBRARY PASS'),
    'reopen': (['--verify-library', '--reopen'], 'KLANG_LIBRARY PASS'),
    'controls': (['--verify-library', '--controls'], 'KLANG_LIBRARY PASS'),
    'faults': (['--verify-faults'], 'KLANG_FAULTS PASS'),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--app', type=pathlib.Path, required=True)
    parser.add_argument('--check', choices=CHECKS, required=True)
    parser.add_argument('--evidence', type=pathlib.Path, required=True)
    parser.add_argument('--install', action='store_true')
    args = parser.parse_args()
    app = args.app.resolve()
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    if info.get('CFBundleIdentifier') != BUNDLE or info.get('CFBundleDisplayName') != 'Klang Lab':
        raise SystemExit('Refusing a non-Lab application bundle')
    executable = app / info['CFBundleExecutable']
    if not executable.is_file():
        raise SystemExit('Build is incomplete: Lab executable missing')
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=False)
    if args.install:
        with (evidence / 'install.log').open('w') as log:
            subprocess.run(['xcrun', 'devicectl', 'device', 'install', 'app', '--device', args.device, str(app)],
                           stdout=log, stderr=subprocess.STDOUT, check=True, timeout=120)
    arguments, expected = CHECKS[args.check]
    command = ['xcrun', 'devicectl', 'device', 'process', 'launch', '--device', args.device,
               '--terminate-existing', '--console', '--timeout', '35', BUNDLE, '--', '--verify-device', *arguments]
    started = datetime.datetime.now(datetime.timezone.utc).isoformat()
    with (evidence / 'console.log').open('w') as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=55)
    output = (evidence / 'console.log').read_text()
    # The app stays open after diagnostics; devicectl can time out with exit 2.
    # Only the explicit in-app assertions can accept this check.
    accepted = expected in output and not any(' FAIL ' in line for line in output.splitlines())
    report = dict(started_at_utc=started, check=args.check, bundle=BUNDLE,
                  executable_sha256=hashlib.sha256(executable.read_bytes()).hexdigest(),
                  devicectl_exit=result.returncode, explicit_pass_marker=expected, passed=accepted)
    (evidence / 'summary.json').write_text(json.dumps(report, indent=2) + chr(10))
    print(json.dumps(report), flush=True)
    if not accepted:
        raise SystemExit('Lab check failed; inspect console.log')


if __name__ == '__main__':
    main()
