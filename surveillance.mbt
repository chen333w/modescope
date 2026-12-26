///| The non-ADS-B downlink formats: DF0 and DF16 (ACAS air-air
/// surveillance), DF4 and DF5 (short surveillance replies carrying altitude
/// or squawk), DF20 and DF21 (Comm-B, the same header plus a 56-bit MB
/// payload), and DF11 (all-call reply, which carries only an address and a
/// capability field). All share the address/parity scheme in which the
/// trailing 24 bits are the CRC XORed with the aircraft address.

///|
/// Flight status, the 3-bit FS field of DF4/5/20/21. `None` for the two
/// reserved codes.
pub fn flight_status_text(fs : Int32) -> String? {
  if fs == 0 {
    Some("No alert, no SPI, airborne")
  } else if fs == 1 {
    Some("No alert, no SPI, on ground")
  } else if fs == 2 {
    Some("Alert, no SPI, airborne")
  } else if fs == 3 {
    Some("Alert, no SPI, on ground")
  } else if fs == 4 {
    Some("Alert, SPI, airborne or on ground")
  } else if fs == 5 {
    Some("No alert, SPI, airborne or on ground")
  } else {
    None
  }
}

///|
/// Decode the 13-bit identity (squawk) field of DF5/DF21 into four octal
/// digits. The field interleaves the A, B, C, D digit pulses with an
/// unused X bit at position 6.
pub fn squawk_from_idcode(idcode : Int32) -> String {
  let bit = fn(pos : Int32) -> Int32 { (idcode >> (12 - pos)) & 1 }
  let a = (bit(5) << 2) | (bit(3) << 1) | bit(1)
  let b = (bit(11) << 2) | (bit(9) << 1) | bit(7)
  let c = (bit(4) << 2) | (bit(2) << 1) | bit(0)
  let d = (bit(12) << 2) | (bit(10) << 1) | bit(8)
  let buf = StringBuilder()
  buf.write_char(Int32::unsafe_to_char(48 + a))
  buf.write_char(Int32::unsafe_to_char(48 + b))
  buf.write_char(Int32::unsafe_to_char(48 + c))
  buf.write_char(Int32::unsafe_to_char(48 + d))
  buf.to_string()
}

///|
/// A decoded DF4 or DF5 short surveillance reply.
pub(all) struct SurveillanceReply {
  df : Int32
  flight_status : Int32
  flight_status_text : String?
  downlink_request : Int32
  utility_message : Int32
  /// Altitude for DF4; `None` for DF5.
  altitude_ft : Int32?
  /// Squawk for DF5; `None` for DF4.
  squawk : String?
}

///|
/// Decode DF4 (altitude) or DF5 (identity). The 13-bit AC/ID field sits
/// at bits 19..31 of both.
pub fn decode_surveillance(frame : Frame) -> SurveillanceReply {
  let df = frame.df
  let fs = get_bits(frame.bytes, 5, 3)
  let dr = get_bits(frame.bytes, 8, 5)
  let um = get_bits(frame.bytes, 13, 6)
  let ac_or_id = get_bits(frame.bytes, 19, 13)
  let altitude_ft = if df == 4 { altitude_code_to_ft(ac_or_id) } else { None }
  let squawk = if df == 5 { Some(squawk_from_idcode(ac_or_id)) } else { None }
  {
    df,
    flight_status: fs,
    flight_status_text: flight_status_text(fs),
    downlink_request: dr,
    utility_message: um,
    altitude_ft,
    squawk,
  }
}

///|
/// A decoded DF0 or DF16 ACAS air-air reply.
pub(all) struct AcasReply {
  df : Int32
  on_ground : Bool
  cross_link_capability : Int32
  sensitivity_level : Int32
  reply_information : Int32
  altitude_ft : Int32?
  /// The 56-bit MV field as 14 upper-case hex digits, for DF16.
  mv_hex : String?
}

///|
/// Decode DF0 (56-bit) or DF16 (112-bit) ACAS replies. The field layout is
/// shared: VS at bit 5, CC at 6, SL at 8..10, RI at 13..16, AC at 19..31.
pub fn decode_acas(frame : Frame) -> AcasReply {
  let df = frame.df
  let vs = get_bits(frame.bytes, 5, 1)
  let cc = get_bits(frame.bytes, 6, 1)
  let sl = get_bits(frame.bytes, 8, 3)
  let ri = get_bits(frame.bytes, 13, 4)
  let ac = get_bits(frame.bytes, 19, 13)
  let mv_hex = if df == 16 { Some(hex56(frame.payload_me())) } else { None }
  {
    df,
    on_ground: vs == 1,
    cross_link_capability: cc,
    sensitivity_level: sl,
    reply_information: ri,
    altitude_ft: altitude_code_to_ft(ac),
    mv_hex,
  }
}

///|
/// Format a 56-bit value as 14 upper-case hex digits, no prefix.
fn hex56(v : Int64) -> String {
  let digits = "0123456789ABCDEF"
  let buf = StringBuilder()
  for i = 0; i < 14; i = i + 1 {
    let shift = (13 - i) * 4
    let nib = ((v >> shift) & 0xFL).to_int()
    buf.write_char(digits.get_char(nib).unwrap())
  }
  buf.to_string()
}

