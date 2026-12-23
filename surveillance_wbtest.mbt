///| The DF4/DF5 frames here were built with the reference CRC and decode
/// under DF20/21 address parity; the expected values are what pyModeS
/// prints for them with the same ICAO address.

///|
/// DF4 altitude reply: 38000 ft, flight status 0, no DR, no UM.
test "DF4 altitude reply" {
  let f = Frame::parse("2000183859c38d")
  assert_eq(f.df, 4)
  let r = decode_surveillance(f)
  assert_eq(r.flight_status, 0)
  assert_eq(r.flight_status_text, Some("No alert, no SPI, airborne"))
  assert_eq(r.downlink_request, 0)
  assert_eq(r.utility_message, 0)
  assert_eq(r.altitude_ft, Some(38000))
  assert_eq(r.squawk, None)
}

///|
/// DF5 identity reply: squawk 1200.
test "DF5 identity reply" {
  let f = Frame::parse("28000808182474")
  assert_eq(f.df, 5)
  let r = decode_surveillance(f)
  assert_eq(r.squawk, Some("1200"))
  assert_eq(r.altitude_ft, None)
}

///|
/// Squawk digit packing: 0x0808 is 1200, 0x1111 is 0055, 0x1234 low
/// 13 bits is 2113; these are pyModeS's answers for the same codes.
test "squawk from idcode" {
  assert_eq(squawk_from_idcode(0x0808), "1200")
  assert_eq(squawk_from_idcode(0x1111), "0055")
  assert_eq(squawk_from_idcode(0x1234), "2113")
}

///|
/// DF11 all-call reply: capability 5, ICAO 4840D6.
test "DF11 all-call reply" {
  let f = Frame::parse("5d4840d6f8740f")
  assert_eq(f.df, 11)
  assert_eq(f.icao, Some("4840D6"))
  let r = decode_allcall(f)
  assert_eq(r.capability, 5)
  assert_eq(r.capability_text, Some("Level 2+, airborne"))
}

///|
/// DF21 Comm-B: squawk 1200, MB holds BDS 2,0 with callsign KLM1023.
test "DF21 Comm-B with BDS 2,0 callsign" {
  let f = Frame::parse("a8000808202cc371c32ce076a5e1")
  assert_eq(f.df, 21)
  let r = decode_commb(f)
  assert_eq(r.squawk, Some("1200"))
  assert_eq(r.altitude_ft, None)
  assert_eq(r.mb_format_byte, 0x20)
  assert_eq(r.callsign, Some("KLM1023"))
}

///| Comm-B with a non-2,0 format byte: pyModeS decodes only the header,
/// and so does this decoder — no callsign is claimed.

///|
test "Comm-B without BDS 2,0 format id" {
  let f = Frame::parse("a8000808402cc371c32ce0e6cf2b")
  let r = decode_commb(f)
  assert_eq(r.df, 21)
  assert_eq(r.squawk, Some("1200"))
  assert_eq(r.mb_format_byte, 0x40)
  assert_eq(r.callsign, None)
}

///|
/// DF20 Comm-B altitude reply: 22000 ft, and the MB payload is not BDS
/// 2,0 so there is no callsign.
test "DF20 Comm-B altitude reply" {
  let f = Frame::parse("a0000e38402cc371c32ce0c12b51")
  assert_eq(f.df, 20)
  let r = decode_commb(f)
  assert_eq(r.altitude_ft, Some(22000))
  assert_eq(r.squawk, None)
  assert_eq(r.callsign, None)
}

///|
/// DF0 ACAS reply: airborne, CC 1, SL 4, RI 2, 22000 ft, no MV field.
test "DF0 ACAS reply" {
  let f = Frame::parse("02810e38ad7a98")
  assert_eq(f.df, 0)
  let r = decode_acas(f)
  assert_eq(r.on_ground, false)
  assert_eq(r.cross_link_capability, 1)
  assert_eq(r.sensitivity_level, 4)
  assert_eq(r.reply_information, 2)
  assert_eq(r.altitude_ft, Some(22000))
  assert_eq(r.mv_hex, None)
}

///|
/// DF16 ACAS reply: same header as DF0 plus the 56-bit MV field.
test "DF16 ACAS reply carries MV" {
  let f = Frame::parse("82810e38123456789abcdefaef38")
  assert_eq(f.df, 16)
  let r = decode_acas(f)
  assert_eq(r.on_ground, false)
  assert_eq(r.sensitivity_level, 4)
  assert_eq(r.reply_information, 2)
  assert_eq(r.altitude_ft, Some(22000))
  assert_eq(r.mv_hex, Some("123456789ABCDE"))
}
