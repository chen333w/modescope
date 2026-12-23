///|
/// Callsign vectors. `KLM1023` is the identification message published
/// with the well-known ADS-B test frame 8D4840D6202CC371C32CE0576098;
/// the slot values below fix the alphabet's edges (A, Z, space, 0, 9,
/// and the invalid values rendered as `#`) against pyModeS.
test "callsign decodes the KLM1023 test frame" {
  assert_eq(callsign(0x2CC371C32CE0), "KLM1023")
}

///|
/// Each slot's edge value, with the rest of the 6-bit slots zero so the
/// invalid zero slots render as `#`.
test "callsign alphabet edges" {
  assert_eq(callsign_raw(0L), "########")
  assert_eq(callsign_raw(1L << 42), "A#######")
  assert_eq(callsign_raw(26L << 42), "Z#######")
  assert_eq(callsign_raw(32L << 42), " #######")
  assert_eq(callsign_raw(48L << 42), "0#######")
  assert_eq(callsign_raw(57L << 42), "9#######")
  assert_eq(callsign_raw(27L << 42), "########")
  assert_eq(callsign_raw(31L << 42), "########")
  assert_eq(callsign_raw(58L << 42), "########")
  assert_eq(callsign_raw(63L << 42), "########")
}

///|
/// Leading and trailing spaces are stripped but interior ones stay.
test "callsign trims only the ends" {
  // " AB CD  " as eight 6-bit slots: space A B space C D space space
  let slots = [32L, 1L, 2L, 32L, 3L, 4L, 32L, 32L]
  let mut bits = 0L
  for i = 0; i < 8; i = i + 1 {
    bits = (bits << 6) | slots[i]
  }
  assert_eq(callsign(bits), "AB CD")
}