///|
/// A decoded DF11 all-call reply: capability field and the address it
/// carries directly, not via parity.
pub(all) struct AllCallReply {
  capability : Int32
  capability_text : String?
}

///|
/// Capability text for the 3-bit CA field of DF11.
pub fn capability_text(ca : Int32) -> String? {
  if ca == 0 {
    Some("Level 1")
  } else if ca == 1 || ca == 2 || ca == 3 {
    None
  } else if ca == 4 {
    Some("Level 2+, on-ground")
  } else if ca == 5 {
    Some("Level 2+, airborne")
  } else if ca == 6 {
    Some("Level 2+, airborne or on-ground")
  } else {
    Some("DR != 0 or FS in (2,3,4,5), airborne or on-ground")
  }
}

///|
/// Decode DF11.
pub fn decode_allcall(frame : Frame) -> AllCallReply {
  let ca = get_bits(frame.bytes, 5, 3)
  { capability: ca, capability_text: capability_text(ca), }
}

///|
/// The Comm-B registers this library decodes: the four that carry a format
/// identifier or a fixed structure. The heuristic registers 4,0/5,0/6,0 are
/// not guessed from the payload alone.
pub(all) enum CommBRegister {
  /// BDS 1,0, data link capability report (format byte 0x10).
  DataLinkCapability(DataLinkCapability)
  /// BDS 1,7, common usage GICB capability report (capability map).
  GicbCapability(Array[String])
  /// BDS 2,0, aircraft identification (format byte 0x20).
  AircraftIdentification(callsign~ : String)
  /// BDS 3,0, ACAS active resolution advisory (format byte 0x30).
  AcasRa(AcasRa)
  /// The MB payload did not match any format-identified register; the raw
  /// bytes are still available through `mb_format_byte` and the frame.
  Unknown
}

///|
/// A decoded Comm-B reply (DF20 altitude + MB, or DF21 identity + MB).
/// The MB payload is matched against the format-identified registers only;
/// for the heuristic registers 4,0/5,0/6,0 the same byte is payload (a
/// status bit and the top of a value), so it is exposed as `mb_format_byte`
/// and never as a guessed register number.
pub(all) struct CommBReply {
  df : Int32
  /// The 3-bit FS field of the Comm-B header (bits 5..7).
  flight_status : Int32
  altitude_ft : Int32?
  squawk : String?
  /// The first eight bits of MB. This is a format identifier only for
  /// BDS 1,0 / 1,7 / 2,0 / 3,0; for the heuristic registers 4,0/5,0/6,0 the
  /// same byte is payload, so it is exposed as `mb_format_byte` and not as
  /// a register number.
  mb_format_byte : Int32
  /// The decoded register, or `Unknown`.
  register : CommBRegister
  /// Callsign when the MB payload is BDS 2,0 (top byte 0x20 and every
  /// slot a valid character); `None` otherwise.
  callsign : String?
}

///|
/// Classify and decode a 56-bit Comm-B MB payload. Checked in the order the
/// format-identified registers are defined: 1,0 (byte 0x10), 1,7 (map), 2,0
/// (byte 0x20), 3,0 (byte 0x30).
pub fn decode_commb_payload(mb : Int64) -> CommBRegister {
  let top = ((mb >> 48) & 0xFFL).to_int()
  if top == 0x10 && is_bds10(mb) {
    DataLinkCapability(decode_bds10(mb))
  } else if is_bds17(mb) {
    GicbCapability(gicb_supported(mb))
  } else if top == 0x20 {
    let cs = callsign(mb & 0xFFFFFFFFFFFFL)
    // Every slot must be in the callsign alphabet: a `#`-containing string
    // is not a BDS 2,0 report. An all-space payload trims to "" and is.
    if cs.contains("#") {
      Unknown
    } else {
      AircraftIdentification(callsign=cs)
    }
  } else if is_bds30(mb) {
    AcasRa(decode_acas_ra(mb))
  } else {
    Unknown
  }
}

///|
/// Decode DF20 or DF21's header and the MB payload's register.
pub fn decode_commb(frame : Frame) -> CommBReply {
  let df = frame.df
  let fs = get_bits(frame.bytes, 5, 3)
  let ac_or_id = get_bits(frame.bytes, 19, 13)
  let altitude_ft = if df == 20 { altitude_code_to_ft(ac_or_id) } else { None }
  let squawk = if df == 21 { Some(squawk_from_idcode(ac_or_id)) } else { None }
  let mb = frame.payload_me()
  let mb_format_byte = ((mb >> 48) & 0xFFL).to_int()
  let register = decode_commb_payload(mb)
  let callsign = match register {
    AircraftIdentification(callsign~) => Some(callsign)
    _ => None
  }
  {
    df,
    flight_status: fs,
    altitude_ft,
    squawk,
    mb_format_byte,
    register,
    callsign,
  }
}
