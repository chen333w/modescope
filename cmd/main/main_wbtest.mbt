///| Tests for the command-line plumbing: option parsing, the JSON and human
/// renderers, and the feed reader. They are whitebox tests because the
/// functions they exercise are not part of the library's public surface.

///|
/// Run `parse_args`, returning the error text instead of the options.
fn args_error(args : Array[String]) -> String {
  let _ = parse_args(args) catch { e => return e.to_string() }
  ""
}

///|
/// Run `parse_ref`, returning the error text or the formatted pair.
fn ref_result(s : String) -> String {
  let (lat, lon) = parse_ref(s) catch { e => return e.to_string() }
  "\{lat},\{lon}"
}

///|
/// Run `decode_one`, returning the error text instead of the line.
fn decode_one_error(hex : String, icao : String) -> String {
  let _ = decode_one(hex, true, None, icao) catch { e => return e.to_string() }
  ""
}

///|
/// Run `decode_one`, returning the error text instead of the line.
fn decode_error(hex : String) -> String {
  let _ = decode_one(hex, true, None, "") catch { e => return e.to_string() }
  ""
}

///|
/// A bare frame is taken as a frame.
test "parse_args takes plain hex frames" {
  let o = parse_args(["modescope", "8D4840D6202CC371C32CE0576098"])
  assert_eq(o.frames.length(), 1)
  assert_eq(o.frames[0], "8D4840D6202CC371C32CE0576098")
  assert_eq(o.json, false)
  assert_eq(o.pos_ref, None)
  assert_eq(o.icao, "")
}

///|
/// Every option form is read, including `--opt=value`.
test "parse_args reads the options" {
  let o = parse_args([
    "modescope", "--json", "--ref=52.0,4.0", "--icao", "4840D6", "--file", "feed.hex",
    "8D4840D6202CC371C32CE0576098",
  ])
  assert_eq(o.json, true)
  assert_eq(o.pos_ref, Some((52.0, 4.0)))
  assert_eq(o.icao, "4840D6")
  assert_eq(o.file, "feed.hex")
  assert_eq(o.frames.length(), 1)
}

///|
/// A missing option argument is an error, not a silently ignored flag.
test "parse_args rejects missing option arguments" {
  assert_eq(args_error(["modescope", "--file"]), "Failure: --file wants a path")
  assert_eq(
    args_error(["modescope", "--icao"]),
    "Failure: --icao wants a 6-digit hex address",
  )
}

///|
/// An unknown option is refused.
test "parse_args rejects unknown options" {
  assert_eq(
    args_error(["modescope", "--nope"]),
    "Failure: unknown option: --nope",
  )
}

///|
/// `--ref` without a comma is refused.
test "parse_ref needs a comma" {
  assert_eq(ref_result("52.0"), "Failure: --ref wants lat,lon, got \"52.0\"")
}

///|
/// `--ref` with a non-number is refused.
test "parse_ref rejects a non-number" {
  assert_eq(ref_result("north,4.0"), "Failure: bad number: north")
}

///|
/// JSON strings are escaped: a quote, a backslash and a newline.
test "json_escape escapes quotes and backslashes" {
  assert_eq(json_escape("a\"b\\c\nd"), "a\\\"b\\\\c\\nd")
}

///|
/// A frame that is not hex or has the wrong length is a Failure naming
/// the input, not a crash.
test "decode_one reports a bad frame" {
  assert_true(decode_error("xyz").contains("expected 14"))
}

///|
/// The JSON for the identification frame is exactly the object the
/// cross-check script reads.
test "decode_one emits the expected identification JSON" {
  let line = decode_one("8D4840D6202CC371C32CE0576098", true, None, "")
  assert_eq(
    line, "{\"df\":17,\"icao\":\"4840D6\",\"crc_valid\":true,\"crc_valid_known\":true,\"crc\":\"000000\",\"bds\":\"0,8\",\"typecode\":4,\"category\":0,\"callsign\":\"KLM1023\"}",
  )
}

///|
/// With a reference, a single position frame resolves to lat/lon in the
/// JSON; without one, no latitude key appears.
test "decode_one resolves single-frame CPR with --ref" {
  let bare = decode_one("8D40621D58C382D690C8AC2863A7", true, None, "")
  assert_true(bare.contains("\"cpr_lat\":93000"))
  assert_true(!bare.contains("latitude"))
  let with_ref = decode_one(
    "8D40621D58C382D690C8AC2863A7",
    true,
    Some((52.0, 4.0)),
    "",
  )
  assert_true(with_ref.contains("\"latitude\":52.2572021484375"))
  assert_true(with_ref.contains("\"longitude\":3.91937255859375"))
}

