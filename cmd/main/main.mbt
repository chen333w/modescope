// Command line for decoding Mode S / ADS-B frames.
//
// The library is the point; this exists so a hex string can be decoded from
// a shell, and so a feed file of one frame per line can be replayed through
// the stateful parts: the airborne/surface CPR pairs that need two frames
// from the same aircraft to resolve an absolute position.

///|
/// What the command line was asked to do.
struct Options {
  /// Hex frames given directly as arguments.
  frames : Array[String]
  /// A file with one hex frame per line, `#` comments and blank lines
  /// allowed.
  file : String
  /// Emit one JSON object per frame instead of the human-readable form.
  json : Bool
  /// Resolve single-frame CPR against this reference (lat,lon) in degrees.
  pos_ref : (Double, Double)?
  /// Known aircraft address for the address-parity formats (DF0/4/5/16/20/21).
  icao : String
  usage : Bool
}

///|
/// Parse a `lat,lon` reference pair.
fn parse_ref(s : String) -> (Double, Double) raise Failure {
  let comma = s.find(",")
  match comma {
    Some(i) => {
      let lat = parse_double(s[0:i].to_owned())
      let lon = parse_double(s[i + 1:].to_owned())
      (lat, lon)
    }
    None => raise Failure("--ref wants lat,lon, got \"\{s}\"")
  }
}

///|
/// Parse a decimal double without accepting anything else.
fn parse_double(s : String) -> Double raise Failure {
  @string.parse_double(s.clamped_view()) catch {
    _ => raise Failure("bad number: \{s}")
  }
}

///|
/// Parse the argument list.
fn parse_args(args : Array[String]) -> Options raise Failure {
  let frames : Array[String] = []
  let mut file = ""
  let mut json = false
  let mut pos_ref : (Double, Double)? = None
  let mut icao = ""
  let mut usage = false
  let mut i = 1
  while i < args.length() {
    let a = args[i]
    if a == "-h" || a == "--help" {
      usage = true
    } else if a == "--json" {
      json = true
    } else if a == "--file" {
      i = i + 1
      if i >= args.length() {
        raise Failure("--file wants a path")
      }
      file = args[i]
    } else if a == "--ref" {
      i = i + 1
      if i >= args.length() {
        raise Failure("--ref wants lat,lon")
      }
      pos_ref = Some(parse_ref(args[i]))
    } else if a.has_prefix("--ref=") {
      pos_ref = Some(parse_ref(a[6:].to_owned()))
    } else if a == "--icao" {
      i = i + 1
      if i >= args.length() {
        raise Failure("--icao wants a 6-digit hex address")
      }
      icao = args[i]
    } else if a.has_prefix("--icao=") {
      icao = a[7:].to_owned()
    } else if a.has_prefix("-") {
      raise Failure("unknown option: \{a}")
    } else {
      frames.push(a)
    }
    i = i + 1
  }
  { frames, file, json, pos_ref, icao, usage, }
}

///|
/// Format a double with enough digits to round-trip and no trailing noise.
fn fmt_double(v : Double) -> String {
  let s = v.to_string()
  s
}

///|
/// JSON-escape a string.
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    match c {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      _ => buf.write_char(Int32::unsafe_to_char(c.to_int()))
    }
  }
  buf.to_string()
}

///|
/// Build the JSON object for an identification message.
fn ident_json(id : @lib.Identification) -> String {
  "\"bds\":\"0,8\",\"typecode\":\{id.typecode},\"category\":\{id.category},\"callsign\":\"\{json_escape(id.callsign)}\""
}

///|
/// Build the JSON object for an airborne position message.
fn airborne_json(p : @lib.AirbornePosition) -> String {
  let alt = match p.altitude_ft {
    Some(a) => a.to_string()
    None => "null"
  }
  let fmt = if p.cpr.odd { "\"odd\"" } else { "\"even\"" }
  "\"bds\":\"0,5\",\"typecode\":\{p.typecode},\"altitude\":\{alt},\"surveillance_status\":\{p.surveillance_status},\"nic_b\":\{p.nic_b},\"nuc_p\":\{p.nuc_p},\"cpr_format\":\{p.cpr.odd.to_int()},\"cpr_lat\":\{p.cpr.lat},\"cpr_lon\":\{p.cpr.lon},\"cpr\":\{fmt}"
}

