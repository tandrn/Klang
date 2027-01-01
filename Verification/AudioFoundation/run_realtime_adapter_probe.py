#!/usr/bin/env python3
"""Isolated realtime manual engine, bounded confirmed receipts and serial owner."""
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
    parser.add_argument("--evidence", type=pathlib.Path, default=ROOT / ".agent/evidence/realtime-adapter/probe")
    args = parser.parse_args()
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    free_before = shutil.disk_usage(ROOT).free
    if free_before < 2 * 1024**3:
        raise SystemExit("Less than 2 GiB free; no compilation started")
    swift = [SOURCE / name for name in ["PCMStream.swift", "EngineAdapterProbe.swift", "PassFrameDomain.swift",
        "PassCheckpoint.swift", "PassPCMReader.swift", "RealtimeTransportOwner.swift", "RealtimeAdapterProbe.swift"]]
    names = ["RenderProbeBridge.c", "RenderProbeBridge.h", "CommandFenceBridge.c", "CommandFenceBridge.h",
        "RealtimeRenderBridge.c", "RealtimeRenderBridge.h", "RealtimeRenderBridgeTests.c", "RealtimeEngineHost.m",
        "RealtimeEngineHost.h", "RealtimeTestDriver.c", "RealtimeTestDriver.h", "RealtimeProbeImports.h",
        "run_realtime_adapter_probe.py"]
    paths = swift + [SOURCE / name for name in names] + [ROOT / "Packages/ClickWheelKit/Sources/ClickWheelUI/History.swift"]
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

    with tempfile.TemporaryDirectory(prefix="klang-realtime-adapter-") as temporary:
        scratch = pathlib.Path(temporary)
        flags = ["-std=c11", "-Wall", "-Wextra", "-Werror"]
        c_tests = [SOURCE / n for n in ["CommandFenceBridge.c", "RealtimeRenderBridge.c", "RealtimeRenderBridgeTests.c"]]
        test = scratch / "bridge-tests"
        run("bridge-tests-compile", ["xcrun", "clang", *flags, "-O1", "-g", "-fsanitize=thread", "-pthread", *c_tests, "-o", test])
        stress = json.loads(run("bridge-tests-tsan", [test]))
        negative = scratch / "negative"
        run("negative-compile", ["xcrun", "clang", *flags, "-D", "KLANG_REALTIME_NEGATIVE_ACCEPT_FAILED_OUTPUT",
            *c_tests, "-o", negative])
        output = run("negative-confirmation", [negative], expected=1)
        if output or "RealtimeBridge check failed: failed output confirmed command" not in (evidence / "negative-confirmation.stderr.log").read_text():
            raise RuntimeError("Negative control did not detect false engine-output confirmation")
        partial = scratch / "negative-partial"
        run("negative-partial-compile", ["xcrun", "clang", *flags, "-D", "KLANG_REALTIME_NEGATIVE_PARTIAL_CLEANUP",
            *c_tests, "-o", partial])
        output = run("negative-partial", [partial], expected=1)
        if output or "RealtimeBridge check failed: failed output left nonzero samples" not in (evidence / "negative-partial.stderr.log").read_text():
            raise RuntimeError("Negative control did not detect partial-buffer stale tail")
        objects = []
        for name in ["RenderProbeBridge", "CommandFenceBridge", "RealtimeRenderBridge", "RealtimeTestDriver"]:
            obj = scratch / (name + ".o")
            run(name + "-compile", ["xcrun", "clang", *flags, "-O1", "-g", "-fsanitize=thread", "-c", SOURCE / (name + ".c"), "-o", obj])
            objects.append(obj)
        host = scratch / "RealtimeEngineHost.o"
        run("host-compile", ["xcrun", "clang", *flags, "-O1", "-g", "-fsanitize=thread", "-fblocks", "-fno-objc-arc", "-target", "arm64-apple-macos14.0",
            "-c", SOURCE / "RealtimeEngineHost.m", "-o", host])
        objects.append(host)
        common = ["-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete", "-warnings-as-errors",
            "-module-cache-path", scratch / "module-cache", "-D", "COMMAND_FENCE_PROBE", "-import-objc-header", SOURCE / "RealtimeProbeImports.h"]
        # PassFrameDomain uses the portable History model, not the app's media or settings.
        inputs = swift + [ROOT / "Packages/ClickWheelKit/Sources/ClickWheelUI/History.swift"]
        binary = scratch / "realtime-probe"
        run("probe-compile", ["xcrun", "swiftc", *common, "-sanitize=thread", *inputs, *objects, "-framework", "AVFAudio", "-framework", "Foundation", "-o", binary])
        report = json.loads(run("realtime-adapter", [binary]))
        (evidence / "realtime-report.json").write_text(json.dumps(report, indent=2) + "\n")
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
        for name in ["CommandFenceBridge.c", "RealtimeRenderBridge.c", "RealtimeTestDriver.c", "RealtimeEngineHost.m"]:
            language = ["-fblocks", "-fno-objc-arc"] if name.endswith(".m") else []
            run("ios26-" + name.replace(".", "-") + "-compile", ["xcrun", "clang", *flags, *language,
                "-target", "arm64-apple-ios26.0-simulator", "-isysroot", sdk, "-c", SOURCE / name,
                "-o", scratch / (name + ".ios.o")])
        run("ios26-typecheck", ["xcrun", "swiftc", "-typecheck", *common,
            "-target", "arm64-apple-ios26.0-simulator", "-sdk", sdk, *inputs])
        allocated = sum(p.stat().st_size for p in scratch.rglob("*") if p.is_file())
        scratch_path = str(scratch)
    for item in revisions:
        if hashlib.sha256((ROOT / item["path"]).read_bytes()).hexdigest() != item["sha256"]:
            raise RuntimeError("Source changed during verification: " + item["path"])
    summary = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(), checks=checks,
        policy_groups=len(report["checks"]), decoded_cases=len(report["decodes"]), stress=stress,
        maximum_sample_error=max(x["maximumSampleError"] for x in report["decodes"]),
        scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
        removed_scratch_logical_bytes=allocated, free_before=free_before, free_after=shutil.disk_usage(ROOT).free)
    (evidence / "verification-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps({k: v for k, v in summary.items() if k != "checks"}), flush=True)


if __name__ == "__main__":
    main()