///|
/// The human-readable line for the identification frame.
test "human output for identification" {
  let line = decode_one("8D4840D6202CC371C32CE0576098", false, None, "")
  assert_eq(
    line, "modescope: DF17 crc=true crc24=000000 ident callsign=KLM1023 category=0",
  )
}

///|
/// The human-readable line for a DF4 with an address hint.
test "human output for a DF4 with --icao" {
  let line = decode_one("2000183859c38d", false, None, "4840D6")
  assert_eq(
    line, "modescope: DF4 crc=true crc24=4840D6 surveillance alt=38000 ft",
  )
}

///|
/// A feed with a comment, a blank line and both dump1090 framings keeps
/// only the two real frames.
test "decode_feed strips comments and dump1090 framing" {
  let feed = "# comment\n\n*8D4840D6202CC371C32CE0576098;\n  8D485020994409940838175B284F  \n"
  let out = decode_feed(feed, true, None, "")
  assert_eq(out.length(), 2)
  assert_true(out[0].contains("\"callsign\":\"KLM1023\""))
  assert_true(out[1].contains("\"groundspeed\":159"))
}

///|
/// A malformed line in a feed is skipped rather than aborting the rest.
test "decode_feed skips a bad line" {
  let feed = "not-hex\n8D4840D6202CC371C32CE0576098\n"
  let out = decode_feed(feed, true, None, "")
  assert_eq(out.length(), 1)
  assert_true(out[0].contains("KLM1023"))
}

///|
/// Two frames of the same aircraft: the second one resolves the position
/// from the pair. The even frame comes first, the odd frame second.
test "decode_feed resolves an airborne CPR pair" {
  let feed = "8D40621D58C382D690C8AC2863A7\n8D40621D58C386435CC412692AD6\n"
  let out = decode_feed(feed, true, None, "")
  assert_eq(out.length(), 2)
  assert_true(!out[0].contains("latitude"))
  assert_true(out[1].contains("\"latitude\":52.26578017412606"))
  assert_true(out[1].contains("\"longitude\":3.938912527901786"))
}

///|
/// Two different aircraft do not form a pair: their CPR state is kept per
/// ICAO address, so neither gets a position.
test "decode_feed does not pair different aircraft" {
  let feed = "8D40621D58C382D690C8AC2863A7\n8D40058B58C904A87F402D3B8C59\n"
  let out = decode_feed(feed, true, None, "")
  assert_eq(out.length(), 2)
  assert_true(!out[1].contains("latitude"))
}

///|
/// The pair state is per address and survives repeated frames: an even,
/// odd, even sequence resolves on both the odd and the last even frame.
test "decode_feed keeps pair state across three frames" {
  let feed = "8D40621D58C382D690C8AC2863A7\n8D40621D58C386435CC412692AD6\n8D40621D58C382D690C8AC2863A7\n"
  let out = decode_feed(feed, true, None, "")
  assert_eq(out.length(), 3)
  assert_true(!out[0].contains("latitude"))
  assert_true(out[1].contains("latitude"))
  assert_true(out[2].contains("latitude"))
}

///|
/// `--help` sets the usage flag and `--file`/`--ref` accept a separate
/// argument as well as the `=` form.
test "parse_args reads --help and the two-argument option forms" {
  let o = parse_args(["modescope", "--help", "--file", "feed.hex"])
  assert_eq(o.usage, true)
  assert_eq(o.file, "feed.hex")
  let o2 = parse_args([
    "modescope", "--ref", "52.0,4.0", "8D4840D6202CC371C32CE0576098",
  ])
  assert_eq(o2.pos_ref, Some((52.0, 4.0)))
  let o3 = parse_args(["modescope", "--icao=4840D6", "2000183859c38d"])
  assert_eq(o3.icao, "4840D6")
}

///|
/// The JSON for a DF11 all-call: no ADS-B payload, the capability field
/// reported, crc_valid_known false.
test "JSON for DF11 all-call" {
  let line = decode_one("5d4840d6f8740f", true, None, "")
  assert_true(line.contains("\"df\":11"))
  assert_true(line.contains("\"capability\":5"))
  assert_true(line.contains("\"crc_valid_known\":false"))
}

