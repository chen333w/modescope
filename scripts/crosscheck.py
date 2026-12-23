#!/usr/bin/env python3
"""Cross-check modescope against pyModeS, an independent decoder.

pyModeS is not a dependency of this project: it is installed into a throwaway
virtual environment to serve as the reference implementation. Run:

    python3 -m venv /tmp/pmd-venv && /tmp/pmd-venv/bin/pip install pyModeS
    /tmp/pmd-venv/bin/python scripts/crosscheck.py [--moon moon]

By default the script compares a curated corpus of frames from the pyModeS
documentation and its test suite. With `--real-corpus DIR` it also decodes
pyModeS's shipped real-traffic samples (tests/data/sample_data_adsb.csv,
sample_data_commb_df20.csv, sample_data_commb_df21.csv), downloaded from the
pyModeS repository at run time (they are GPL-3.0 and are not committed here).

Exit status is non-zero if any field differs.
"""

import argparse
import csv
import json
import re
import shutil
import subprocess
import sys
import urllib.request
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Curated frames: from the pyModeS documentation and its test suite, plus
# valid DF4/5/11/20/21 frames constructed with the reference CRC.
CORPUS = [
    ("8D4840D6202CC371C32CE0576098", "DF17 ident KLM1023", None),
    ("8D40621D58C382D690C8AC2863A7", "DF17 airborne position even", None),
    ("8D40621D58C386435CC412692AD6", "DF17 airborne position odd", None),
    ("8D485020994409940838175B284F", "DF17 velocity ground speed", None),
    ("8DA05F219B06B6AF189400CBC33F", "DF17 velocity airspeed", None),
    ("8C4841753AAB238733C8CD4020B1", "DF17 surface position", None),
    ("2000183859c38d", "DF4 altitude", "4840D6"),
    ("28000808182474", "DF5 squawk 1200", "4840D6"),
    ("5d4840d6f8740f", "DF11 all-call", None),
    ("a8000808202cc371c32ce076a5e1", "DF21 Comm-B BDS 2,0", "4840D6"),
    ("a8000808402cc371c32ce0e6cf2b", "DF21 Comm-B non-2,0", "4840D6"),
    ("a0000e38402cc371c32ce0c12b51", "DF20 altitude", "4840D6"),
    ("02810e38ad7a98", "DF0 ACAS", "4840D6"),
    ("82810e38123456789abcdefaef38", "DF16 ACAS", "4840D6"),
]

# Fields compared when both sides report them. pyModeS and modescope use the
# same names for most; the map bridges the rest. `bds` is not compared: for
# Comm-B frames pyModeS guesses a register while modescope reports the raw
# MB format byte, and the two are different claims.
RENAMES = {
    "df": "df",
    "icao": "icao",
    "crc_valid": "crc_valid",
    "capability": "capability",
    "capability_text": "capability_text",
    "track_status": "track_status",
    "vr_source": "vr_source",
    "airspeed_type": "airspeed_type",
    "altitude": "altitude",
    "groundspeed": "groundspeed",
    "track": "track",
    "vertical_rate": "vertical_rate",
    "geo_minus_baro": "geo_minus_baro",
    "callsign": "callsign",
    "squawk": "squawk",
    "typecode": "typecode",
    "subtype": "subtype",
    "nac_v": "nac_v",
    "airspeed": "airspeed",
    "heading": "heading",
    "movement": "movement",
    "cpr_lat": "cpr_lat",
    "cpr_lon": "cpr_lon",
    "cpr_format": "cpr_format",
    "nic_b": "nic_b",
    "nuc_p": "nuc_p",
    "surveillance_status": "surveillance_status",
    "flight_status": "flight_status",
    "downlink_request": "downlink_request",
    "utility_message": "utility_message",
    "sensitivity_level": "sensitivity_level",
    "reply_information": "reply_information",
    "cross_link_capability": "cross_link_capability",
}

