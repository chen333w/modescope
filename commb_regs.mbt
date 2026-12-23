///| Comm-B registers that carry a format identifier: BDS 1,0 (data link
/// capability report, format byte 0x10) and BDS 1,7 (common usage GICB
/// capability report, a 24-bit capability map with no prefix byte). BDS 2,0
/// (identification) is decoded in surveillance.mbt and BDS 3,0 (ACAS RA) in
/// acas_ra.mbt. The heuristic registers 4,0/5,0/6,0 remain undecoded: they
/// have no format identifier, and choosing among them from the payload alone
/// is a guess.

///|
/// BDS 1,0: data link capability report (ICAO Doc 9871 Table A-2-16).
pub(all) struct DataLinkCapability {
  /// Continuation flag of a multi-part report.
  config : Bool
  overlay_command_capability : Bool
  acas_operational : Bool
  mode_s_subnetwork_version : Int32
  transponder_level5 : Bool
  mode_s_specific_services : Bool
  uplink_elm_throughput : Int32
  downlink_elm_throughput : Int32
  aircraft_identification_capability : Bool
  squitter_capability : Bool
  surveillance_identifier_code : Bool
  common_usage_gicb_capability : Bool
  acas_hybrid_surveillance : Bool
  acas_resolution_advisory : Bool
  acas_rtca_version : Int32
  dte_status : Int32
}

///|
/// The five reserved bits at payload positions 9..13 must be zero for a
/// BDS 1,0 report.
pub fn is_bds10(payload : Int64) -> Bool {
  if ((payload >> 48) & 0xFFL) != 0x10L {
    return false
  }
  ((payload >> 42) & 0x1FL) == 0L
}

///|
/// Decode a BDS 1,0 payload. Position 0 is the most significant payload bit.
pub fn decode_bds10(payload : Int64) -> DataLinkCapability {
  {
    config: bds_bit(payload, 8),
    overlay_command_capability: bds_bit(payload, 14),
    acas_operational: bds_bit(payload, 15),
    mode_s_subnetwork_version: ((payload >> 33) & 0x7FL).to_int(),
    transponder_level5: bds_bit(payload, 23),
    mode_s_specific_services: bds_bit(payload, 24),
    uplink_elm_throughput: ((payload >> 28) & 0x7L).to_int(),
    downlink_elm_throughput: ((payload >> 24) & 0xFL).to_int(),
    aircraft_identification_capability: bds_bit(payload, 32),
    squitter_capability: bds_bit(payload, 33),
    surveillance_identifier_code: bds_bit(payload, 34),
    common_usage_gicb_capability: bds_bit(payload, 35),
    acas_hybrid_surveillance: bds_bit(payload, 36),
    acas_resolution_advisory: bds_bit(payload, 37),
    acas_rtca_version: ((payload >> 16) & 3L).to_int(),
    dte_status: (payload & 0xFFFFL).to_int(),
  }
}

///|
/// The 24 common-usage BDS registers a BDS 1,7 capability map bit stands
/// for, in payload-bit order (ICAO Doc 9871 Table A-2-25).
fn gicb_names() -> Array[String] {
  [
    "0,5", "0,6", "0,7", "0,8", "0,9", "0,A", "2,0", "2,1", "4,0", "4,1", "4,2",
    "4,3", "4,4", "4,5", "4,8", "5,0", "5,1", "5,2", "5,3", "5,4", "5,5", "5,6",
    "5,F", "6,0",
  ]
}

///|
/// The register code a capability-map bit position stands for; `None`
/// outside 0..23.
pub fn gicb_register_name(index : Int32) -> String? {
  let names = gicb_names()
  if index < 0 || index >= names.length() {
    None
  } else {
    Some(names[index])
  }
}

///|
/// The register codes a BDS 1,7 capability map marks as supported, in map
/// order.
pub fn gicb_supported(payload : Int64) -> Array[String] {
  let names = gicb_names()
  let out : Array[String] = []
  for i = 0; i < names.length(); i = i + 1 {
    if bds_bit(payload, i) {
      out.push(names[i])
    }
  }
  out
}

///|
/// Whether a Comm-B MB payload is a plausible BDS 1,7: the capability map's
/// bit 6 (BDS 2,0, aircraft identification) must be set, as it is mandatory
/// for any transponder that can emit this report, and the 32 reserved
/// trailing bits must be zero.
pub fn is_bds17(payload : Int64) -> Bool {
  if payload == 0L {
    return false
  }
  if !bds_bit(payload, 6) {
    return false
  }
  (payload & 0xFFFFFFFFL) == 0L
}