///|
/// The JSON for a DF21 Comm-B carries mb_format_byte, not a guessed BDS
/// register number.
test "JSON for DF21 Comm-B reports the MB format byte" {
  let line = decode_one("a8000808202cc371c32ce076a5e1", true, None, "4840D6")
  assert_true(line.contains("\"mb_format_byte\":\"20\""))
  assert_true(line.contains("\"bds\":\"2,0\""))
  assert_true(line.contains("\"callsign\":\"KLM1023\""))
  // A non-format-id byte is payload, not a register: no bds key.
  let raw = decode_one("a8000808402cc371c32ce0e6cf2b", true, None, "4840D6")
  assert_true(raw.contains("\"mb_format_byte\":\"40\""))
  assert_true(!raw.contains("\"bds\""))
  assert_true(!raw.contains("callsign"))
}

///|
/// A DF20 Comm-B altitude entry is reported in the JSON.
test "JSON for DF20 Comm-B altitude" {
  let line = decode_one("a0000e38402cc371c32ce0c12b51", true, None, "4840D6")
  assert_true(line.contains("\"df\":20"))
  assert_true(line.contains("\"altitude\":22000"))
  assert_true(line.contains("\"mb_format_byte\":\"40\""))
}

///|
/// JSON for an airborne position without a reference carries the CPR
/// fields and no latitude/longitude.
test "JSON for airborne position" {
  let line = decode_one("8D40621D58C382D690C8AC2863A7", true, None, "")
  assert_true(line.contains("\"bds\":\"0,5\""))
  assert_true(line.contains("\"altitude\":38000"))
  assert_true(line.contains("\"nuc_p\":7"))
  assert_true(line.contains("\"cpr_format\":0"))
  assert_true(line.contains("\"cpr_lat\":93000,\"cpr_lon\":51372"))
  assert_true(!line.contains("latitude"))
}

///|
/// JSON for a surface position with and without a track, and with a
/// reference that resolves the single frame.
test "JSON for surface position" {
  let bare = decode_one("8d4841753aab238733c8cd1851c9", true, None, "")
  assert_true(bare.contains("\"bds\":\"0,6\""))
  assert_true(bare.contains("\"groundspeed\":18"))
  assert_true(bare.contains("\"track\":140.625"))
  assert_true(bare.contains("\"track_status\":1"))
  let no_track = decode_one("8d4841753aa0038733c8cdcf7682", true, None, "")
  assert_true(no_track.contains("\"track\":null"))
  assert_true(no_track.contains("\"track_status\":0"))
  let with_ref = decode_one(
    "8d4841753aab238733c8cd1851c9",
    true,
    Some((52.26, 4.0)),
    "",
  )
  assert_true(with_ref.contains("\"latitude\":52.32304000854492"))
  assert_true(with_ref.contains("\"longitude\":4.730472564697266"))
}

///|
/// JSON for velocity frames: ground speed subtype, airspeed subtype, and
/// a frame with unavailable fields rendered as null.
test "JSON for velocity" {
  let gs = decode_one("8D485020994409940838175B284F", true, None, "")
  assert_true(gs.contains("\"bds\":\"0,9\""))
  assert_true(gs.contains("\"groundspeed\":159"))
  assert_true(gs.contains("\"airspeed\":null"))
  assert_true(gs.contains("\"airspeed_type\":null"))
  assert_true(gs.contains("\"vertical_rate\":-832"))
  assert_true(gs.contains("\"geo_minus_baro\":550"))
  let tas = decode_one("8da05f219c05f499019032ba1a76", true, None, "")
  assert_true(tas.contains("\"airspeed\":796"))
  assert_true(tas.contains("\"airspeed_type\":\"TAS\""))
  assert_true(tas.contains("\"heading\":175.78125"))
  assert_true(tas.contains("\"groundspeed\":null"))
  let empty = decode_one("8D406B909B000000000000550259", true, None, "")
  assert_true(empty.contains("\"airspeed\":null"))
  assert_true(empty.contains("\"heading\":null"))
  assert_true(empty.contains("\"vertical_rate\":null"))
  assert_true(empty.contains("\"geo_minus_baro\":null"))
}

///|
/// JSON for ACAS replies (DF0 and DF16), including the on-ground vertical
/// status and an unknown altitude.
test "JSON for ACAS replies" {
  let df0 = decode_one("02810e38ad7a98", true, None, "4840D6")
  assert_true(df0.contains("\"df\":0"))
  assert_true(df0.contains("\"vertical_status\":\"airborne\""))
  assert_true(df0.contains("\"altitude\":22000"))
  assert_true(!df0.contains("\"mv\""))
  let on_ground = decode_one("04000000E7B59A", true, None, "4840D6")
  assert_true(on_ground.contains("\"vertical_status\":\"on-ground\""))
  assert_true(on_ground.contains("\"altitude\":null"))
  let df16 = decode_one("82810e38123456789abcdefaef38", true, None, "4840D6")
  assert_true(df16.contains("\"mv\":\"123456789ABCDE\""))
}