///|
/// Build the JSON object for a surface position message.
fn surface_json(s : @lib.SurfacePosition) -> String {
  let gs = match s.groundspeed_kt {
    Some(v) => fmt_double(v)
    None => "null"
  }
  let trk = match s.track_deg {
    Some(v) => fmt_double(v)
    None => "null"
  }
  "\"bds\":\"0,6\",\"typecode\":\{s.typecode},\"movement\":\{s.movement},\"groundspeed\":\{gs},\"track\":\{trk},\"track_status\":\{s.track_valid.to_int()},\"cpr_format\":\{s.cpr.odd.to_int()},\"cpr_lat\":\{s.cpr.lat},\"cpr_lon\":\{s.cpr.lon}"
}

///|
/// Build the JSON object for a velocity message.
fn velocity_json(v : @lib.AirborneVelocity) -> String {
  let gs = match v.groundspeed_kt {
    Some(x) => fmt_double(x)
    None => "null"
  }
  let trk = match v.track_deg {
    Some(x) => fmt_double(x)
    None => "null"
  }
  let airs = match v.airspeed_kt {
    Some(x) => x.to_string()
    None => "null"
  }
  let hdg = match v.heading_deg {
    Some(x) => fmt_double(x)
    None => "null"
  }
  let vr = match v.vertical_rate_fpm {
    Some(x) => x.to_string()
    None => "null"
  }
  let gmb = match v.geo_minus_baro_ft {
    Some(x) => x.to_string()
    None => "null"
  }
  let ast = match v.airspeed_type {
    Some(x) => "\"\{x}\""
    None => "null"
  }
  "\"bds\":\"0,9\",\"subtype\":\{v.subtype},\"nac_v\":\{v.nac_v},\"groundspeed\":\{gs},\"track\":\{trk},\"airspeed\":\{airs},\"airspeed_type\":\{ast},\"heading\":\{hdg},\"vr_source\":\"\{v.vertical_rate_source}\",\"vertical_rate\":\{vr},\"geo_minus_baro\":\{gmb}"
}

///|
/// Format one byte as two upper-case hex digits.
fn hex_byte(v : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let buf = StringBuilder()
  buf.write_char(digits.get_char((v >> 4) & 0xF).unwrap())
  buf.write_char(digits.get_char(v & 0xF).unwrap())
  buf.to_string()
}

///|
/// Build the JSON fields for the non-ADS-B downlink formats (DF0/4/5/11/16/20/21),
/// or an empty string for a DF17/18 frame. Each field set matches the
/// reference decoder's names so the cross-check script can compare directly.
fn surveillance_fields(frame : @lib.Frame) -> String {
  match frame.df {
    0 | 16 => {
      let r = @lib.decode_acas(frame)
      let alt = match r.altitude_ft {
        Some(a) => ",\"altitude\":\{a}"
        None => ",\"altitude\":null"
      }
      let vs = if r.on_ground { "\"on-ground\"" } else { "\"airborne\"" }
      let mv = match r.mv_hex {
        Some(h) => ",\"mv\":\"\{h}\""
        None => ""
      }
      "\"vertical_status\":\{vs},\"cross_link_capability\":\{r.cross_link_capability},\"sensitivity_level\":\{r.sensitivity_level},\"reply_information\":\{r.reply_information}\{alt}\{mv}"
    }
    4 | 5 => {
      let r = @lib.decode_surveillance(frame)
      let fs_text = match r.flight_status_text {
        Some(t) => "\"\{t}\""
        None => "null"
      }
      let extra = match (r.altitude_ft, r.squawk) {
        (Some(a), _) => ",\"altitude\":\{a}"
        (_, Some(s)) => ",\"squawk\":\"\{s}\""
        _ => ""
      }
      "\"flight_status\":\{r.flight_status},\"flight_status_text\":\{fs_text},\"downlink_request\":\{r.downlink_request},\"utility_message\":\{r.utility_message}\{extra}"
    }
    11 => {
      let r = @lib.decode_allcall(frame)
      let ct = match r.capability_text {
        Some(t) => "\"\{t}\""
        None => "null"
      }
      "\"capability\":\{r.capability},\"capability_text\":\{ct}"
    }
    20 | 21 => {
      let r = @lib.decode_commb(frame)
      let extra = match (r.altitude_ft, r.squawk) {
        (Some(a), _) => ",\"altitude\":\{a}"
        (_, Some(s)) => ",\"squawk\":\"\{s}\""
        _ => ""
      }
      // The top MB byte is a format identifier only for the registers that
      // have one (1,0 = 0x10, 2,0 = 0x20, 3,0 = 0x30); for the heuristic
      // registers 4,0/5,0/6,0 it is payload, so the field is reported by
      // its hex byte and never as a guessed register number.
      let fb = ",\"mb_format_byte\":\"\{hex_byte(r.mb_format_byte)}\""
      let reg = match r.register {
        @lib.DataLinkCapability(c) => bds10_json(c)
        @lib.GicbCapability(codes) => {
          let parts : Array[String] = []
          for i = 0; i < codes.length(); i = i + 1 {
            parts.push("\"\{codes[i]}\"")
          }
          ",\"bds\":\"1,7\",\"supported_bds\":[\{parts.join(",")}]"
        }
        @lib.AircraftIdentification(callsign~) =>
          ",\"bds\":\"2,0\",\"callsign\":\"\{json_escape(callsign)}\""
        @lib.AcasRa(ra) => ",\"bds\":\"3,0\"" + ra_json_fields(ra)
        @lib.Unknown => ""
      }
      // The register fields (bds 1,0/1,7/2,0/3,0) follow the format byte;
      // the callsign for BDS 2,0 is part of `reg`.
      let fs_text = match @lib.flight_status_text(r.flight_status) {
        Some(t) => "\"\{t}\""
        None => "null"
      }
      "\"flight_status\":\{r.flight_status},\"flight_status_text\":\{fs_text}\{extra}\{fb}\{reg}"
    }
    _ => ""
  }
}

