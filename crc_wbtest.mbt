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