///|
/// JSON for DF4/DF5 and DF11 fields, including reserved flight status
/// (null text) and a DF5 squawk.
test "JSON for surveillance and all-call replies" {
  let df4 = decode_one("2000183859c38d", true, None, "4840D6")
  assert_true(
    df4.contains("\"flight_status_text\":\"No alert, no SPI, airborne\""),
  )
  assert_true(df4.contains("\"altitude\":38000"))
  assert_true(!df4.contains("squawk"))
  let df5 = decode_one("28000808182474", true, None, "4840D6")
  assert_true(df5.contains("\"squawk\":\"1200\""))
  assert_true(!df5.contains("altitude"))
  let reserved = decode_one("2E000808E02B9E", true, None, "4840D6")
  assert_true(reserved.contains("\"flight_status\":6"))
  assert_true(reserved.contains("\"flight_status_text\":null"))
  let df11 = decode_one("5F4840D6AF8EA9", true, None, "")
  assert_true(df11.contains("\"capability\":7"))
  assert_true(df11.contains("capability_text"))
}

///|
/// A DF20 without altitude (unknown AC code) and without a callsign emits
/// no altitude or callsign keys.
test "JSON for DF20 without altitude" {
  let line = decode_one("A000000040000000000000608ECE", true, None, "4840D6")
  assert_true(line.contains("\"df\":20"))
  assert_true(line.contains("\"crc_valid\":true"))
  assert_true(line.contains("\"mb_format_byte\":\"40\""))
  assert_true(!line.contains("\"altitude\""))
  assert_true(!line.contains("\"callsign\""))
}

///|
/// Human-readable output for the remaining payload kinds: airborne and
/// surface position, velocity, reserved type code, and the non-ADS-B
/// downlink formats.
test "human output for every payload kind" {
  let air = decode_one("8D40621D58C382D690C8AC2863A7", false, None, "")
  assert_eq(
    air, "modescope: DF17 crc=true crc24=000000 airborne alt=38000 ft cpr(93000,51372) odd=false",
  )
  let air_pos = decode_one(
    "8D40621D58C382D690C8AC2863A7",
    false,
    Some((52.0, 4.0)),
    "",
  )
  assert_true(air_pos.contains("pos=(52.2572021484375,3.91937255859375)"))
  let surf = decode_one("8d4841753aab238733c8cd1851c9", false, None, "")
  assert_eq(
    surf, "modescope: DF17 crc=true crc24=000000 surface mov=42 gs=18 kt cpr(115609,116941) odd=false",
  )
  let vel = decode_one("8D485020994409940838175B284F", false, None, "")
  assert_eq(
    vel, "modescope: DF17 crc=true crc24=000000 velocity sub=1 vr=-832 fpm",
  )
  let reserved = decode_one("8D406B90B8000000000000BE5F0F", false, None, "")
  assert_true(reserved.contains("typecode=23"))
  let df5 = decode_one("28000808182474", false, None, "4840D6")
  assert_true(df5.contains("surveillance squawk=1200"))
  let df0 = decode_one("02810e38ad7a98", false, None, "4840D6")
  assert_true(df0.contains("acas alt=22000 ft"))
  let df16 = decode_one("800000000000000000000071753C", false, None, "4840D6")
  assert_true(df16.contains("acas alt unknown"))
  let df11 = decode_one("5d4840d6f8740f", false, None, "")
  assert_true(df11.contains("all-call capability=5"))
  let df20 = decode_one("A000000040000000000000608ECE", false, None, "4840D6")
  assert_true(df20.contains("comm-b"))
  let df21 = decode_one("a8000808202cc371c32ce076a5e1", false, None, "4840D6")
  assert_true(df21.contains("comm-b callsign=KLM1023"))
}

///|
/// A feed with surface frames pairs them using the reference; without a
/// reference it defaults to (0, 0). Also covers the human feed path and
/// the per-ICAO hint path inside decode_feed.
test "decode_feed pairs surface frames and renders human lines" {
  let feed = "8D4841753AAB238733C8CD1851C9\n8D4841753AAB25323FAEBD95FD7E\n"
  let out = decode_feed(feed, true, Some((52.26, 4.0)), "")
  assert_eq(out.length(), 2)
  // The first frame is alone in the feed, so with a reference it resolves
  // as a single-frame local decode; the second resolves from the pair.
  assert_true(out[0].contains("\"latitude\":52.32304000854492"))
  assert_true(out[1].contains("\"latitude\":52.320607072215964"))
  assert_true(out[1].contains("\"longitude\":4.734734671456474"))
  let out_default = decode_feed(feed, true, None, "")
  assert_eq(out_default.length(), 2)
  // Without a reference the lone first frame stays unresolved.
  assert_true(!out_default[0].contains("latitude"))
  assert_true(out_default[1].contains("\"latitude\":"))
  let human_out = decode_feed("8D4840D6202CC371C32CE0576098\n", false, None, "")
  assert_eq(human_out.length(), 1)
  assert_true(human_out[0].has_prefix("modescope: DF17"))
  let hinted = decode_feed("2000183859c38d\n", true, None, "4840D6")
  assert_eq(hinted.length(), 1)
  assert_true(hinted[0].contains("\"crc_valid\":true"))
  let bad_hint = decode_feed("2000183859c38d\n", true, None, "zz")
  assert_eq(bad_hint.length(), 0)
}