///|
/// Build the JSON object for an aircraft status message (TC 28).
fn status_json(s : @lib.AircraftStatus) -> String {
  match s {
    @lib.Emergency(e) => {
      let et = match e.emergency_text {
        Some(t) => "\"\{t}\""
        None => "null"
      }
      "\"bds\":\"6,1\",\"typecode\":28,\"subtype\":1,\"emergency_state\":\{e.emergency_state},\"emergency_text\":\{et},\"squawk\":\"\{e.squawk}\""
    }
    @lib.AcasRaBroadcast(ra) =>
      "\"bds\":\"6,1\",\"typecode\":28,\"subtype\":2" + ra_json_fields(ra)
    @lib.Other(subtype~) =>
      "\"bds\":\"6,1\",\"typecode\":28,\"subtype\":\{subtype}"
  }
}

///|
/// RA fields without the leading comma, shared by TC 28 subtype 2 and
/// Comm-B BDS 3,0.
fn ra_json_fields(ra : @lib.AcasRa) -> String {
  let icao = match ra.threat_icao {
    Some(v) => ",\"threat_icao\":\"\{v}\""
    None => ""
  }
  let alt = match ra.threat_altitude_ft {
    Some(v) => ",\"threat_altitude\":\{v}"
    None => ""
  }
  let range = match ra.threat_range_nm {
    Some(v) => ",\"threat_range\":\{fmt_double(v)}"
    None => ""
  }
  let brg = match ra.threat_bearing_deg {
    Some(v) => ",\"threat_bearing\":\{v}"
    None => ""
  }
  ",\"threat_type_indicator\":\{ra.threat_type_indicator},\"issued_ra\":\{ra.issued_ra},\"corrective\":\{ra.corrective},\"downward_sense\":\{ra.downward_sense},\"increased_rate\":\{ra.increased_rate},\"sense_reversal\":\{ra.sense_reversal},\"altitude_crossing\":\{ra.altitude_crossing},\"positive\":\{ra.positive},\"no_below\":\{ra.no_below},\"no_above\":\{ra.no_above},\"no_left\":\{ra.no_left},\"no_right\":\{ra.no_right},\"ra_terminated\":\{ra.ra_terminated},\"multiple_threat\":\{ra.multiple_threat}\{icao}\{alt}\{range}\{brg}"
}

