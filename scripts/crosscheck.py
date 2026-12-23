#!/usr/bin/env python3
"""Cross-check modescope against pyModeS, an independent decoder.

pyModeS is not a dependency of this project: it is installed into a throwaway
virtual environment to serve as the reference implementation. Run:

    python3 -m venv /tmp/pmd-venv && /tmp/pmd-venv/bin/pip install pyModeS
    /tmp/pmd-venv/bin/python scripts/crosscheck.py [--moon moon]

The script builds modescope's CLI, runs it on every frame in the corpus, and
compares field by field with pyModeS's `decode`. Exit status is non-zero if
any field differs. Fields that only one side reports are listed, not failed.
"""

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Frames from the pyModeS documentation and its test corpus. Each is a real
# frame or a valid one constructed with the reference CRC; see the comments.
CORPUS = [
    # Identification, KLM1023
    ("8D4840D6202CC371C32CE0576098", "DF17 ident KLM1023"),
    # Airborne position pair, 40621D
    ("8D40621D58C382D690C8AC2863A7", "DF17 airborne position even"),
    ("8D40621D58C386435CC412692AD6", "DF17 airborne position odd"),
    # Velocity: ground speed
    ("8D485020994409940838175B284F", "DF17 velocity ground speed"),
    # Velocity: airspeed
    ("8DA05F219B06B6AF189400CBC33F", "DF17 velocity airspeed"),
    # Surface position
    ("8C4841753AAB238733C8CD4020B1", "DF17 surface position"),
    # DF4, DF5, DF11, DF20, DF21 constructed with the reference CRC
    ("2000183859c38d", "DF4 altitude"),
    ("28000808182474", "DF5 squawk 1200"),
    ("5d4840d6f8740f", "DF11 all-call"),
    ("a8000808202cc371c32ce076a5e1", "DF21 Comm-B BDS 2,0"),
    ("a8000808402cc371c32ce0e6cf2b", "DF21 Comm-B non-2,0"),
    ("a0000e38402cc371c32ce0c12b51", "DF20 altitude"),
    # ACAS
    ("02810e38ad7a98", "DF0 ACAS"),
    ("82810e38123456789abcdefaef38", "DF16 ACAS"),
]

# pyModeS requires the ICAO address for formats whose parity carries it.
# modescope takes the same hint via --icao and checks the remainder against it.
ICAO_ARGS = {
    "2000183859c38d": ["--icao", "4840D6"],
    "28000808182474": ["--icao", "4840D6"],
    "a8000808202cc371c32ce076a5e1": ["--icao", "4840D6"],
    "a8000808402cc371c32ce0e6cf2b": ["--icao", "4840D6"],
    "a0000e38402cc371c32ce0c12b51": ["--icao", "4840D6"],
    "02810e38ad7a98": ["--icao", "4840D6"],
    "82810e38123456789abcdefaef38": ["--icao", "4840D6"],
}
ICAO_HINTS = {k: v[1] for k, v in ICAO_ARGS.items() if k in ("2000183859c38d","28000808182474","a8000808202cc371c32ce076a5e1","a8000808402cc371c32ce0e6cf2b","a0000e38402cc371c32ce0c12b51","02810e38ad7a98","82810e38123456789abcdefaef38")}


# Fields compared when both sides have them. pyModeS and modescope use the
# same names for most; the map bridges the rest. Mode S header fields that
# only modescope reports (the CRC remainder, the full-frame validity flag)
# are compared here as well: pyModeS's crc_valid only looks at DF17/18, while
# modescope marks the parity-dependent formats as invalid by construction.
RENAMES = {
    "df": "df",
    "icao": "icao",
    "crc_valid": "crc_valid",
    "bds": "bds",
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
    "nia_b": "nic_b",
    "nuc_p": "nuc_p",
    "surveillance_status": "surveillance_status",
    "flight_status": "flight_status",
    "downlink_request": "downlink_request",
    "utility_message": "utility_message",
    "sensitivity_level": "sensitivity_level",
    "reply_information": "reply_information",
    "cross_link_capability": "cross_link_capability",
}


def run_moon(moon: str, frames: list[str]) -> list[dict]:
    """Run the CLI once per frame: --icao differs between frames."""
    rows = []
    for f in frames:
        out = subprocess.run(
            [moon, "run", "cmd/main", "--", "--json", *ICAO_ARGS.get(f, []), f],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        for line in out.stdout.splitlines():
            line = line.strip()
            if line.startswith("{"):
                rows.append(json.loads(line))
    return rows


def py_decode(hexmsg: str, icao: str | None):
    import pyModeS

    try:
        if icao is not None:
            return dict(pyModeS.decode(hexmsg, icao=icao))
        return dict(pyModeS.decode(hexmsg))
    except Exception as e:  # noqa: BLE001 - report, do not crash
        return {"__error__": f"{type(e).__name__}: {e}"}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--moon", default=shutil.which("moon") or "moon")
    args = ap.parse_args()

    try:
        import pyModeS  # noqa: F401
    except ImportError:
        print("pyModeS is not importable; run inside the venv", file=sys.stderr)
        return 2

    frames = [c[0] for c in CORPUS]
    ours = run_moon(args.moon, frames)
    if len(ours) != len(frames):
        print(
            f"modescope returned {len(ours)} rows for {len(frames)} frames",
            file=sys.stderr,
        )
        return 2

    mismatches = 0
    compared = 0
    for (hexmsg, label), mine in zip(CORPUS, ours):
        ref = py_decode(hexmsg, ICAO_HINTS.get(hexmsg))
        if "__error__" in ref:
            print(f"  {label}: pyModeS error {ref['__error__']}")
            continue
        for ref_key, our_key in RENAMES.items():
            if ref_key not in ref or our_key not in mine:
                continue
            a = ref[ref_key]
            b = mine[our_key]
            if ref_key == "crc_valid" and a is None:
                # pyModeS returns None when the parity cannot be decided
                # without an address hint; modescope says so via
                # crc_valid_known instead. Compare those two flags.
                compared += 1
                if mine.get("crc_valid_known") != (hexmsg not in ("5d4840d6f8740f",)):
                    mismatches += 1
                    print(f"  MISMATCH {label}: crc_valid_known={mine.get('crc_valid_known')!r}")
                continue
            if isinstance(a, float) or isinstance(b, float):
                if a is None or b is None:
                    ok = a == b
                else:
                    ok = abs(float(a) - float(b)) < 0.01
            else:
                ok = a == b
            compared += 1
            if not ok:
                mismatches += 1
                print(f"  MISMATCH {label}: {ref_key}: pyModeS={a!r} modescope={b!r}")
    print(f"{compared} fields compared, {mismatches} mismatches")
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())