///|
/// A lone position frame is unresolved without a reference, and resolves
/// against one the same way a single direct frame with --ref does. This is
/// the feed-mode counterpart of `decode_one`'s --ref behaviour.
test "decode_feed single position frame honours --ref" {
  let out = decode_feed("8D40621D58C382D690C8AC2863A7\n", true, None, "")
  assert_eq(out.length(), 1)
  assert_true(!out[0].contains("latitude"))
  let air_ref = decode_feed(
    "8D40621D58C382D690C8AC2863A7\n",
    true,
    Some((52.0, 4.0)),
    "",
  )
  assert_true(air_ref[0].contains("\"latitude\":52.2572021484375"))
  assert_true(air_ref[0].contains("\"longitude\":3.91937255859375"))
  let surf = decode_feed("8D4841753AAB238733C8CD1851C9\n", true, None, "")
  assert_eq(surf.length(), 1)
  assert_true(!surf[0].contains("latitude"))
  let surf_ref = decode_feed(
    "8D4841753AAB238733C8CD1851C9\n",
    true,
    Some((52.26, 4.0)),
    "",
  )
  assert_true(surf_ref[0].contains("\"latitude\":52.32304000854492"))
  assert_true(surf_ref[0].contains("\"longitude\":4.730472564697266"))
}

///|
/// Run `read_feed`, returning the error text instead of the lines.
fn read_feed_error(path : String) -> String {
  let _ = read_feed(path, true, None, "") catch { e => return e.to_string() }
  ""
}

///|
/// `read_feed` returns the decoded lines of a feed file; a missing file is
/// a Failure.
test "read_feed reads a feed" {
  let path = "/tmp/modescope_wbtest_feed.hex"
  @fs.write_string_to_file(
    path, "8D4840D6202CC371C32CE0576098\n# comment\n2000183859c38d\n",
  ) catch {
    _ => fail("cannot write temp feed")
  }
  let lines = read_feed(path, true, None, "") catch {
    _ => {
      fail("read_feed raised")
      []
    }
  }
  assert_eq(lines.length(), 2)
  assert_true(lines[0].contains("KLM1023"))
  let missing = read_feed_error("/tmp/modescope_no_such_file.hex")
  assert_true(missing.contains("cannot read"))
}

///|
/// `--ref` with no following argument is refused.
test "parse_args rejects --ref without an argument" {
  assert_eq(args_error(["modescope", "--ref"]), "Failure: --ref wants lat,lon")
}

///|
/// A bad --icao hint on a known frame surfaces as the parse error.
test "decode_one reports a bad --icao hint" {
  let msg = decode_one_error("2000183859c38d", "zz")
  assert_true(msg.contains("zz"))
}

///|
/// Null-rendering JSON branches: unknown airborne altitude, surface speed
/// and track, velocity fields, and DF11 with no capability text.
test "JSON renders null for unavailable fields" {
  let air = decode_one("8D40621D58000000000000EFE579", true, None, "")
  assert_true(air.contains("\"altitude\":null"))
  let surf = decode_one("8D48417528000000000000D23453", true, None, "")
  assert_true(surf.contains("\"groundspeed\":null"))
  assert_true(surf.contains("\"track\":null"))
  let df11 = decode_one("594840D6578143", true, None, "")
  assert_true(df11.contains("\"capability\":1"))
  assert_true(df11.contains("\"capability_text\":null"))
}

