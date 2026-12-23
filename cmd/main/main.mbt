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
      let cs = match r.callsign {
        Some(c) => ",\"callsign\":\"\{json_escape(c)}\""
        None => ""
      }
      "\"flight_status\":0\{extra}\{fb}\{cs}"
    }
    _ => ""
  }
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
        match r.callsign {
          Some(c) => "comm-b callsign=\{c}"
          None => "comm-b"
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
/// Print usage text.
fn usage() -> Unit {
  println("modescope - decode Mode S / ADS-B frames")
  println("")
  println("  modescope <hex>...        decode each 14- or 28-char hex frame")
  println("  modescope --file <path>   decode a feed file, one frame per line")
  println("  modescope --json          emit JSON lines")
  println(
    "  modescope --ref lat,lon   resolve single-frame CPR against a reference",
  )
  println("")
  println(
    "Feed lines may carry a leading '*' and a trailing ';' as in dump1090",
  )
  println("--raw output; both are stripped.")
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
          _ => ()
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
          _ => ()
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
/// Read a feed file and print each decoded frame.
fn run_file(
  path : String,
  json : Bool,
  pos_ref : (Double, Double)?,
  icao : String,
) -> Unit raise Failure {
  let text = @fs.read_file_to_string(path) catch {
    _ => raise Failure("cannot read \{path}")
  }
  for line in decode_feed(text, json, pos_ref, icao) {
    println(line)
  }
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
/// Entry point.
fn main {
  let args = @env.args()
  let opts = parse_args(args) catch {
    e => {
      println("modescope: \{e}")
      usage()
      @env.exit(1)
    }
  }
  if opts.usage || (opts.frames.length() == 0 && opts.file == "") {
    usage()
    return
  }
  if opts.file != "" {
    run_file(opts.file, opts.json, opts.pos_ref, opts.icao) catch {
      e => {
        println("modescope: \{e}")
        @env.exit(1)
      }
    }
  }
  for i = 0; i < opts.frames.length(); i = i + 1 {
    let out = decode_one(opts.frames[i], opts.json, opts.pos_ref, opts.icao) catch {
      e => {
        println("modescope: \{e}")
        @env.exit(1)
      }
    }
    println(out)
  }
}