///|
/// Build the JSON object for a target state and status message (TC 29).
fn target_state_json(t : @lib.TargetStateAndStatus) -> String {
  let alt = match t.selected_altitude_ft {
    Some(v) => v.to_string()
    None => "null"
  }
  let baro = match t.baro_pressure_setting_mb {
    Some(v) => fmt_double(v)
    None => "null"
  }
  let hdg = match t.selected_heading_deg {
    Some(v) => fmt_double(v)
    None => "null"
  }
  let opt_bool = fn(v : Bool?) -> String {
    match v {
      Some(b) => b.to_string()
      None => "null"
    }
  }
  "\"bds\":\"6,2\",\"typecode\":29,\"subtype\":\{t.subtype},\"selected_altitude\":\{alt},\"selected_altitude_source\":\"\{t.selected_altitude_source}\",\"baro_pressure_setting\":\{baro},\"selected_heading\":\{hdg},\"nac_p\":\{t.nac_p},\"nic_baro\":\{t.nic_baro},\"sil\":\{t.sil},\"autopilot\":\{opt_bool(t.autopilot)},\"vnav_mode\":\{opt_bool(t.vnav_mode)},\"altitude_hold_mode\":\{opt_bool(t.altitude_hold_mode)},\"approach_mode\":\{opt_bool(t.approach_mode)},\"lnav_mode\":\{opt_bool(t.lnav_mode)},\"tcas_operational\":\{t.tcas_operational}"
}

///|
/// Build the JSON object for an operational status message (TC 31).
fn operational_status_json(o : @lib.OperationalStatus) -> String {
  let nb = match o.nic_baro {
    Some(v) => ",\"nic_baro\":\{v}"
    None => ""
  }
  let ss = match o.sil_supplement {
    Some(v) => ",\"sil_supplement\":\{v}"
    None => ""
  }
  "\"bds\":\"6,5\",\"typecode\":31,\"subtype\":\{o.subtype},\"capability_class\":\{o.capability_class},\"operational_mode\":\{o.operational_mode},\"version\":\{o.version},\"nic_supplement_a\":\{o.nic_supplement_a},\"nac_p\":\{o.nac_p},\"gva\":\{o.gva},\"sil\":\{o.sil},\"hrd\":\{o.hrd}\{nb}\{ss}"
}

///|
/// BDS 1,0 fields in the reference decoder's names.
fn bds10_json(c : @lib.DataLinkCapability) -> String {
  ",\"bds\":\"1,0\",\"config\":\{c.config},\"overlay_command_capability\":\{c.overlay_command_capability},\"acas_operational\":\{c.acas_operational},\"mode_s_subnetwork_version\":\{c.mode_s_subnetwork_version},\"transponder_level5\":\{c.transponder_level5},\"mode_s_specific_services\":\{c.mode_s_specific_services},\"uplink_elm_throughput\":\{c.uplink_elm_throughput},\"downlink_elm_throughput\":\{c.downlink_elm_throughput},\"aircraft_identification_capability\":\{c.aircraft_identification_capability},\"squitter_capability\":\{c.squitter_capability},\"surveillance_identifier_code\":\{c.surveillance_identifier_code},\"common_usage_gicb_capability\":\{c.common_usage_gicb_capability},\"acas_hybrid_surveillance\":\{c.acas_hybrid_surveillance},\"acas_resolution_advisory\":\{c.acas_resolution_advisory},\"acas_rtca_version\":\{c.acas_rtca_version},\"dte_status\":\{c.dte_status}"
}

///|
/// Build the JSON object for a frame's header plus its payload.
fn frame_json(
  frame : @lib.Frame,
  payload : @lib.Adsb,
  latlon : (Double, Double)?,
) -> String {
  let icao = match frame.icao {
    Some(s) => "\"\{s}\""
    None => "null"
  }
  let head = "\"df\":\{frame.df},\"icao\":\{icao},\"crc_valid\":\{frame.crc_valid},\"crc_valid_known\":\{frame.crc_valid_known},\"crc\":\"\{@lib.hex24(frame.crc)}\""
  // Each per-type builder returns the object's fields without the braces, so
  // the header can be prepended without producing duplicate keys.
  let body = match payload {
    @lib.Identification(id) => ident_json(id)
    @lib.AirbornePosition(p) => airborne_json(p)
    @lib.SurfacePosition(s) => surface_json(s)
    @lib.AirborneVelocity(v) => velocity_json(v)
    @lib.AircraftStatus(s) => status_json(s)
    @lib.TargetStateAndStatus(t) => target_state_json(t)
    @lib.OperationalStatus(o) => operational_status_json(o)
    @lib.Reserved(typecode~) => "\"typecode\":\{typecode}"
  }
  let inner = if frame.df == 17 || frame.df == 18 {
    body
  } else {
    surveillance_fields(frame)
  }
  let ll = match latlon {
    Some((la, lo)) =>
      ",\"latitude\":\{fmt_double(la)},\"longitude\":\{fmt_double(lo)}"
    None => ""
  }
  "{\{head},\{inner}\{ll}}"
}

