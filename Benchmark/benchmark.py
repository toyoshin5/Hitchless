#!/usr/bin/env python3
"""Records the benchmark app on a device with Instruments and prints the hitch table.

    python3 benchmark.py --device <UDID> --bundle-id <bundle id>   record, then print the table
    python3 benchmark.py --analyze results                         print the table for existing traces
"""

import argparse
import datetime
import json
import math
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

MODES = {
    "hitchless": "Hitchless",
    "flow": "UICollectionView + FlowLayout",
    "swiftui": "ScrollView + LazyVStack",
    "compositional": "UICollectionView + CompositionalLayout",
}
ATTEMPTS = 3
# Between two approaches the app waits for the list to settle and rests
SECONDS_BETWEEN_RUNS = 4.2


# Recording


def record(device: str, bundle_id: str, modes: list[str], trace: Path, app_arguments: list[str], seconds: float) -> None:
    """Records one launch, in which the app shows the approaches one after another."""
    if trace.exists():
        shutil.rmtree(trace)
    time_limit = math.ceil(6 + len(modes) * (seconds + SECONDS_BETWEEN_RUNS))
    process = subprocess.Popen(
        ["xcrun", "xctrace", "record", "--instrument", "Hitches", "--instrument", "Display",
         "--instrument", "Thermal State", "--device", device,
         "--time-limit", f"{time_limit}s", "--output", str(trace), "--launch", "--", bundle_id,
         "--modes", ",".join(modes), *app_arguments],
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    lines = []
    for line in process.stdout:
        lines.append(line)
        # xctrace sometimes does not exit after saving
        if "Output file saved as" in line:
            time.sleep(2)
            process.terminate()
            break
    else:
        raise SystemExit("Recording failed:\n" + "".join(lines[-5:]))
    runs = trace.with_suffix(".json")
    copied = subprocess.run(
        ["xcrun", "devicectl", "device", "copy", "from", "--device", device, "--domain-type", "appDataContainer",
         "--domain-identifier", bundle_id, "--source", "Documents/runs.json", "--destination", str(runs)],
        capture_output=True, text=True,
    )
    if copied.returncode or len(json.loads(runs.read_text())) < len(modes):
        raise SystemExit("The app did not finish scrolling. Was the device unlocked?\n" + copied.stderr)


# Analysis


def export(trace: Path, *arguments: str) -> ET.Element:
    command = ["xcrun", "xctrace", "export", "--input", str(trace), *arguments]
    return ET.fromstring(subprocess.run(command, capture_output=True, text=True, check=True).stdout)


def table(trace: Path, schema: str) -> list[dict[str, ET.Element]]:
    """The rows of a table in the trace, by column. If a column repeats, the first one is used."""
    root = export(trace, "--xpath", f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]')
    # Repeated values are written once and referred to by id
    by_id = {element.get("id"): element for element in root.iter() if element.get("id")}
    rows = []
    for row in root.iter("row"):
        columns = {}
        for column in row:
            columns.setdefault(column.tag, by_id.get(column.get("ref"), column))
        rows.append(columns)
    return rows


class IncompleteTrace(Exception):
    pass


def analyze(trace: Path) -> list[dict]:
    """The measured runs of a trace. The first run is left out, because it includes the start of the app."""
    with ThreadPoolExecutor() as pool:
        contents = pool.submit(export, trace, "--toc")
        hitch_rows = pool.submit(table, trace, "hitches")
        surface_rows = pool.submit(table, trace, "displayed-surfaces-interval")
        thermal_rows = pool.submit(table, trace, "device-thermal-state-intervals")
        trace_start = datetime.datetime.fromisoformat(contents.result().findtext(".//summary/start-date").strip()).timestamp()
    hitches = [(float(row["start-time"].text) / 1e9, float(row["duration"].text) / 1e6) for row in hitch_rows.result()]
    frames = [float(row["start-time"].text) / 1e9 for row in surface_rows.result()]
    thermal = {row["thermal-state"].get("fmt") for row in thermal_rows.result() if "thermal-state" in row}

    runs = []
    for run in json.loads(trace.with_suffix(".json").read_text())[1:]:
        measurement = run["measurement"]
        # In seconds from the start of the trace
        start, end = measurement["start"] - trace_start, measurement["end"] - trace_start
        frame_count = sum(start <= at <= end for at in frames)
        # xctrace sometimes saves a trace without the scrolling, which would count as a run without hitches
        if frame_count < (end - start) * 30:
            raise IncompleteTrace(f"{trace.name} has only {frame_count} frames of a run, so it is incomplete.")
        # Hitch time in every one-second window, moved in 50 ms steps
        windows = []
        at = start
        while at + 1 <= end + 1e-6:
            windows.append(sum(length for begin, length in hitches if at <= begin < at + 1))
            at += 0.05
        runs.append({
            "mode": run["mode"],
            "seconds": end - start,
            "distance": measurement["distance"],
            "hitches": [length for at, length in hitches if start <= at <= end],
            "windows": windows,
            "frames": frame_count,
            "thermal": thermal,
        })
    return runs


def record_complete(device: str, bundle_id: str, modes: list[str], trace: Path, app_arguments: list[str], seconds: float) -> None:
    for _ in range(ATTEMPTS):
        record(device, bundle_id, modes, trace, app_arguments, seconds)
        try:
            analyze(trace)
            return
        except IncompleteTrace as error:
            print(f"{error} Recording again.", flush=True)
    raise SystemExit(f"{ATTEMPTS} recordings in a row were incomplete.")


def percentile(values: list[float], fraction: float) -> float:
    ordered = sorted(values)
    position = (len(ordered) - 1) * fraction
    low, high = math.floor(position), math.ceil(position)
    return ordered[low] + (ordered[high] - ordered[low]) * (position - low)


def print_table(directory: Path) -> None:
    print("| Approach | Average (ms/s) | P90 (ms/s) | P99 (ms/s) | Longest hitch (ms) | Average fps | Scroll speed (pt/s) |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    all_runs = [run for trace in sorted(directory.glob("round*.trace")) for run in analyze(trace)]
    for mode, name in MODES.items():
        runs = [run for run in all_runs if run["mode"] == mode]
        if not runs:
            continue
        seconds = sum(run["seconds"] for run in runs)
        hitches = [length for run in runs for length in run["hitches"]]
        windows = [rate for run in runs for rate in run["windows"]]
        print(f"| {name} | {sum(hitches) / seconds:.1f} | {percentile(windows, 0.9):.1f} | {percentile(windows, 0.99):.1f} "
              f"| {max(hitches, default=0):.2f} | {sum(run['frames'] for run in runs) / seconds:.1f} "
              f"| {sum(run['distance'] for run in runs) / seconds:,.0f} |", flush=True)
    thermal = set().union(*(run["thermal"] for run in all_runs))
    print("\nThermal state:", ", ".join(sorted(thermal)) or "unknown")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--device", help="UDID of the device, shown by `xcrun xctrace list devices`")
    parser.add_argument("--bundle-id", help="the bundle identifier you built the benchmark app with")
    parser.add_argument("--rounds", type=int, default=3, help="runs per approach (default: 3)")
    parser.add_argument("--output", type=Path, default=Path(__file__).parent / "results", help="where to save the traces")
    parser.add_argument("--analyze", type=Path, metavar="DIRECTORY", help="skip recording and read the traces in a directory")
    parser.add_argument("--flicks", type=int, default=6, help="flicks per run (default: 6)")
    parser.add_argument("--flick-interval", type=float, default=0.5, help="seconds from one flick to the next (default: 0.5)")
    parser.add_argument("--flick-duration", type=float, default=0.03, help="seconds the finger takes for 330 pt (default: 0.03)")
    options = parser.parse_args()
    if options.analyze:
        print_table(options.analyze)
        return
    if not (options.device and options.bundle_id):
        parser.error("--device and --bundle-id are required to record")

    options.output.mkdir(parents=True, exist_ok=True)
    app_arguments = ["--flicks", str(options.flicks), "--flick-interval", str(options.flick_interval),
                     "--flick-duration", str(options.flick_duration)]
    modes = list(MODES)
    for index in range(options.rounds):
        # Change the order every round, so that no approach always runs on a warmer device
        order = modes[index % len(modes):] + modes[:index % len(modes)]
        print(f"Round {index + 1}: {', '.join(MODES[mode] for mode in order)}", flush=True)
        # The first run is not counted
        record_complete(options.device, options.bundle_id, order[-1:] + order, options.output / f"round{index + 1}.trace",
                        app_arguments, options.flicks * options.flick_interval)
        time.sleep(3)
    print_table(options.output)


if __name__ == "__main__":
    main()
