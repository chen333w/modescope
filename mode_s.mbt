///| Mode S frame layer: everything that is true of a frame before any
/// downlink format's payload is interpreted. 56-bit and 112-bit frames carry
/// the same 5-bit downlink format, the same address/parity scheme, and the
/// same CRC-24 over the whole frame.

///|
/// Why a hex string is not a Mode S frame.
pub suberror FrameError {
  /// The hex text is not a valid 14- or 28-character frame.
  BadHex(hex~ : String)
}

///|
/// Render a frame error.
pub fn FrameError::to_string(self : FrameError) -> String {
  match self {
    BadHex(hex~) =>
      "\{hex}: expected 14 (56-bit) or 28 (112-bit) hex characters"
  }
}

///|
/// A decoded Mode S frame header. `df` splits into short (56-bit) and long
/// (112-bit) families: DF0, 4, 5 and 11 are short; 16, 17, 18, 19, 20 and 21
/// are long. `icao` is the 24-bit address when the format carries it
/// directly or recovers it from the parity; `None` when the format does not
/// identify a single aircraft (DF0/4/5/16/20/21 carry an ICAO only when the
/// caller knows the address the parity was XORed with, so it is not
/// recovered from the frame alone).
pub(all) struct Frame {
  df : Int32
  /// 24-bit ICAO address, uppercased hex, when known from the frame itself.
  icao : String?
  /// True when the frame's parity is known good. DF17/18 check against a
  /// zero remainder; DF0/4/5/16/20/21 carry address parity and check against
  /// an ICAO address supplied with `Frame::parse_with_icao`. DF11's parity
  /// is interrogator-dependent and is reported as `crc_valid_known = false`.
  crc_valid : Bool
  /// Whether `crc_valid` could be decided at all. DF11 and address-parity
  /// formats without an ICAO hint cannot; a caller must not read `false` as
  /// "bad parity" for them.
  crc_valid_known : Bool
  /// Raw 24-bit CRC remainder. Zero for a clean DF17/18; equals the ICAO
  /// address for address-parity downlinks when the parity is over the
  /// payload only.
  crc : Int32
  /// The frame bytes.
  bytes : Bytes
}

///|
/// Parse a hex string into a checked frame. Accepts exactly the two Mode S
/// lengths: 28 hex chars (112-bit long frame) or 14 (56-bit short frame).
/// Any other length or non-hex character is `BadHex`.
pub fn Frame::parse(hex : String) -> Frame raise FrameError {
  let cleaned = trim_ascii_space(hex.clamped_view())
  let b = match hex_to_bytes(cleaned) {
    Some(b) => b
    None => raise BadHex(hex~)
  }
  let bits = b.length() * 8
  if bits != 56 && bits != 112 {
    raise BadHex(hex~)
  }
  let df = get_bits(b, 0, 5)
  let crc = crc24(b)
  // Which formats put the address where, per ICAO Annex 10 §3.1.2.3.2-3.4:
  //   DF11 all-call reply: AA field sits in bits 8..31.
  //   DF17/18 extended squitter: AA field in bits 8..31 and the last 24
  //   bits are a plain CRC that must sum to zero.
  //   DF0/4/5/16/20/21: parity is XORed with the aircraft address, so the
  //   remainder is the address when the frame is clean; without an
  //   independent address there is no validity verdict.
  let mut icao : String? = None
  let mut crc_valid = false
  let mut crc_valid_known = false
  if df == 11 || df == 17 || df == 18 {
    icao = Some(hex24(get_bits(b, 8, 24)))
  }
  if df == 17 || df == 18 {
    crc_valid = crc == 0
    crc_valid_known = true
  }
  { df, icao, crc_valid, crc_valid_known, crc, bytes: b, }
}

///|
/// Parse a frame using a known ICAO address. For the address-parity formats
/// (DF0/4/5/16/20/21) the trailing 24 bits are the CRC XORed with the
/// address, so with the address supplied the frame validates exactly: the
/// remainder must equal the address. For DF11 the parity is the CI field
/// and an address hint does not change the verdict; that format stays
/// `crc_valid_known = false`. DF17/18 ignore the hint: their parity is
/// self-contained.
pub fn Frame::parse_with_icao(
  hex : String,
  icao_hint : String,
) -> Frame raise FrameError {
  let f = Frame::parse(hex)
  let hint = uppercase_hex(icao_hint)
  let hint_val = match hex_to_bytes(hint) {
    Some(b) if b.length() == 3 =>
      (b[0].to_int() << 16) | (b[1].to_int() << 8) | b[2].to_int()
    _ => raise BadHex(hex=icao_hint)
  }
  if f.df == 11 {
    return f
  }
  if f.df == 17 || f.df == 18 {
    return { ..f, icao: Some(hint), }
  }
  let valid = f.crc == hint_val
  { ..f, icao: Some(hint), crc_valid: valid, crc_valid_known: true, }
}

///|
/// Upper-case ASCII letters of a string; used for ICAO address hints.
fn uppercase_hex(s : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < s.length(); i = i + 1 {
    let c = s.get_char(i).unwrap()
    if c >= 'a' && c <= 'f' {
      buf.write_char(Int32::unsafe_to_char(c.to_int() - 32))
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Format a 24-bit value as six upper-case hex digits. ICAO addresses are
/// conventionally written this way on every feed a user will compare with.
pub fn hex24(v : Int32) -> String {
  let buf = StringBuilder()
  let digits = "0123456789ABCDEF"
  for i = 0; i < 6; i = i + 1 {
    let shift = (5 - i) * 4
    let nib = (v >> shift) & 0xF
    let d = digits.get_char(nib).unwrap()
    buf.write_char(d)
  }
  buf.to_string()
}

///|
/// Strip leading and trailing ASCII whitespace from a line of input. Feed
/// files are line-oriented and commonly carry a trailing newline.
fn trim_ascii_space(s : StringView) -> String {
  let mut start = 0
  let mut end = s.length()
  while start < end && s.at(start) <= 0x20 {
    start = start + 1
  }
  while end > start && s.at(end - 1) <= 0x20 {
    end = end - 1
  }
  let buf = StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(s.get_char(i).unwrap())
  }
  buf.to_string()
}

///|
/// The 56-bit ME payload of a long frame (bits 32..87), as a signed 64-bit
/// integer with the top 8 bits clear.
pub fn Frame::payload_me(self : Frame) -> Int64 {
  get_bits64(self.bytes, 32, 56)
}

///|
/// The ADS-B / Comm-B type code, the top 5 bits of the payload.
pub fn Frame::typecode(self : Frame) -> Int32 {
  get_bits(self.bytes, 32, 5)
}