///|
/// Decode one hex frame to either JSON or a human-readable line.
fn decode_one(
  hex : String,
  json : Bool,
  pos_ref : (Double, Double)?,
  icao : String,
) -> String raise Failure {
  let frame = if icao != "" {
    @lib.Frame::parse_with_icao(hex, icao) catch {
      e => raise Failure(e.to_string())
    }
  } else {
    @lib.Frame::parse(hex) catch {
      e => raise Failure(e.to_string())
    }
  }
  let payload = if frame.df == 17 || frame.df == 18 {
    @lib.decode_adsb(frame)
  } else {
    @lib.Reserved(typecode=0)
  }
  // Single-frame CPR only: with a reference, an airborne or surface
  // position frame resolves to lat/lon on its own.
  let latlon : (Double, Double)? = match (payload, pos_ref) {
    (@lib.AirbornePosition(p), Some((la, lo))) =>
      Some(@lib.cpr_airborne_local(p.cpr, la, lo))
    (@lib.SurfacePosition(s), Some((la, lo))) =>
      Some(@lib.cpr_surface_local(s.cpr, la, lo))
    _ => None
  }
  if json {
    frame_json(frame, payload, latlon)
  } else {
    human(frame, payload, latlon)
  }
}

///|
/// Human-readable single-line summary.
fn human(
  frame : @lib.Frame,
  payload : @lib.Adsb,
  latlon : (Double, Double)?,
) -> String {
  let base = "DF\{frame.df} crc=\{frame.crc_valid} crc24=\{@lib.hex24(frame.crc)}"
  let body = if frame.df != 17 && frame.df != 18 {
    match frame.df {
      4 | 5 => {
        let r = @lib.decode_surveillance(frame)
        match r.altitude_ft {
          Some(a) => "surveillance alt=\{a} ft"
          None =>
            match r.squawk {
              Some(sq) => "surveillance squawk=\{sq}"
              None => "surveillance"
            }
        }
      }
      0 | 16 => {
        let r = @lib.decode_acas(frame)
        match r.altitude_ft {
          Some(a) => "acas alt=\{a} ft"
          None => "acas alt unknown"
        }
      }
      11 => {
        let r = @lib.decode_allcall(frame)
        "all-call capability=\{r.capability}"
      }
      20 | 21 => {
        let r = @lib.decode_commb(frame)
        match r.register {
          @lib.AircraftIdentification(callsign~) =>
            "comm-b callsign=\{callsign}"
          @lib.DataLinkCapability(c) =>
            "comm-b bds 1,0 subnetwork=\{c.mode_s_subnetwork_version}"
          @lib.GicbCapability(codes) =>
            "comm-b bds 1,7 supported=\{codes.length()}"
          @lib.AcasRa(ra) => "comm-b bds 3,0 acas-ra issued=\{ra.issued_ra}"
          @lib.Unknown => "comm-b mb=\{hex_byte(r.mb_format_byte)}"
        }
      }
      _ => "no decoder for this DF"
    }
  } else {
    match payload {
      @lib.Identification(id) =>
        "ident callsign=\{id.callsign} category=\{id.category}"
      @lib.AirbornePosition(p) => {
        let alt = match p.altitude_ft {
          Some(a) => "alt=\{a} ft"
          None => "alt unknown"
        }
        "airborne \{alt} cpr(\{p.cpr.lat},\{p.cpr.lon}) odd=\{p.cpr.odd}"
      }
      @lib.SurfacePosition(s) => {
        let gs = match s.groundspeed_kt {
          Some(v) => "gs=\{fmt_double(v)} kt"
          None => "gs unknown"
        }
        "surface mov=\{s.movement} \{gs} cpr(\{s.cpr.lat},\{s.cpr.lon}) odd=\{s.cpr.odd}"
      }
      @lib.AirborneVelocity(v) => {
        let vr = match v.vertical_rate_fpm {
          Some(r) => "vr=\{r} fpm"
          None => "vr unknown"
        }
        "velocity sub=\{v.subtype} \{vr}"
      }
      @lib.AircraftStatus(s) =>
        match s {
          @lib.Emergency(e) => {
            let et = match e.emergency_text {
              Some(t) => t
              None => "reserved"
            }
            "status emergency=\{e.emergency_state} (\{et}) squawk=\{e.squawk}"
          }
          @lib.AcasRaBroadcast(ra) =>
            "status acas-ra issued=\{ra.issued_ra} corrective=\{ra.corrective} downward=\{ra.downward_sense}"
          @lib.Other(subtype~) => "status sub=\{subtype}"
        }
      @lib.TargetStateAndStatus(t) => {
        let alt = match t.selected_altitude_ft {
          Some(a) => "\{a} ft (\{t.selected_altitude_source})"
          None => "none"
        }
        let hdg = match t.selected_heading_deg {
          Some(h) => fmt_double(h)
          None => "none"
        }
        "target-state alt=\{alt} heading=\{hdg}"
      }
      @lib.OperationalStatus(o) =>
        "op-status sub=\{o.subtype} version=\{o.version} nac_p=\{o.nac_p} sil=\{o.sil}"
      @lib.Reserved(typecode~) => "typecode=\{typecode}"
    }
  }
  let ll = match latlon {
    Some((la, lo)) => " pos=(\{fmt_double(la)},\{fmt_double(lo)})"
    None => ""
  }
  "modescope: \{base} \{body}\{ll}"
}

