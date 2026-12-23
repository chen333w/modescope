///| Mode S CRC-24 (ICAO Annex 10 Vol IV, §3.1.2.3). The generator is
/// `x^24 + x^23 + x^22 + x^21 + x^20 + x^19 + x^18 + x^17 + x^16 + x^15 + x^14
/// + x^13 + x^12 + x^10 + x^3 + 1`, written here as the 25-bit value
/// `0x1FFF409`. 56-bit and 112-bit messages share the same polynomial; only
/// the input length changes.

///|
/// The 25-bit generator including the implicit x^24 term, without it.
const CRC_POLY : Int32 = 0x1FFF409 & 0xFFFFFF

///|
/// Run the CRC over the first `bits` bits of the message and return the
/// 24-bit remainder.
pub fn crc24_bits(bytes : Bytes, bits : Int32) -> Int32 {
  let mut reg = 0
  for i = 0; i < bits; i = i + 1 {
    let bit = (bytes[i / 8].to_int() >> (7 - i % 8)) & 1
    // Long division: shift the next data bit in at the bottom, and when the
    // bit shifted out of the top was 1, reduce by the generator. The test is
    // on the outgoing bit alone. XORing the incoming bit into the decision
    // is a different recurrence: it still gives zero on a self-consistent
    // DF17 frame, but it recovers the wrong address from the parity of an
    // address-parity frame such as DF4.
    let top = (reg >> 23) & 1
    reg = ((reg << 1) | bit) & 0xFFFFFF
    if top != 0 {
      reg = reg ^ CRC_POLY
    }
  }
  reg
}

///|
/// CRC over the whole message. Zero means the trailing 24 bits are the
/// correct parity for the frame, which is the DF17/DF18 acceptance test.
pub fn crc24(bytes : Bytes) -> Int32 {
  crc24_bits(bytes, bytes.length() * 8)
}

///|
/// The 24 parity bits a transmitter would append to the first `bits` bits:
/// the remainder pushed through 24 zero shifts.
pub fn parity_of(bytes : Bytes, bits : Int32) -> Int32 {
  let mut reg = crc24_bits(bytes, bits)
  for i = 0; i < 24; i = i + 1 {
    let top = (reg >> 23) & 1
    reg = (reg << 1) & 0xFFFFFF
    if top != 0 {
      reg = reg ^ CRC_POLY
    }
  }
  reg
}

///|
/// Check a full frame's parity.
pub fn crc_ok(bytes : Bytes) -> Bool {
  crc24(bytes) == 0
}
