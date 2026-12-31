#!/usr/bin/env python3
"""Run the isolated probe with bounded temporary outputs and durable primary logs."""
import argparse
import datetime
import json
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Verification/AudioFoundation"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence", type=pathlib.Path,
                        default=ROOT / ".agent/evidence/engine-adapter")
    args = parser.parse_args()
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    free_before = shutil.disk_usage(ROOT).free
    if free_before < 2 * 1024**3:
        raise SystemExit("Less than 2 GiB free; no compilation started")
    checks = []

    def run(name, command, expected=0):
        print(name, flush=True)
        started = datetime.datetime.now(datetime.timezone.utc).isoformat()
        result = subprocess.run([str(x) for x in command], cwd=ROOT,
                                capture_output=True, timeout=180)
        (evidence / (name + ".stdout.log")).write_bytes(result.stdout)
        (evidence / (name + ".stderr.log")).write_bytes(result.stderr)
        record = dict(command=[str(x) for x in command], cwd=str(ROOT),
                      started_at_utc=started, exit_code=result.returncode,
                      expected_exit_code=expected,
                      stdout=name + ".stdout.log", stderr=name + ".stderr.log")
        (evidence / (name + ".json")).write_text(json.dumps(record, indent=2) + "\n")
        checks.append(record | dict(name=name))
        if result.returncode != expected:
            raise RuntimeError(name + " failed: " + result.stderr.decode(errors="replace")[-5000:])
        return result.stdout

    # The only removed path is this invocation's newly created temporary directory.
    with tempfile.TemporaryDirectory(prefix="klang-engine-probe-") as temporary:
        temporary = pathlib.Path(temporary)
        module_cache = temporary / "module-cache"
        bridge = temporary / "bridge.o"
        binary = temporary / "engine-probe"
        run("bridge-compile", ["xcrun", "clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
                               "-c", SOURCE / "RenderProbeBridge.c", "-o", bridge])
        common = ["-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete",
                  "-warnings-as-errors", "-module-cache-path", module_cache,
                  "-import-objc-header", SOURCE / "RenderProbeBridge.h"]
        sources = [SOURCE / "PCMStream.swift", SOURCE / "EngineAdapterProbe.swift"]
        run("probe-compile", ["xcrun", "swiftc", *common, *sources, bridge, "-o", binary])
        stress = temporary / "bridge-stress"
        run("bridge-stress-compile", ["xcrun", "clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
            "-O1", "-g", "-fsanitize=thread", "-pthread", SOURCE / "RenderProbeBridge.c",
            SOURCE / "RenderProbeBridgeTests.c", "-o", stress])
        run("bridge-stress-tsan", [stress])
        report = json.loads(run("render", [binary]))
        (evidence / "render-report.json").write_text(json.dumps(report, indent=2) + "\n")
        negative = run("negative-gap", [binary, "--inject-gap"], expected=1)
        if negative:
            raise RuntimeError("Negative control unexpectedly produced a success report")
        negative_error = (evidence / "negative-gap.stderr.log").read_text()
        if 'EngineAdapterProbe failed: check("sample mismatch ' not in negative_error:
            raise RuntimeError("Negative control did not fail at the specific PCM sample comparison")
        run("same-format-regression", ["xcrun", "swift", "-swift-version", "6",
            "-strict-concurrency=complete", "-warnings-as-errors", "-module-cache-path", module_cache,
            SOURCE / "SeamProbe.swift"])
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
        run("ios26-typecheck", ["xcrun", "swiftc", "-typecheck", *common,
            "-target", "arm64-apple-ios26.0-simulator", "-sdk", sdk, *sources])
        allocated = sum(p.stat().st_size for p in temporary.rglob("*") if p.is_file())
        scratch_path = str(temporary)
    summary = dict(at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                   scope="Isolated offline probe, no production Playback, user media or audio device",
                   checks=[dict(name=x["name"], exit_code=x["exit_code"]) for x in checks],
                   render_cases=len(report["renders"]), observation_checks=report["checks"],
                   maximum_sample_error=max(x["maximumSampleError"] for x in report["renders"]),
                   mp3_fixture_status=report["mp3FixtureStatus"],
                   scratch_path=scratch_path, scratch_removed=not pathlib.Path(scratch_path).exists(),
                   removed_scratch_logical_bytes=allocated, free_before=free_before,
                   free_after=shutil.disk_usage(ROOT).free)
    (evidence / "verification-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