///|
/// A position pair in progress for one aircraft.
struct PairState {
  mut even : @lib.CprPosition?
  mut odd : @lib.CprPosition?
}

///|
/// The usage text, one line per entry. Kept as a value so the entry point
/// and the tests share the exact text the CLI prints.
fn usage_text() -> Array[String] {
  [
    "modescope - decode Mode S / ADS-B frames", "", "  modescope <hex>...        decode each 14- or 28-char hex frame",
    "  modescope --file <path>   decode a feed file, one frame per line", "  modescope --json          emit JSON lines",
    "  modescope --ref lat,lon   resolve single-frame CPR against a reference", "",
    "Feed lines may carry a leading '*' and a trailing ';' as in dump1090", "--raw output; both are stripped.",
  ]
}

///|
/// Decode a feed text (one hex frame per line, `#` comments and blank lines
/// skipped) into one output line per decoded frame. Split out from the file
/// reader so the feed handling - framing, pair state, the JSON/human choice -
/// can be tested without touching the filesystem.
fn decode_feed(
  text : String,
  json : Bool,
  pos_ref : (Double, Double)?,
  icao : String,
) -> Array[String] {
  let out : Array[String] = []
  let pairs : Array[(String, PairState)] = []
  for line in text.split("\n") {
    let raw = line.to_owned()
    let t = trim(raw)
    if t == "" || t.has_prefix("#") {
      continue
    }
    // dump1090 --raw writes "*8D...;" - strip the framing before parse.
    let mut hex = t
    if hex.has_prefix("*") {
      hex = hex[1:].to_owned()
    }
    if hex.has_suffix(";") {
      hex = hex[0:hex.length() - 1].to_owned()
    }
    let frame = if icao != "" {
      @lib.Frame::parse_with_icao(hex, icao) catch {
        _ => continue
      }
    } else {
      @lib.Frame::parse(hex) catch {
        _ => continue
      }
    }
    let payload = if frame.df == 17 || frame.df == 18 {
      @lib.decode_adsb(frame)
    } else {
      @lib.Reserved(typecode=0)
    }
    let mut latlon : (Double, Double)? = None
    match payload {
      @lib.AirbornePosition(p) => {
        let key = frame.icao.unwrap_or("")
        let state = pair_state(pairs, key)
        if p.cpr.odd {
          state.odd = Some(p.cpr)
        } else {
          state.even = Some(p.cpr)
        }
        match (state.even, state.odd) {
          (Some(e), Some(o)) =>
            latlon = @lib.cpr_airborne_pair(e, o, even_newer=!p.cpr.odd)
          // A lone frame is ambiguous, but a reference resolves it the same
          // way a single direct frame with --ref does.
          _ =>
            match pos_ref {
              Some((la, lo)) =>
                latlon = Some(@lib.cpr_airborne_local(p.cpr, la, lo))
              None => ()
            }
        }
      }
      @lib.SurfacePosition(s) => {
        let key = frame.icao.unwrap_or("")
        let state = pair_state(pairs, key)
        if s.cpr.odd {
          state.odd = Some(s.cpr)
        } else {
          state.even = Some(s.cpr)
        }
        match (state.even, state.odd) {
          (Some(e), Some(o)) => {
            let (la, lo) = match pos_ref {
              Some(r) => r
              None => (0.0, 0.0)
            }
            latlon = @lib.cpr_surface_pair(
              e,
              o,
              lat_ref=la,
              lon_ref=lo,
              even_newer=!s.cpr.odd,
            )
          }
          _ =>
            match pos_ref {
              Some((la, lo)) =>
                latlon = Some(@lib.cpr_surface_local(s.cpr, la, lo))
              None => ()
            }
        }
      }
      _ => ()
    }
    out.push(
      if json {
        frame_json(frame, payload, latlon)
      } else {
        human(frame, payload, latlon)
      },
    )
  }
  out
}

