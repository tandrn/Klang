#!/usr/bin/env python3
"""Verify bounded render commands, cancellation PCM and confirmed owner receipts."""
import argparse
import datetime
import hashlib
import json
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Verification/AudioFoundation"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence", type=pathlib.Path, default=ROOT / ".agent/evidence/command-fence")
    args = parser.parse_args()
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    free_before = shutil.disk_usage(ROOT).free
    if free_before < 2 * 1024**3:
        raise SystemExit("Less than 2 GiB free; no compilation started")
    sources = [SOURCE / name for name in ["PCMStream.swift", "EngineAdapterProbe.swift", "PassFrameDomain.swift",
        "PassCheckpoint.swift", "PassPCMReader.swift", "CommandFenceHarness.swift", "CommandFenceProbe.swift"]]
    sources.append(ROOT / "Packages/ClickWheelKit/Sources/ClickWheelUI/TransportTransition.swift")
    revision_paths = sources + [SOURCE / name for name in ["RenderProbeBridge.c", "RenderProbeBridge.h",
        "CommandFenceBridge.c", "CommandFenceBridge.h", "CommandFenceBridgeTests.c", "run_command_fence_probe.py"]]
    revisions = [dict(path=str(p.relative_to(ROOT)), sha256=hashlib.sha256(p.read_bytes()).hexdigest()) for p in revision_paths]
    (evidence / "source-revision.json").write_text(json.dumps(dict(files=revisions), indent=2) + "\n")
    checks = []

    def run(name, command, expected=0):
        print(name, flush=True)
        started = datetime.datetime.now(datetime.timezone.utc).isoformat()
        result = subprocess.run([str(x) for x in command], cwd=ROOT, capture_output=True, timeout=300)
        (evidence / (name + ".stdout.log")).write_bytes(result.stdout)
        (evidence / (name + ".stderr.log")).write_bytes(result.stderr)
        record = dict(name=name, command=[str(x) for x in command], started_at_utc=started,
                      exit_code=result.returncode, expected_exit_code=expected)
        (evidence / (name + ".json")).write_text(json.dumps(record, indent=2) + "\n")
        checks.append(record)
        if result.returncode != expected:
            raise RuntimeError(name + " failed: " + result.stderr.decode(errors="replace")[-5000:])
        return result.stdout

    with tempfile.TemporaryDirectory(prefix="klang-command-fence-") as temporary:
        scratch = pathlib.Path(temporary)
        original, bridge, negative_bridge = [scratch / name for name in ["original.o", "fence.o", "negative.o"]]
        flags = ["-std=c11", "-Wall", "-Wextra", "-Werror"]
        run("original-compile", ["xcrun", "clang", *flags, "-c", SOURCE / "RenderProbeBridge.c", "-o", original])
        run("fence-compile", ["xcrun", "clang", *flags, "-c", SOURCE / "CommandFenceBridge.c", "-o", bridge])
        common = ["-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete", "-warnings-as-errors",
            "-module-cache-path", scratch / "module-cache", "-D", "COMMAND_FENCE_PROBE",
            "-import-objc-header", SOURCE / "CommandFenceBridge.h"]
        binary, negative = scratch / "command-probe", scratch / "negative-probe"
        run("probe-compile", ["xcrun", "swiftc", *common, *sources, original, bridge, "-o", binary])
        report = json.loads(run("command-fence", [binary]))
        (evidence / "command-report.json").write_text(json.dumps(report, indent=2) + "\n")
        run("negative-compile", ["xcrun", "clang", *flags, "-D", "KLANG_FENCE_NEGATIVE_NO_INVALIDATE",
                                 "-c", SOURCE / "CommandFenceBridge.c", "-o", negative_bridge])
        run("negative-link", ["xcrun", "swiftc", *common, *sources, original, negative_bridge, "-o", negative])
        output = run("negative-cancellation", [negative], expected=1)
        error = (evidence / "negative-cancellation.stderr.log").read_text()
        if output or 'CommandFenceProbe failed: check("cancellation PCM mismatch")' not in error:
            raise RuntimeError("Negative control did not detect the continued PCM after cancellation")
        stress = scratch / "fence-stress"
        run("stress-compile", ["xcrun", "clang", *flags, "-O1", "-g", "-fsanitize=thread", "-pthread",
                               SOURCE / "CommandFenceBridge.c", SOURCE / "CommandFenceBridgeTests.c", "-o", stress])
        stress_report = json.loads(run("stress-tsan", [stress]))
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
        run("ios26-typecheck", ["xcrun", "swiftc", "-typecheck", *common, "-target", "arm64-apple-ios26.0-simulator", "-sdk", sdk, *sources])
        allocated = sum(p.stat().st_size for p in scratch.rglob("*") if p.is_file())
        scratch_path = str(scratch)
    for item in revisions:
        if hashlib.sha256((ROOT / item["path"]).read_bytes()).hexdigest() != item["sha256"]:
            raise RuntimeError("Source changed during verification: " + item["path"])
    summary = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(), checks=checks,
        cases=len(report["cases"]), policy_checks=report["checks"], stress=stress_report,
        maximum_sample_error=max(x["maximumSampleError"] for x in report["cases"]),
        scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
        removed_scratch_logical_bytes=allocated, free_before=free_before, free_after=shutil.disk_usage(ROOT).free)
    (evidence / "verification-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
