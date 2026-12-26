# modescope

[![CI](https://github.com/chen333w/modescope/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/chen333w/modescope/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-chen333w%2Fmodescope-blue)](https://mooncakes.io/docs/chen333w/modescope)

Decodes Mode S / ADS-B transponder messages in pure MoonBit: the 24-bit CRC,
the downlink format header, Gillham and 25-foot altitude codes, squawk
codes, aircraft callsigns, and every ADS-B extended squitter the type code
selects — identification, airborne position, surface position and velocity —
including the Compact Position Reporting that turns a pair of frames into a
latitude and longitude.

Every aircraft that flies under IFR carries a Mode S transponder that
broadcasts 56- or 112-bit frames several times a second: DF17/18 extended
squitter for ADS-B, DF4/5 surveillance replies, DF11 all-call replies, DF20/21
Comm-B. A $25 USB dongle and `dump1090` give you those frames as hex text.
Decoding them today means running `dump1090 --raw` through a C binary, or
`pyModeS` inside a Python environment. This is a library that does it in
MoonBit, so the same code runs on the native, wasm and JavaScript backends with
no FFI and no external process.

```
$ moon add chen333w/modescope
```

## What it reads

- **Frame layer**: `Frame::parse` accepts a 14- or 28-hex-character frame,
  checks the length, reads the downlink format, and computes the CRC-24
  remainder. DF17/18 validate on their own (remainder zero); DF11 carries its
  address directly; DF0/4/5/16/20/21 carry address parity and validate against
  an address given to `Frame::parse_with_icao`. `crc_valid_known` separates
  "the parity is bad" from "the parity cannot be checked without the address".
- **Altitudes**: the 13-bit AC field of DF0/4/16/20 in both encodings — the
  25 ft linear Q=1 path and the 100 ft Gillham Gray code — and the 12-bit
  extended squitter field, barometric (TC 9-18) or GNSS metres (TC 20-22).
- **Squawk codes**: the 13-bit identity field of DF5/21, interleaved A/B/C/D
  pulses to four octal digits.
- **Callsigns**: the 6-bit alphabet of BDS 0,8 and BDS 2,0, with invalid slots
  preserved as `#`.
- **ADS-B payloads** (`decode_adsb`): TC 1-4 identification and category,
  TC 5-8 surface position with the movement-speed bins, TC 9-18/20-22 airborne
  position with surveillance status, NIC-B and NUCp, TC 19 airborne
  velocity in all four subtypes (ground speed and airspeed, vertical rate,
  GNSS-minus-barometric difference), TC 28 aircraft status (emergency state
  and squawk; ACAS resolution advisory broadcast), TC 29 target state and
  status (selected altitude and source, barometric setting, selected
  heading, autopilot/navigation modes, NACp/NICbaro/SIL), and TC 31
  operational status (ADS-B version, capability class and operational mode
  as raw 16-bit values, NIC supplement A, NACp, GVA, SIL, SIL supplement).
- **CPR**: the NL longitude-zone function from the closed-form expression, the
  airborne and surface even/odd pair decoders, and local decoding against a
  reference position. Both forms fold the longitude into [-180, 180), so a fix
  near the date line reads -174.57 rather than 185.43. A feed file resolves
  positions from frame pairs automatically.
- **Non-ADS-B formats**: DF0/16 ACAS replies (vertical status, cross-link,
  sensitivity, reply information, altitude, MV as raw hex), DF4/5 short
  surveillance replies (flight status, downlink request, utility message),
  DF11 all-call replies (capability field), DF20/21 Comm-B (altitude or
  squawk, BDS format byte, and the format-identified registers: BDS 1,0
  data link capability report, BDS 1,7 GICB capability map, BDS 2,0
  callsign, BDS 3,0 ACAS resolution advisory).

## Command line

```
$ moon run cmd/main -- 8D4840D6202CC371C32CE0576098
modescope: DF17 crc=true crc24=000000 ident callsign=KLM1023 category=0
$ moon run cmd/main -- 8D40621D58C382D690C8AC2863A7
modescope: DF17 crc=true crc24=000000 airborne alt=38000 ft cpr(93000,51372) odd=false
$ moon run cmd/main -- --json 8D485020994409940838175B284F
{"df":17,"icao":"485020","crc_valid":true,"crc_valid_known":true,"crc":"000000","bds":"0,9","subtype":1,"nac_v":0,"groundspeed":159,"track":182.8803775528476,"airspeed":null,"airspeed_type":null,"heading":null,"vr_source":"GNSS","vertical_rate":-832,"geo_minus_baro":550}
$ moon run cmd/main -- --file feed.hex
```

`--file` reads one hex frame per line, skipping blank lines and `#` comments,
and strips the `*...;` framing that `dump1090 --raw` writes. When both halves
of an airborne or surface CPR pair have been seen for the same ICAO address,
the resolved latitude and longitude are reported on the second frame.
`--ref lat,lon` resolves a single position frame against a known reference
(within 180 NM airborne, 45 NM surface): directly for a frame argument, and
for a frame in a feed when its pair is not complete yet. `--icao 4840D6`
supplies the address for the parity-dependent formats; it does not override
the address a DF17/18 frame carries itself.

Comm-B frames always report `mb_format_byte`, the top byte of the MB payload.
It is decoded as a register only for the format-identified registers (BDS 1,0,
1,7, 2,0, 3,0); for the heuristic registers 4,0/5,0/6,0 the same byte is
payload, and naming a register from it would be a guess this library does not
make.

## Library

```moonbit nocheck
let frame = @lib.Frame::parse("8D4840D6202CC371C32CE0576098")
match @lib.decode_adsb(frame) {
  @lib.Identification(id) => println(id.callsign)  // KLM1023
  _ => ()
}
```

`moon test` runs the unit vectors, which are the published KLM1023 and 40621D
frames plus the pyModeS reference values for them. `moon check --deny-warn`
passes with no warnings on native, wasm-gc and JavaScript.

## Cross-check

`scripts/crosscheck.py` decodes the same corpus with pyModeS, an independent
C-transcription-free Python decoder, and compares field by field. It is not a
dependency of the library. With a throwaway environment:

```
python3 -m venv /tmp/pmd-venv
/tmp/pmd-venv/bin/pip install pyModeS
/tmp/pmd-venv/bin/python scripts/crosscheck.py
```

The curated corpus covers every format the library decodes: DF17
identification, airborne position (even and odd), velocity (subtypes 1 and
3), surface position, aircraft status (emergency and ACAS RA broadcast),
target state and status, operational status; DF0, DF4, DF5, DF11, DF16, DF20,
DF21 including the Comm-B registers BDS 1,0, 1,7, 2,0 and 3,0. The comparison
found the one real bug this project has had so far: the CRC recurrence tested
`top ^ bit` instead of `top`, which is invisible on a self-consistent DF17
frame but recovers `D4D3CB` instead of the aircraft address from a DF4 parity
field. The fixed recurrence is pinned by `crc_wbtest.mbt`.

`--real-corpus DIR` additionally runs pyModeS's shipped real-traffic samples
(2000 ADS-B frames, 5000 DF20, 5000 DF21, downloaded at run time; they are
GPL-3.0 and not committed here). Against pyModeS 3.7 that compares 42,125
fields with zero mismatches on altitude, squawk, callsign, the register
classification and every ADS-B field. Three of the 5000 DF20 rows carry a CSV address column that does not
equal the frame's parity remainder, and pyModeS computes the same remainder
as this decoder; the three frames are a property of the sample data, not of
either decoder.

## Bounds

- No RF or demodulation: the input is a hex frame after demodulation.
- No Comm-B heuristic BDS inference: only the registers with a format
  identifier or fixed structure (BDS 1,0, 1,7, 2,0, 3,0) are decoded; the
  MB payload is otherwise exposed raw. Guessing BDS 4,0/5,0/6,0 from timing
  or heuristics is out of scope.
- TC 31's capability class and operational mode are raw 16-bit values: their
  sub-field layout varies by ADS-B version and subtype. TC 30 (operational
  status extension) and TC 23-27 are not decoded and come back as Reserved.
- No uplink interrogations (UF formats) and no DF24-31.
- CPR pair resolution does not enforce the 10-second pair window: the caller
  or the feed reader decides how old the other half may be. `--file` resolves
  against the last frame of the opposite parity it saw.
- Surface pair resolution needs a reference position for the longitude
  quadrant; `--file` uses `--ref`, or (0, 0) when none is given.
- Local decode folds the longitude into [-180, 180), where pyModeS returns the
  unwrapped value (185.43 for a frame near the date line). The pair decoders
  agree with pyModeS, which folds there too.

## Reference

- ICAO Annex 10 Volume IV, Chapter 3 (Mode S frame formats, CRC-24, parity)
- RTCA DO-260B / ED-102A §A.1.7 (CPR), the Mode S altitude and identity codes
- The vectors and the cross-check use [pyModeS](https://github.com/junzis/pyModeS)
  as an independent implementation; no pyModeS code is included.

Apache-2.0.
