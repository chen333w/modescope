///|
/// Known DF17 frame from the ICAO example set: parity must check to zero.
test "crc of a DF17 identification frame is zero" {
  let m = hex_to_bytes("8D4840D6202CC371C32CE0576098").unwrap()
  assert_eq(crc24(m), 0)
  assert_true(crc_ok(m))
}

///|
/// Same frame with one bit flipped must not check.
test "crc rejects a flipped bit" {
  let m = hex_to_bytes("8D4840D6202CC371C32CE0576099").unwrap()
  assert_true(crc24(m) != 0)
}

///|
/// The recurrence on the outgoing bit: the DF4 frame 2000183859c38d has
/// its parity XORed with 4840D6, so the remainder over the whole frame is
/// the address. A recurrence that XORs the incoming bit into the decision
/// gave D4D3CB here while still returning 0 for DF17.
test "crc remainder recovers the address from address parity" {
  let m = hex_to_bytes("2000183859c38d").unwrap()
  assert_eq(crc24(m), 0x4840D6)
}

///|
/// Address parity over a 56-bit Comm-B-like frame and the all-call reply
/// (whose parity is its own CRC, no address): both must be zero when the
/// parity is right.
test "crc zero on a valid all-call reply" {
  let m = hex_to_bytes("5d4840d6f8740f").unwrap()
  assert_eq(crc24(m), 0)
}

///|
/// The parity a transmitter should append to the data bits of the DF4
/// frame is the remainder of the 32 data bits, which the frame holds as
/// 0x59c38d XOR 4840D6 = 0x11835B.
test "parity_of returns the data CRC" {
  let m = hex_to_bytes("2000183859c38d").unwrap()
  assert_eq(parity_of(m, 32), 0x11835B)
}

///|
/// A DF4 frame whose parity is not the address it claims: the remainder
/// is 9CC565 while the CSV address column says 4CA565. pyModeS derives the
/// same 9CC565, so this is a property of the frame, not of a decoder.
test "a corrupted address-parity frame recovers its true remainder" {
  let m = hex_to_bytes("A03F40002EC423613A3527BE77D1").unwrap()
  assert_eq(crc24(m), 0x9CC565)
}

///|

///|
/// Pull the error text out of a failed parse.
fn parse_error(hex : String) -> String {
  let _ = Frame::parse(hex) catch { e => return e.to_string() }
  ""
}

///|
/// Pull the error text out of a failed parse_with_icao.
fn parse_hint_error(hex : String, icao : String) -> String {
  let _ = Frame::parse_with_icao(hex, icao) catch { e => return e.to_string() }
  ""
}

///|
/// Frame::parse accepts lower-case hex and surrounding whitespace, and
/// rejects wrong lengths and non-hex with BadHex.
test "Frame::parse accepts lower case and whitespace, rejects bad text" {
  let f = Frame::parse("  8d4840d6202cc371c32ce0576098 \n")
  assert_eq(f.df, 17)
  assert_eq(f.icao, Some("4840D6"))
  assert_eq(f.crc_valid, true)
  let short = Frame::parse("2000183859c38d")
  assert_eq(short.df, 4)
  assert_eq(short.crc, 0x4840D6)
  let e1 = parse_error("1234")
  assert_true(e1.contains("expected 14 (56-bit) or 28 (112-bit)"))
  let e2 = parse_error("2000183859c38g")
  assert_true(e2.contains("expected 14 (56-bit) or 28 (112-bit)"))
  let e3 = parse_error("2000183859")
  assert_true(e3.contains("expected 14 (56-bit) or 28 (112-bit)"))
}

///|
/// parse_with_icao: address-parity formats validate against the hint,
/// DF17/18 keep their self-contained verdict, DF11 stays unknown.
test "parse_with_icao validates address parity formats" {
  let df4 = Frame::parse_with_icao("2000183859c38d", "4840d6")
  assert_eq(df4.icao, Some("4840D6"))
  assert_eq(df4.crc_valid, true)
  assert_eq(df4.crc_valid_known, true)
  let wrong = Frame::parse_with_icao("2000183859c38d", "ABCDEF")
  assert_eq(wrong.crc_valid, false)
  assert_eq(wrong.crc_valid_known, true)
  let df11 = Frame::parse_with_icao("5d4840d6f8740f", "4840D6")
  assert_eq(df11.crc_valid_known, false)
  assert_eq(df11.crc_valid, false)
  // DF17/18 carry their own address and self-checking parity: a hint does
  // not override the address in the frame (pyModeS also keeps 4840D6 when
  // given a different hint).
  let df17 = Frame::parse_with_icao("8D4840D6202CC371C32CE0576098", "abcdef")
  assert_eq(df17.icao, Some("4840D6"))
  assert_eq(df17.crc_valid, true)
  let bad = parse_hint_error("2000183859c38d", "4840D")
  assert_true(bad.contains("4840D"))
}