///|
/// Human output for unavailable fields and for a DF with no decoder.
test "human output for unknown fields and unknown DF" {
  let air = decode_one("8D40621D58000000000000EFE579", false, None, "")
  assert_true(air.contains("airborne alt unknown"))
  let surf = decode_one("8D48417528000000000000D23453", false, None, "")
  assert_true(surf.contains("gs unknown"))
  let vel = decode_one("8D406B90990000000000001203BE", false, None, "")
  assert_true(vel.contains("vr unknown"))
  let df4 = decode_one("20000000C82689", false, None, "4840D6")
  assert_eq(df4, "modescope: DF4 crc=true crc24=4840D6 surveillance")
  let df2_json = decode_one("10000000000000", true, None, "")
  assert_true(df2_json.contains("\"df\":2"))
  let df2_human = decode_one("10000000000000", false, None, "")
  assert_true(df2_human.contains("no decoder for this DF"))
}

///|
/// DF4 with an unknown altitude code still has a JSON row, with no
/// altitude or squawk key.
test "JSON for DF4 with unknown altitude" {
  let line = decode_one("20000000C82689", true, None, "4840D6")
  assert_true(line.contains("\"df\":4"))
  assert_true(line.contains("\"crc_valid\":true"))
  assert_true(line.contains("\"flight_status\":0"))
  assert_true(!line.contains("\"altitude\""))
  assert_true(!line.contains("\"squawk\""))
}

///|
/// JSON for the ADS-B status messages TC 28 / 29 / 31, field for field as
/// the cross-check script compares them.
test "JSON for aircraft status, target state and operational status" {
  let st = decode_one("8DA2C1B6E112B600000000760759", true, None, "")
  assert_true(st.contains("\"bds\":\"6,1\""))
  assert_true(st.contains("\"subtype\":1"))
  assert_true(st.contains("\"emergency_state\":0"))
  assert_true(st.contains("\"emergency_text\":\"No emergency\""))
  assert_true(st.contains("\"squawk\":\"6513\""))
  let ra = decode_one("8D400003E2C00226AF37BC0B1079", true, None, "")
  assert_true(ra.contains("\"subtype\":2"))
  assert_true(ra.contains("\"threat_icao\":\"ABCDEF\""))
  assert_true(ra.contains("\"issued_ra\":true"))
  assert_true(ra.contains("\"ra_terminated\":true"))
  let ar = decode_one("8D400005E280020B070CDF61C711", true, None, "")
  assert_true(ar.contains("\"threat_altitude\":38000"))
  assert_true(ar.contains("\"threat_range\":5"))
  assert_true(ar.contains("\"threat_bearing\":183"))
  let ts = decode_one("8DA05629EA21485CBF3F8CADAEEB", true, None, "")
  assert_true(ts.contains("\"bds\":\"6,2\""))
  assert_true(ts.contains("\"selected_altitude\":16992"))
  assert_true(ts.contains("\"selected_altitude_source\":\"MCP/FCU\""))
  assert_true(ts.contains("\"baro_pressure_setting\":1012.8"))
  assert_true(ts.contains("\"selected_heading\":66.796875"))
  assert_true(ts.contains("\"autopilot\":true"))
  assert_true(ts.contains("\"altitude_hold_mode\":false"))
  let ts0 = decode_one("8D400010E80000000000007478B4", true, None, "")
  assert_true(ts0.contains("\"selected_altitude\":null"))
  assert_true(ts0.contains("\"selected_altitude_source\":\"N/A\""))
  assert_true(ts0.contains("\"autopilot\":null"))
  let op = decode_one("8D400000F8123456785A3A8E48D6", true, None, "")
  assert_true(op.contains("\"bds\":\"6,5\""))
  assert_true(op.contains("\"capability_class\":4660"))
  assert_true(op.contains("\"operational_mode\":22136"))
  assert_true(op.contains("\"version\":2"))
  assert_true(op.contains("\"nic_baro\":1"))
  assert_true(op.contains("\"sil_supplement\":1"))
  let op1 = decode_one("8D400013F8000000002510C79AA0", true, None, "")
  assert_true(op1.contains("\"version\":1"))
  assert_true(op1.contains("\"nic_baro\":0"))
  assert_true(!op1.contains("sil_supplement"))
  let ops = decode_one("8D400001F900FF0001482404C720", true, None, "")
  assert_true(ops.contains("\"subtype\":1"))
  assert_true(!ops.contains("nic_baro"))
  assert_true(ops.contains("\"sil_supplement\":0"))
}