REAL_CORPORA = {
    "adsb": (
        "https://raw.githubusercontent.com/junzis/pyModeS/master/tests/data/sample_data_adsb.csv",
        "adsb",
    ),
    "df20": (
        "https://raw.githubusercontent.com/junzis/pyModeS/master/tests/data/sample_data_commb_df20.csv",
        "commb",
    ),
    "df21": (
        "https://raw.githubusercontent.com/junzis/pyModeS/master/tests/data/sample_data_commb_df21.csv",
        "commb",
    ),
}


def compare(a, b) -> bool:
    if isinstance(a, float) or isinstance(b, float):
        if a is None or b is None:
            return a == b
        return abs(float(a) - float(b)) < 0.01
    return a == b


def run_cli(moon: str, frames: list[tuple[str, str | None]]) -> list[dict]:
    """Decode (hex, icao_hint) pairs with the CLI in `--json` mode.

    Frames that need an address hint are run one by one; the rest go through
    a single `--file` invocation, because a feed of thousands of frames is
    the realistic input and starting a process per frame is not.
    """
    rows: dict[int, dict] = {}
    plain = [(i, h) for i, (h, icao) in enumerate(frames) if icao is None]
    hinted = [(i, h, icao) for i, (h, icao) in enumerate(frames) if icao]
    if plain:
        import tempfile

        with tempfile.NamedTemporaryFile("w", suffix=".hex", delete=False) as tf:
            tf.write("\n".join(h for _, h in plain) + "\n")
            feed_path = tf.name
        feed = subprocess.run(
            [moon, "run", "cmd/main", "--", "--json", "--file", feed_path],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        Path(feed_path).unlink(missing_ok=True)
        decoded = [
            json.loads(l)
            for l in feed.stdout.splitlines()
            if l.strip().startswith("{")
        ]
        if len(decoded) != len(plain):
            raise SystemExit(
                f"modescope returned {len(decoded)} rows for {len(plain)} feed frames"
            )
        for (i, _), row in zip(plain, decoded):
            rows[i] = row
    for i, hexmsg, icao in hinted:
        out = subprocess.run(
            [moon, "run", "cmd/main", "--", "--json", "--icao", icao, hexmsg],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        decoded = [
            json.loads(l)
            for l in out.stdout.splitlines()
            if l.strip().startswith("{")
        ]
        if len(decoded) != 1:
            raise SystemExit(f"--icao {icao} {hexmsg}: {len(decoded)} rows")
        rows[i] = decoded[0]
    return [rows[i] for i in range(len(frames))]


def py_decode(hexmsg: str, icao: str | None):
    import pyModeS

    try:
        if icao is not None:
            return dict(pyModeS.decode(hexmsg, icao=icao))
        return dict(pyModeS.decode(hexmsg))
    except Exception as e:  # noqa: BLE001 - report, do not crash
        return {"__error__": f"{type(e).__name__}: {e}"}


def check_curated(moon: str) -> tuple[int, int]:
    frames = [(c[0], c[2]) for c in CORPUS]
    ours = run_cli(moon, frames)
    if len(ours) != len(frames):
        raise SystemExit(
            f"modescope returned {len(ours)} rows for {len(frames)} frames"
        )
    mismatches = compared = 0
    for (hexmsg, label, icao), mine in zip(CORPUS, ours):
        ref = py_decode(hexmsg, icao)
        if "__error__" in ref:
            print(f"  {label}: pyModeS error {ref['__error__']}")
            continue
        for ref_key, our_key in RENAMES.items():
            if ref_key not in ref or our_key not in mine:
                continue
            a, b = ref[ref_key], mine[our_key]
            if ref_key == "crc_valid" and a is None:
                # pyModeS reports None when parity cannot be decided without
                # an address; modescope separates that into crc_valid_known.
                compared += 1
                if mine.get("crc_valid_known") != (hexmsg != "5d4840d6f8740f"):
                    mismatches += 1
                    print(
                        f"  MISMATCH {label}: crc_valid_known={mine.get('crc_valid_known')!r}"
                    )
                continue
            compared += 1
            if not compare(a, b):
                mismatches += 1
                print(
                    f"  MISMATCH {label}: {ref_key}: pyModeS={a!r} modescope={b!r}"
                )
    return compared, mismatches


def fetch(url: str, dest: Path) -> Path:
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        print(f"  downloading {dest.name}")
        with urllib.request.urlopen(url, timeout=60) as r:
            dest.write_bytes(r.read())
    return dest


def parse_real_csv(path: Path, kind: str) -> list[tuple[str, str | None]]:
    rows = []
    with path.open(encoding="utf-8-sig", newline="") as f:
        for row in csv.reader(f):
            if kind == "adsb":
                # time,"hex",icao,tc
                if len(row) < 3:
                    continue
                h = row[1].strip().strip('"')
                icao = None
            else:
                # time,icao,hex
                if len(row) < 3:
                    continue
                h = row[2].strip()
                icao = row[1].strip()
            if re.fullmatch(r"[0-9A-Fa-f]{14}|[0-9A-Fa-f]{28}", h):
                rows.append((h, icao))
    return rows


def check_real(moon: str, cache: Path) -> tuple[int, int]:
    import pyModeS

    compared = mismatches = 0
    per_field: Counter = Counter()
    for name, (url, kind) in REAL_CORPORA.items():
        path = fetch(url, cache / Path(url).name)
        rows = parse_real_csv(path, kind)
        # Feed the whole file through one process without address hints;
        # the address check is the crc remainder against the CSV ICAO column.
        ours = run_cli(moon, [(h, None) for h, _ in rows])
        if len(ours) != len(rows):
            raise SystemExit(
                f"{name}: modescope returned {len(ours)} rows for {len(rows)} frames"
            )
        local_compared = local_mismatch = 0
        addr_ok = addr_total = 0
        for (hexmsg, icao), mine in zip(rows, ours):
            if icao:
                addr_total += 1
                if str(mine.get("crc", "")).upper() == icao.upper():
                    addr_ok += 1
            # A reference failure is reported, never swallowed: a bare
            # `except: continue` once hid a NameError and the run printed
            # "0 fields compared, 0 mismatches" as if it had passed.
            try:
                ref = (
                    dict(pyModeS.decode(hexmsg, icao=icao))
                    if icao
                    else dict(pyModeS.decode(hexmsg))
                )
            except Exception as e:  # noqa: BLE001
                print(f"  {name} {hexmsg}: pyModeS error {type(e).__name__}: {e}")
                continue
            for ref_key, our_key in RENAMES.items():
                if ref_key not in ref or our_key not in mine:
                    continue
                # crc_valid on address-parity formats is a claim about the
                # hint, not a property of the frame; skip it in bulk runs.
                if ref_key in ("crc_valid", "icao"):
                    continue
                local_compared += 1
                per_field[ref_key] += 1
                if not compare(ref[ref_key], mine[our_key]):
                    local_mismatch += 1
                    if local_mismatch <= 5:
                        print(
                            f"  MISMATCH {name} {hexmsg}: {ref_key}: pyModeS={ref[ref_key]!r} modescope={mine[our_key]!r}"
                        )
        compared += local_compared
        mismatches += local_mismatch
        print(
            f"  {name}: {len(rows)} frames, {local_compared} fields compared, {local_mismatch} mismatches, addresses matching CSV {addr_ok}/{addr_total}"
        )
    top = ", ".join(f"{k}={v}" for k, v in per_field.most_common(12))
    print(f"  fields by name: {top}")
    return compared, mismatches


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--moon", default=shutil.which("moon") or "moon")
    ap.add_argument(
        "--real-corpus",
        metavar="DIR",
        help="also compare pyModeS's real-traffic samples, caching downloads in DIR",
    )
    args = ap.parse_args()

    try:
        import pyModeS  # noqa: F401
    except ImportError:
        print("pyModeS is not importable; run inside the venv", file=sys.stderr)
        return 2

    compared, mismatches = check_curated(args.moon)
    print(f"curated corpus: {compared} fields compared, {mismatches} mismatches")
    if args.real_corpus:
        c2, m2 = check_real(args.moon, Path(args.real_corpus))
        compared += c2
        mismatches += m2
    print(f"total: {compared} fields compared, {mismatches} mismatches")
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())
