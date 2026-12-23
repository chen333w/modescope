///| Altitude code (AC) decoding for the 13-bit field in DF0/4/16/20 and the
/// 12-bit field in DF17 extended squitter type codes 9-18, 20-22. Both use
/// the same Q-bit encoding; the Gillham (Gray) path applies when Q = 0.

///|
/// Decode the 13-bit AC field to feet. `None` when the field is the
/// "altitude unknown" code (all zero) or an invalid Gillham code (n100 in
/// {0, 5, 6}, M = 1 meter encoding).
pub fn altitude_code_to_ft(ac : Int32) -> Int32? {
  if ac == 0 {
    return None
  }
  let m_bit = (ac >> 6) & 1
  let q_bit = (ac >> 4) & 1
  if m_bit == 0 && q_bit == 1 {
    // 25 ft linear: drop M and Q, the remaining 11 bits are N.
    let n = ((ac >> 2) & 0x7E0) | ((ac >> 1) & 0x10) | (ac & 0xF)
    return Some(n * 25 - 1000)
  }
  if m_bit == 0 && q_bit == 0 {
    // 100 ft Gillham. Rearrange the named bits into two counters per
    // DO-260B: D2 D4 A1 A2 A4 B1 B2 B4 as the 500-ft Gray counter and
    // C1 C2 C4 as the 100-ft Gray counter.
    let b = fn(pos : Int32) -> Int32 { (ac >> (12 - pos)) & 1 }
    let c1 = b(0)
    let a1 = b(1)
    let c2 = b(2)
    let a2 = b(3)
    let c4 = b(4)
    let a4 = b(5)
    let b1 = b(7)
    let b2 = b(9)
    let d2 = b(10)
    let b4 = b(11)
    let d4 = b(12)
    let gc500 = (d2 << 7) |
      (d4 << 6) |
      (a1 << 5) |
      (a2 << 4) |
      (a4 << 3) |
      (b1 << 2) |
      (b2 << 1) |
      b4
    let gc100 = (c1 << 2) | (c2 << 1) | c4
    let n500 = gray_to_int(gc500)
    let mut n100 = gray_to_int(gc100)
    if n100 == 0 || n100 == 5 || n100 == 6 {
      return None
    }
    if n100 == 7 {
      n100 = 5
    }
    if n500 % 2 == 1 {
      n100 = 6 - n100
    }
    return Some(n500 * 500 + n100 * 100 - 1300)
  }
  None
}

///|
/// Decode the 12-bit AC field of an extended squitter (TC 9-18, 20-22).
/// The 12 bits are the 13-bit field with the M bit removed: the layout is
/// C1 A1 C2 A2 C4 A4 B1 Q B2 D2 B4 D4, so Q sits at bit 4 and the rest
/// lines up after inserting a zero M bit at position 6.
pub fn altitude_es_to_ft(ac12 : Int32) -> Int32? {
  // Insert a zero M bit at position 6: top 6 bits shift left by 7, bottom
  // 6 bits keep their place. The 13-bit decoder then handles both Q = 1
  // and the Gillham path identically.
  let ac13 = (ac12 >> 6 << 7) | (ac12 & 0x3F)
  altitude_code_to_ft(ac13)
}

///|
/// Gray code to binary: fold successive right shifts into the value.
fn gray_to_int(n : Int32) -> Int32 {
  let mut v = n
  v = v ^ (v >> 8)
  v = v ^ (v >> 4)
  v = v ^ (v >> 2)
  v = v ^ (v >> 1)
  v
}
