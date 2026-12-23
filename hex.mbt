///| Low-level byte and hex-string helpers shared by every decoder. The Mode S
/// wire format is a hex string in every practical feeder (dump1090, SBS-1,
/// Beast ASCII), so decoding starts from text and not from a byte array.

///|
/// Decode one hex digit, lower or upper case. Returns -1 for anything else.
fn hex_nibble(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 97 + 10
  } else if c >= 65 && c <= 70 {
    c - 65 + 10
  } else {
    -1
  }
}

///|
/// Decode a hex string of even length into bytes. Returns `None` on odd
/// length or a non-hex character; callers turn that into a decode error.
fn hex_to_bytes(hex : String) -> Bytes? {
  let n = hex.length()
  if n % 2 != 0 {
    return None
  }
  let out = FixedArray::make(n / 2, b'\x00')
  for i = 0; i < n / 2; i = i + 1 {
    let hi = hex_nibble(hex[i * 2].to_int())
    let lo = hex_nibble(hex[i * 2 + 1].to_int())
    if hi < 0 || lo < 0 {
      return None
    }
    out[i] = Int32::to_byte(hi * 16 + lo)
  }
  Some(Bytes::from_array(out))
}

///|
/// Read an unsigned big-endian field of `bits` bits at bit offset `off` from
/// a 7- or 14-byte message. Callers keep the offsets from the specification.
fn get_bits(bytes : Bytes, off : Int32, bits : Int32) -> Int32 {
  let mut v = 0
  for i = 0; i < bits; i = i + 1 {
    let p = off + i
    let bit = (bytes[p / 8].to_int() >> (7 - p % 8)) & 1
    v = (v << 1) | bit
  }
  v
}

///|
/// Read a field as `Int64`, for fields whose raw value can exceed the
/// 32-bit `Int` range on wasm backends.
fn get_bits64(bytes : Bytes, off : Int32, bits : Int32) -> Int64 {
  let mut v = 0L
  for i = 0; i < bits; i = i + 1 {
    let p = off + i
    let bit = (bytes[p / 8].to_int() >> (7 - p % 8)) & 1
    v = (v << 1) | bit.to_int64()
  }
  v
}