///|
/// JSON for the Comm-B format-identified registers: BDS 1,0, 1,7, 3,0, and
/// the unchanged raw behaviour for heuristic bytes.
test "JSON for Comm-B registers" {
  let b10 = decode_one("A000019910010080F500004315B2", true, None, "ABB3BE")
  assert_true(b10.contains("\"mb_format_byte\":\"10\""))
  assert_true(b10.contains("\"bds\":\"1,0\""))
  assert_true(b10.contains("\"acas_operational\":true"))
  assert_true(b10.contains("\"acas_rtca_version\":1"))
  let b17 = decode_one("A0000638FA81C10000000081A92F", true, None, "484CB8")
  assert_true(b17.contains("\"bds\":\"1,7\""))
  assert_true(b17.contains("\"supported_bds\":[\"0,5\",\"0,6\""))
  let b30 = decode_one("A800080830C00206AF37BC0E3F19", true, None, "4840D6")
  assert_true(b30.contains("\"mb_format_byte\":\"30\""))
  assert_true(b30.contains("\"bds\":\"3,0\""))
  assert_true(b30.contains("\"threat_icao\":\"ABCDEF\""))
  let unknown = decode_one("A8000808402cc371c32ce0e6cf2b", true, None, "4840D6")
  assert_true(unknown.contains("\"mb_format_byte\":\"40\""))
  assert_true(!unknown.contains("\"bds\""))
}

///|
/// Human-readable output for the status messages and decoded Comm-B
/// registers.
test "human output for status messages and Comm-B registers" {
  let st = decode_one("8DA2C1B6E112B600000000760759", false, None, "")
  assert_true(st.contains("status emergency=0 (No emergency) squawk=6513"))
  let ra = decode_one("8D400003E2C00226AF37BC0B1079", false, None, "")
  assert_true(
    ra.contains("status acas-ra issued=true corrective=true downward=false"),
  )
  let ts = decode_one("8DA05629EA21485CBF3F8CADAEEB", false, None, "")
  assert_true(
    ts.contains("target-state alt=16992 ft (MCP/FCU) heading=66.796875"),
  )
  let ts0 = decode_one("8D400010E80000000000007478B4", false, None, "")
  assert_true(ts0.contains("target-state alt=none heading=none"))
  let op = decode_one("8D400000F8123456785A3A8E48D6", false, None, "")
  assert_true(op.contains("op-status sub=0 version=2 nac_p=10 sil=3"))
  let b10 = decode_one("A000019910010080F500004315B2", false, None, "ABB3BE")
  assert_true(b10.contains("comm-b bds 1,0 subnetwork=0"))
  let b17 = decode_one("A0000638FA81C10000000081A92F", false, None, "484CB8")
  assert_true(b17.contains("comm-b bds 1,7 supported=11"))
  let b30 = decode_one("A800080830C00206AF37BC0E3F19", false, None, "4840D6")
  assert_true(b30.contains("comm-b bds 3,0 acas-ra issued=true"))
  let unknown = decode_one(
    "a8000808402cc371c32ce0e6cf2b",
    false,
    None,
    "4840D6",
  )
  assert_true(unknown.contains("comm-b mb=40"))
}

///|
/// JSON and human output for a TC 28 subtype 1 frame with the reserved
/// emergency state (null text), and for TC 28 subtypes this decoder keeps
/// as Other.
test "JSON and human output for emergency reserved and other subtypes" {
  let reserved = decode_one("8D400007E1E80800000000126FEC", true, None, "")
  assert_true(reserved.contains("\"emergency_state\":7"))
  assert_true(reserved.contains("\"emergency_text\":null"))
  let other = decode_one("8D400008E31234560000004AE21C", true, None, "")
  assert_true(other.contains("\"bds\":\"6,1\""))
  assert_true(other.contains("\"subtype\":3"))
  assert_true(!other.contains("emergency_state"))
  let other_h = decode_one("8D400008E31234560000004AE21C", false, None, "")
  assert_true(other_h.contains("status sub=3"))
  let reserved_h = decode_one("8D400007E1E80800000000126FEC", false, None, "")
  assert_true(reserved_h.contains("status emergency=7 (reserved) squawk=1200"))
}

///|
/// The usage text lists every option the argument parser accepts.
test "usage_text documents the options" {
  let text = usage_text().join("\n")
  assert_true(text.contains("modescope --file <path>"))
  assert_true(text.contains("modescope --json"))
  assert_true(text.contains("modescope --ref lat,lon"))
  assert_true(text.contains("leading '*' and a trailing ';'"))
}

///|
/// `run_cli` with no arguments prints the usage text and exits 0.
test "run_cli with no arguments prints usage" {
  let r = run_cli(["modescope"])
  assert_eq(r.code, 0)
  assert_eq(r.lines.length(), usage_text().length())
  assert_eq(r.lines[0], "modescope - decode Mode S / ADS-B frames")
}

///|
/// `run_cli --help` prints usage and exits 0, same as no arguments.
test "run_cli --help prints usage" {
  let r = run_cli(["modescope", "--help"])
  assert_eq(r.code, 0)
  assert_eq(r.lines.join("\n"), usage_text().join("\n"))
}

