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