///|
/// Read a feed file and return its decoded lines.
fn read_feed(
  path : String,
  json : Bool,
  pos_ref : (Double, Double)?,
  icao : String,
) -> Array[String] raise Failure {
  let text = @fs.read_file_to_string(path) catch {
    _ => raise Failure("cannot read \{path}")
  }
  decode_feed(text, json, pos_ref, icao)
}

///|
/// Find or create the pair state for an ICAO address.
fn pair_state(pairs : Array[(String, PairState)], icao : String) -> PairState {
  for i = 0; i < pairs.length(); i = i + 1 {
    if pairs[i].0 == icao {
      return pairs[i].1
    }
  }
  let s : PairState = { even: None, odd: None, }
  pairs.push((icao, s))
  s
}

///|
/// Trim ASCII whitespace from both ends of a string.
fn trim(s : String) -> String {
  let v = s.clamped_view()
  let mut start = 0
  let mut end = v.length()
  while start < end && v.at(start) <= 32 {
    start = start + 1
  }
  while end > start && v.at(end - 1) <= 32 {
    end = end - 1
  }
  v[start:end].to_owned()
}

///|
/// The outcome of one command-line invocation: the lines to print and the
/// process exit code. Split out of `main` so every branch - help, no
/// arguments, a feed file, direct frames, a bad frame - can be tested
/// without spawning a process.
struct CliResult {
  lines : Array[String]
  code : Int32
}

///|
/// Run the command line against an argument list (with `argv[0]` first),
/// collecting output lines and the exit code instead of printing or
/// exiting.
fn run_cli(args : Array[String]) -> CliResult {
  let out : Array[String] = []
  let opts = parse_args(args) catch {
    e => {
      out.push("modescope: \{e}")
      for line in usage_text() {
        out.push(line)
      }
      return { lines: out, code: 1, }
    }
  }
  if opts.usage || (opts.frames.length() == 0 && opts.file == "") {
    for line in usage_text() {
      out.push(line)
    }
    return { lines: out, code: 0, }
  }
  if opts.file != "" {
    let feed = read_feed(opts.file, opts.json, opts.pos_ref, opts.icao) catch {
      e => {
        out.push("modescope: \{e}")
        return { lines: out, code: 1, }
      }
    }
    for line in feed {
      out.push(line)
    }
  }
  for i = 0; i < opts.frames.length(); i = i + 1 {
    let decoded = decode_one(opts.frames[i], opts.json, opts.pos_ref, opts.icao) catch {
      e => {
        out.push("modescope: \{e}")
        return { lines: out, code: 1, }
      }
    }
    out.push(decoded)
  }
  { lines: out, code: 0, }
}

///|
/// Entry point.
fn main {
  let result = run_cli(@env.args())
  for line in result.lines {
    println(line)
  }
  if result.code != 0 {
    @env.exit(result.code)
  }
}