///|
/// CPR pairs whose latitude zone falls past 270 degrees (southern
/// latitudes) wrap back into negative degrees. Reference values from
/// pyModeS position.airborne_position_pair.
test "airborne pair wraps southern latitude zones" {
  let (lat, lon) = cpr_airborne_pair(
    CprPosition::{ odd: false, lat: 35222, lon: 16543, altitude_ft: None, },
    CprPosition::{ odd: true, lat: 66864, lon: 30911, altitude_ft: None, },
    even_newer=true,
  ).unwrap()
  assert_true((lat - -88.38766479492188).abs() < 0.000000001)
  assert_true((lon - 45.43670654296875).abs() < 0.000000001)
  let (lat2, lon2) = cpr_airborne_pair(
    CprPosition::{ odd: false, lat: 102186, lon: 113447, altitude_ft: None, },
    CprPosition::{ odd: true, lat: 552, lon: 116755, altitude_ft: None, },
    even_newer=false,
  ).unwrap()
  assert_true((lat2 - -79.29633706302968).abs() < 0.000000001)
  assert_true((lon2 - -4.36920166015625).abs() < 0.000000001)
}

///|
/// A pair straddling an NL zone boundary is rejected (pyModeS returns
/// None for the same pair).
test "airborne pair rejects an NL mismatch" {
  let even = CprPosition::{
    odd: false,
    lat: 30205,
    lon: 17685,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 6643,
    lon: 10715,
    altitude_ft: None,
  }
  assert_true(cpr_airborne_pair(even, odd, even_newer=true) is None)
  assert_true(cpr_airborne_pair(even, odd, even_newer=false) is None)
}

///|
/// A pair crossing the date line folds its longitude back into
/// [-180, 180]. pyModeS airborne_position_pair on the same raw fields.
test "airborne pair folds longitude past 180" {
  let even = CprPosition::{
    odd: false,
    lat: 65287,
    lon: 13593,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 41117,
    lon: 29676,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_airborne_pair(even, odd, even_newer=true).unwrap()
  assert_true((lat - 68.98860168457031).abs() < 0.000000001)
  assert_true((lon - -49.65074811662947).abs() < 0.000000001)
  let (lat2, lon2) = cpr_airborne_pair(even, odd, even_newer=false).unwrap()
  assert_true((lat2 - 69.03273243015094).abs() < 0.000000001)
  assert_true((lon2 - -49.92462158203125).abs() < 0.000000001)
}

///|
/// Surface pair returns None for a pair whose even and odd frames land in
/// different NL zones, matching pyModeS surface_position_pair.
test "surface pair rejects an NL mismatch" {
  let even = CprPosition::{
    odd: false,
    lat: 89845,
    lon: 34837,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 95531,
    lon: 93024,
    altitude_ft: None,
  }
  assert_true(
    cpr_surface_pair(even, odd, lat_ref=52.0, lon_ref=4.0, even_newer=true)
    is None,
  )
}

///|
/// Surface and airborne local decode against southern, far-eastern and
/// polar references, as pyModeS position.*_with_ref reports.
test "local decode against reference corners" {
  let surf = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let (la, lo) = cpr_surface_local(surf, -33.9, 151.2)
  assert_true((la - -33.17695999145508).abs() < 0.000000001)
  assert_true((lo - 151.00594024658204).abs() < 0.000000001)
  let (la2, lo2) = cpr_surface_local(surf, 64.0, 179.5)
  assert_true((la2 - 64.32304000854492).abs() < 0.000000001)
  assert_true((lo2 - 179.61188049316408).abs() < 0.000000001)
  let air = CprPosition::{
    odd: false,
    lat: 93000,
    lon: 51372,
    altitude_ft: None,
  }
  let (la3, lo3) = cpr_airborne_local(air, -33.9, 151.2)
  assert_true((la3 - -31.7427978515625).abs() < 0.000000001)
  assert_true((lo3 - 151.00191004136028).abs() < 0.000000001)
  // Near the date line pyModeS leaves the longitude at 185.43; the decoder
  // folds it into [-180, 180) so the result is a valid longitude.
  let (la4, lo4) = cpr_airborne_local(air, 64.0, 179.5)
  assert_true((la4 - 64.2572021484375).abs() < 0.000000001)
  assert_true((lo4 - -174.57317645733173).abs() < 0.000000001)
  // A reference just west of the date line and a frame whose zone base
  // lands past -180 folds back the other way.
  let (la5, lo5) = cpr_airborne_local(air, 0.0, -179.5)
  assert_true((la5 - -1.7427978515625).abs() < 0.000000001)
  assert_true((lo5 - 179.34063410354872).abs() < 0.000000001)
}
