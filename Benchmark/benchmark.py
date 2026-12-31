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
TIME_LIMIT = 16
ATTEMPTS = 3


# Recording


def record(device: str, bundle_id: str, mode: str, trace: Path, app_arguments: list[str]) -> None:
    if trace.exists():
        shutil.rmtree(trace)
    process = subprocess.Popen(
        ["xcrun", "xctrace", "record", "--instrument", "Hitches", "--instrument", "Display",
         "--instrument", "Thermal State", "--device", device,
         "--time-limit", f"{TIME_LIMIT}s", "--output", str(trace), "--launch", "--", bundle_id,
         "--mode", mode, *app_arguments],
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
    copied = subprocess.run(
        ["xcrun", "devicectl", "device", "copy", "from", "--device", device, "--domain-type", "appDataContainer",
         "--domain-identifier", bundle_id, "--source", "Documents/interval.json",
         "--destination", str(trace.with_suffix(".json"))],
        capture_output=True, text=True,
    )
    if copied.returncode:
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


def measured_interval(trace: Path) -> tuple[float, float, float]:
    """When the measured part starts and ends, in seconds from the start of the trace, and the distance scrolled."""
    started = export(trace, "--toc").findtext(".//summary/start-date")
    offset = datetime.datetime.fromisoformat(started.strip()).timestamp()
    interval = json.loads(trace.with_suffix(".json").read_text())
    return interval["start"] - offset, interval["end"] - offset, interval["distance"]


def analyze(trace: Path) -> dict:
    with ThreadPoolExecutor() as pool:
        interval = pool.submit(measured_interval, trace)
        hitch_rows = pool.submit(table, trace, "hitches")
        surface_rows = pool.submit(table, trace, "displayed-surfaces-interval")
        thermal_rows = pool.submit(table, trace, "device-thermal-state-intervals")
        start, end, distance = interval.result()

    def started_in_interval(rows: list[dict]) -> list[tuple[float, dict]]:
        timed = [(float(row["start-time"].text) / 1e9, row) for row in rows]
        return [(at, row) for at, row in timed if start <= at <= end]

    hitches = [(at, float(row["duration"].text) / 1e6) for at, row in started_in_interval(hitch_rows.result())]
    frames = len(started_in_interval(surface_rows.result()))
    # xctrace sometimes saves a trace without the scrolling, which would count as a run without hitches
    if frames < (end - start) * 30:
        raise IncompleteTrace(f"{trace.name} has only {frames} frames, so it is incomplete.")
    # Hitch time in every one-second window, moved in 50 ms steps
    windows = []
    at = start
    while at + 1 <= end + 1e-6:
        windows.append(sum(length for begin, length in hitches if at <= begin < at + 1))
        at += 0.05
    return {
        "seconds": end - start,
        "distance": distance,
        "hitches": [length for _, length in hitches],
        "windows": windows,
        "frames": frames,
        "thermal": {row["thermal-state"].get("fmt") for row in thermal_rows.result() if "thermal-state" in row},
    }


def record_complete(device: str, bundle_id: str, mode: str, trace: Path, app_arguments: list[str]) -> None:
    for _ in range(ATTEMPTS):
        record(device, bundle_id, mode, trace, app_arguments)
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
    thermal = set()
    for mode, name in MODES.items():
        runs = [analyze(trace) for trace in sorted(directory.glob(f"{mode}_run*.trace"))]
        if not runs:
            continue
        seconds = sum(run["seconds"] for run in runs)
        hitches = [length for run in runs for length in run["hitches"]]
        windows = [rate for run in runs for rate in run["windows"]]
        thermal.update(*(run["thermal"] for run in runs))
        print(f"| {name} | {sum(hitches) / seconds:.1f} | {percentile(windows, 0.9):.1f} | {percentile(windows, 0.99):.1f} "
              f"| {max(hitches, default=0):.2f} | {sum(run['frames'] for run in runs) / seconds:.1f} "
              f"| {sum(run['distance'] for run in runs) / seconds:,.0f} |", flush=True)
    print("\nThermal state:", ", ".join(sorted(thermal)) or "unknown")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--device", help="UDID of the device, shown by `xcrun xctrace list devices`")
    parser.add_argument("--bundle-id", help="the bundle identifier you built the benchmark app with")
    parser.add_argument("--rounds", type=int, default=3, help="runs per approach (default: 3)")
    parser.add_argument("--output", type=Path, default=Path(__file__).parent / "results", help="where to save the traces")
    parser.add_argument("--analyze", type=Path, metavar="DIRECTORY", help="skip recording and read the traces in a directory")
    parser.add_argument("--replies", type=int, default=8, help="replies under every post, 0 for plain posts (default: 8)")
    parser.add_argument("--flick-duration", type=float, default=0.03, help="seconds the finger takes for 330 pt (default: 0.03)")
    options = parser.parse_args()
    if options.analyze:
        print_table(options.analyze)
        return
    if not (options.device and options.bundle_id):
        parser.error("--device and --bundle-id are required to record")

    options.output.mkdir(parents=True, exist_ok=True)
    app_arguments = ["--replies", str(options.replies), "--flick-duration", str(options.flick_duration)]
    modes = list(MODES)
    for number in range(options.rounds):
        # Change the order every round, so that no approach always runs on a warmer device
        for mode in modes[number % len(modes):] + modes[:number % len(modes)]:
            print(f"Round {number + 1}: {MODES[mode]}", flush=True)
            record_complete(options.device, options.bundle_id, mode, options.output / f"{mode}_run{number + 1}.trace", app_arguments)
            time.sleep(3)
    print_table(options.output)


if __name__ == "__main__":
    main()
