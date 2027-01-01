#!/usr/bin/env python3
"""Confirmed offline output -> real HistoryRecorder/SQLite; bounded owned scratch."""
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
HISTORY = ROOT / "Packages/ClickWheelKit/Sources/ClickWheelUI"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence", type=pathlib.Path, default=ROOT / ".agent/evidence/history-delivery")
    args = parser.parse_args()
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    free_before = shutil.disk_usage(ROOT).free
    if free_before < 2 * 1024**3:
        raise SystemExit("Less than 2 GiB free; no compilation started")
    sources = [SOURCE / name for name in ["PCMStream.swift", "EngineAdapterProbe.swift", "PassFrameDomain.swift",
        "PassCheckpoint.swift", "PassPCMReader.swift", "CommandFenceHarness.swift", "ConfirmedHistoryDelivery.swift",
        "HistoryDeliveryProbe.swift"]]
    sources += [HISTORY / name for name in ["TransportTransition.swift", "History.swift", "HistoryDatabase.swift",
        "HistoryStore.swift", "HistoryRecorder.swift", "MediaDeletionIntent.swift"]]
    paths = sources + [SOURCE / name for name in ["RenderProbeBridge.c", "RenderProbeBridge.h",
        "CommandFenceBridge.c", "CommandFenceBridge.h", "run_history_delivery_probe.py"]]
    revisions = [dict(path=str(p.relative_to(ROOT)), sha256=hashlib.sha256(p.read_bytes()).hexdigest()) for p in paths]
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
            raise RuntimeError(name + " failed: " + result.stderr.decode(errors="replace")[-7000:])
        return result.stdout

    with tempfile.TemporaryDirectory(prefix="klang-history-delivery-") as temporary:
        scratch = pathlib.Path(temporary)
        objects = []
        for name in ["RenderProbeBridge", "CommandFenceBridge"]:
            obj = scratch / (name + ".o")
            run(name + "-compile", ["xcrun", "clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
                "-c", SOURCE / (name + ".c"), "-o", obj])
            objects.append(obj)
        common = ["-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete", "-warnings-as-errors",
            "-module-cache-path", scratch / "module-cache", "-D", "COMMAND_FENCE_PROBE",
            "-import-objc-header", SOURCE / "CommandFenceBridge.h"]
        binary = scratch / "history-delivery-probe"
        run("probe-compile", ["xcrun", "swiftc", *common, *sources, *objects, "-o", binary])
        report = json.loads(run("history-delivery", [binary]))
        (evidence / "delivery-report.json").write_text(json.dumps(report, indent=2) + "\n")
        output = run("negative-durable", [binary, "--inject-early-durable"], expected=1)
        error = (evidence / "negative-durable.stderr.log").read_text()
        if output or 'HistoryDeliveryProbe failed: check("durable advanced without commit receipt")' not in error:
            raise RuntimeError("Negative control did not detect premature durable acceptance")
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
        run("ios26-typecheck", ["xcrun", "swiftc", "-typecheck", *common,
            "-target", "arm64-apple-ios26.0-simulator", "-sdk", sdk, *sources])
        allocated = sum(p.stat().st_size for p in scratch.rglob("*") if p.is_file())
        scratch_path = str(scratch)
    for item in revisions:
        if hashlib.sha256((ROOT / item["path"]).read_bytes()).hexdigest() != item["sha256"]:
            raise RuntimeError("Source changed during verification: " + item["path"])
    summary = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(), checks=checks,
        policy_cases=len(report), scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
        removed_scratch_logical_bytes=allocated, free_before=free_before, free_after=shutil.disk_usage(ROOT).free)
    (evidence / "verification-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
