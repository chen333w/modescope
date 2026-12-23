///|
/// Altitude code vectors: expected values come from the Table in
/// pyModeS `_altcode.py`, which is an independent transcription of the
/// same ICAO Annex 10 / DO-260B table. Q = 1 values are linear 25 ft
/// steps; the Gillham values are the reflected Gray code path.
test "Q = 1 linear altitude" {
  assert_eq(altitude_code_to_ft(0x10), Some(-1000))
  assert_eq(altitude_code_to_ft(0x12), Some(-950))
  assert_eq(altitude_code_to_ft(0x0E38), Some(22000))
  assert_eq(altitude_code_to_ft(0x25B9), Some(8425))
  assert_eq(altitude_code_to_ft(0x3A1C), Some(40900))
}

///|
/// Q = 0 Gillham altitude, the 100 ft path.
test "Gillham altitude" {
  assert_eq(altitude_code_to_ft(0x0500), Some(-1100))
  assert_eq(altitude_code_to_ft(0x0600), Some(14500))
  assert_eq(altitude_code_to_ft(0x0700), Some(14600))
  assert_eq(altitude_code_to_ft(0x0B88), Some(20800))
  assert_eq(altitude_code_to_ft(0x3808), Some(29200))
}

///|
/// The field all zero is "altitude unknown", and M = 1 is the meter
/// encoding this decoder does not implement; both answer None.
test "unknown and unsupported altitude codes" {
  assert_eq(altitude_code_to_ft(0), None)
  assert_eq(altitude_code_to_ft(0x0050), None)
  assert_eq(altitude_code_to_ft(0x0358), None)
  assert_eq(altitude_code_to_ft(0x1F28), None)
  assert_eq(altitude_code_to_ft(0x0E40), None)
}

///|
/// Extended squitter lays the 12-bit AC field out with the M bit
/// omitted; inserting the zero restores the 13-bit form. The 38000 ft
/// message 8D40621D58C382D690C8AC2863A7 has AC12 = 0xC38.
test "ES altitude inserts the zero M bit" {
  assert_eq(altitude_es_to_ft(0xC38), Some(38000))
  assert_eq(altitude_es_to_ft(0xC39), Some(38025))
}
