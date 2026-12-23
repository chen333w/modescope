///| ACAS Resolution Advisory (BDS 3,0), ICAO Annex 10 Vol IV §4.3.8.4.2.4.
/// The 56-bit payload carries ARA (which RA is active), RAC (manoeuvres the
/// aircraft must not make) and the threat identity. The same layout appears
/// in two places: as a Comm-B register with format byte 0x30, and embedded
/// in ADS-B TC 28 subtype 2 (aircraft status, ACAS RA broadcast), where the
/// type code and subtype replace the format byte and bits 8..55 hold the RA.

///|
/// A decoded ACAS resolution advisory.
pub(all) struct AcasRa {
  /// 0 = no threat identity, 1 = ICAO address, 2 = altitude + range + bearing,
  /// 3 = reserved.
  threat_type_indicator : Int32
  issued_ra : Bool
  corrective : Bool
  downward_sense : Bool
  increased_rate : Bool
  sense_reversal : Bool
  altitude_crossing : Bool
  positive : Bool
  no_below : Bool
  no_above : Bool
  no_left : Bool
  no_right : Bool
  ra_terminated : Bool
  multiple_threat : Bool
  /// Threat address when the indicator is 1.
  threat_icao : String?
  /// Threat altitude when the indicator is 2.
  threat_altitude_ft : Int32?
  /// Threat range in nautical miles when the indicator is 2; `None` when the
  /// field is zero (not available).
  threat_range_nm : Double?
  /// Threat bearing in degrees when the indicator is 2; `None` when the
  /// field is zero (not available).
  threat_bearing_deg : Int32?
}

///|
/// One bit of the 56-bit payload, counted from the most significant bit as
/// position 0, the numbering the BDS register tables use.
fn bds_bit(payload : Int64, pos : Int32) -> Bool {
  ((payload >> (55 - pos)) & 1L) == 1L
}

///|
/// Decode the RA content of a 56-bit payload: bits 8..55 of a BDS 3,0
/// register, or bits 8..55 of an ADS-B TC 28 subtype 2 ME field. The caller
/// has already established which framing applies.
pub fn decode_acas_ra(payload : Int64) -> AcasRa {
  let tti = ((payload >> 26) & 3L).to_int()
  let threat_icao = if tti == 1 {
    Some(hex24(((payload >> 2) & 0xFFFFFFL).to_int()))
  } else {
    None
  }
  let threat_altitude_ft = if tti == 2 {
    altitude_code_to_ft(((payload >> 13) & 0x1FFFL).to_int())
  } else {
    None
  }
  let range_raw = ((payload >> 6) & 0x7FL).to_int()
  let threat_range_nm = if tti == 2 && range_raw > 0 {
    Some((range_raw - 1).to_double() / 10.0)
  } else {
    None
  }
  let bearing_raw = (payload & 0x3FL).to_int()
  let threat_bearing_deg = if tti == 2 && bearing_raw > 0 {
    Some(6 * (bearing_raw - 1) + 3)
  } else {
    None
  }
  {
    threat_type_indicator: tti,
    issued_ra: bds_bit(payload, 8),
    corrective: bds_bit(payload, 9),
    downward_sense: bds_bit(payload, 10),
    increased_rate: bds_bit(payload, 11),
    sense_reversal: bds_bit(payload, 12),
    altitude_crossing: bds_bit(payload, 13),
    positive: bds_bit(payload, 14),
    no_below: bds_bit(payload, 22),
    no_above: bds_bit(payload, 23),
    no_left: bds_bit(payload, 24),
    no_right: bds_bit(payload, 25),
    ra_terminated: bds_bit(payload, 26),
    multiple_threat: bds_bit(payload, 27),
    threat_icao,
    threat_altitude_ft,
    threat_range_nm,
    threat_bearing_deg,
  }
}

///|
/// Whether a Comm-B MB payload is a plausible BDS 3,0: format byte 0x30,
/// the ACA9-III reserved ARA bits (15..21) below 48, and the threat type
/// indicator not the reserved value 3.
pub fn is_bds30(payload : Int64) -> Bool {
  if ((payload >> 48) & 0xFFL) != 0x30L {
    return false
  }
  if ((payload >> 34) & 0x7FL).to_int() >= 48 {
    return false
  }
  ((payload >> 26) & 3L).to_int() != 3
}