///|
/// A bad option is reported on the first line, usage follows, exit code 1.
test "run_cli reports a bad option" {
  let r = run_cli(["modescope", "--nope"])
  assert_eq(r.code, 1)
  assert_eq(r.lines[0], "modescope: Failure: unknown option: --nope")
  assert_eq(r.lines[1], "modescope - decode Mode S / ADS-B frames")
  assert_eq(r.lines.length(), usage_text().length() + 1)
}

///|
/// Direct frames are decoded in order and the exit code is 0.
test "run_cli decodes direct frames" {
  let r = run_cli([
    "modescope", "--json", "8D4840D6202CC371C32CE0576098", "8D485020994409940838175B284F",
  ])
  assert_eq(r.code, 0)
  assert_eq(r.lines.length(), 2)
  assert_true(r.lines[0].contains("\"callsign\":\"KLM1023\""))
  assert_true(r.lines[1].contains("\"groundspeed\":159"))
}

///|
/// A bad frame stops the run: the frames before it are kept, the error is
/// the last line, exit code 1.
test "run_cli stops at a bad frame" {
  let r = run_cli(["modescope", "8D4840D6202CC371C32CE0576098", "xyz"])
  assert_eq(r.code, 1)
  assert_eq(r.lines.length(), 2)
  assert_true(r.lines[0].contains("KLM1023"))
  assert_true(r.lines[1].has_prefix("modescope: "))
  assert_true(r.lines[1].contains("expected 14"))
}

///|
/// A feed file is decoded into lines; a missing file exits 1 with the
/// error and nothing else.
test "run_cli reads a feed file and reports a missing one" {
  let path = "/tmp/modescope_wbtest_cli_feed.hex"
  @fs.write_string_to_file(
    path, "# header\n8D4840D6202CC371C32CE0576098\n8D485020994409940838175B284F\n",
  ) catch {
    _ => fail("cannot write temp feed")
  }
  let r = run_cli(["modescope", "--json", "--file", path])
  assert_eq(r.code, 0)
  assert_eq(r.lines.length(), 2)
  assert_true(r.lines[0].contains("KLM1023"))
  let missing = run_cli([
    "modescope", "--file", "/tmp/modescope_no_such_cli_file.hex",
  ])
  assert_eq(missing.code, 1)
  assert_eq(missing.lines.length(), 1)
  assert_true(missing.lines[0].contains("cannot read"))
}

///|
/// A feed file and direct frames in one invocation: file rows first, then
/// the direct frames.
test "run_cli combines a feed file and direct frames" {
  let path = "/tmp/modescope_wbtest_cli_feed2.hex"
  @fs.write_string_to_file(path, "8D4840D6202CC371C32CE0576098\n") catch {
    _ => fail("cannot write temp feed")
  }
  let r = run_cli([
    "modescope", "--json", "--file", path, "8D485020994409940838175B284F",
  ])
  assert_eq(r.code, 0)
  assert_eq(r.lines.length(), 2)
  assert_true(r.lines[0].contains("KLM1023"))
  assert_true(r.lines[1].contains("groundspeed"))
}

///|
/// Human-readable output through run_cli with a reference and an address
/// hint.
test "run_cli passes --ref and --icao through" {
  let r = run_cli([
    "modescope", "--ref", "52.0,4.0", "--icao", "4840D6", "8D40621D58C382D690C8AC2863A7",
    "2000183859c38d",
  ])
  assert_eq(r.code, 0)
  assert_eq(r.lines.length(), 2)
  assert_true(r.lines[0].contains("pos=(52.2572021484375,3.91937255859375)"))
  assert_true(
    r.lines[1].contains("DF4 crc=true crc24=4840D6 surveillance alt=38000 ft"),
  )
}

///|
/// Comm-B frames report the real flight-status field of the header: the
/// DF20 sample with FS=6 must not be reported as 0. pyModeS does not emit
/// flight_status for DF20/21, so this is checked against the frame bits.
test "JSON for Comm-B reports the real flight status" {
  let line = decode_one("A6FAA2A000161DB2C80030A40000", true, None, "780493")
  assert_true(line.contains("\"df\":20"))
  assert_true(line.contains("\"flight_status\":6"))
  assert_true(line.contains("\"flight_status_text\":null"))
  let df21 = decode_one("A8000808202CC371C32CE076A5E1", true, None, "4840D6")
  assert_true(df21.contains("\"flight_status\":0"))
  assert_true(
    df21.contains("\"flight_status_text\":\"No alert, no SPI, airborne\""),
  )
}
