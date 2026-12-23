///| ICAO 6-bit aircraft identification, used by ADS-B BDS 0,8 (TC 1-4) and
/// Comm-B BDS 2,0. Eight slots of six bits each; slot value 1-26 is A-Z,
/// 32 is space, 48-57 is 0-9; anything else is not a legal character and is
/// rendered as `#` so a bad payload stays visible.

///|
/// Decode one 6-bit slot.
fn callsign_char(v : Int32) -> Char {
  if v >= 1 && v <= 26 {
    Int32::unsafe_to_char(v + 64)
  } else if v == 32 {
    ' '
  } else if v >= 48 && v <= 57 {
    Int32::unsafe_to_char(v)
  } else {
    '#'
  }
}

///|
/// Decode the 48-bit identification field (8 x 6 bits, most significant
/// pair first) into eight raw characters, preserving interior spaces and
/// `#` for invalid slots.
pub fn callsign_raw(bits48 : Int64) -> String {
  let buf = StringBuilder()
  for i = 0; i < 8; i = i + 1 {
    let shift = (7 - i) * 6
    let slot = ((bits48 >> shift) & 0x3FL).to_int()
    buf.write_char(callsign_char(slot))
  }
  buf.to_string()
}

///|
/// Decode a callsign and strip leading and trailing spaces. Interior
/// spaces are kept: some registrations contain them as padding in the
/// middle, and trimming them would change the reported callsign.
pub fn callsign(bits48 : Int64) -> String {
  let raw = callsign_raw(bits48)
  let mut start = 0
  let mut end = raw.length()
  while start < end && raw.get_char(start).unwrap() == ' ' {
    start = start + 1
  }
  while end > start && raw.get_char(end - 1).unwrap() == ' ' {
    end = end - 1
  }
  let buf = StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(raw.get_char(i).unwrap())
  }
  buf.to_string()
}
