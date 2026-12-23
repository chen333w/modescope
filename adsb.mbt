///| ADS-B extended squitter payloads (DF17 / DF18, ME field). The 5-bit
/// type code at the top of the 56-bit payload selects the register:
/// TC 1-4 identification (BDS 0,8), 5-8 surface position (0,6), 9-18 and
/// 20-22 airborne position (0,5), 19 airborne velocity (0,9), 28 aircraft
/// status (BDS 6,1), 29 target state and status (BDS 6,2), 31 operational
/// status (BDS 6,5). Each type code family is decoded into its own payload
/// type, and `decode_adsb` returns the typed union a CLI or API caller can
/// match on.

///|
/// Aircraft identification, TC 1-4 (BDS 0,8).
pub(all) struct Identification {
  typecode : Int32
  category : Int32
  callsign : String
}

///|
/// Airborne position, TC 9-18 barometric or 20-22 GNSS (BDS 0,5).
pub(all) struct AirbornePosition {
  typecode : Int32
  altitude_ft : Int32?
  cpr : CprPosition
  surveillance_status : Int32
  nic_b : Int32
  /// NUCp (for TC 9-18) or NIC (for TC 20-22); the value is the table entry
  /// from DO-260B §A.1.7, kept raw as the message reports it.
  nuc_p : Int32
}

///|
/// Surface position, TC 5-8 (BDS 0,6).
pub(all) struct SurfacePosition {
  typecode : Int32
  movement : Int32
  groundspeed_kt : Double?
  track_valid : Bool
  track_deg : Double?
  cpr : CprPosition
}

///|
/// Airborne velocity, TC 19 (BDS 0,9).
pub(all) struct AirborneVelocity {
  subtype : Int32
  nac_v : Int32
  /// Ground speed and track for subtypes 1-2; `None` for airspeed subtypes.
  groundspeed_kt : Double?
  track_deg : Double?
  /// Airspeed and heading for subtypes 3-4; `None` for ground-speed subtypes.
  airspeed_kt : Int32?
  airspeed_type : String?
  heading_deg : Double?
  vertical_rate_source : String
  vertical_rate_fpm : Int32?
  /// GNSS altitude minus barometric altitude, feet; `None` when absent.
  geo_minus_baro_ft : Int32?
}

///|
/// TC 28 subtype 1: emergency / priority status and the squawk.
pub(all) struct EmergencyStatus {
  /// 0 none, 1 general, 2 lifeguard/medical, 3 minimum fuel, 4 no
  /// communications, 5 unlawful interference, 6 downed aircraft, 7 reserved.
  emergency_state : Int32
  emergency_text : String?
  /// The 13-bit identity field as four octal digits.
  squawk : String
}

///|
/// Aircraft status, TC 28 (BDS 6,1). Subtype 1 carries an emergency/priority
/// state and the squawk; subtype 2 carries an ACAS resolution advisory
/// broadcast, which is the BDS 3,0 layout in bits 8..55. Other subtypes are
/// kept with their number so a caller can see the frame was not decoded.
pub(all) enum AircraftStatus {
  Emergency(EmergencyStatus)
  AcasRaBroadcast(AcasRa)
  Other(subtype~ : Int32)
}

///|
/// Target state and status, TC 29 (BDS 6,2), DO-260B §2.2.3.2.7.1.
pub(all) struct TargetStateAndStatus {
  subtype : Int32
  /// Selected altitude in feet; `None` when the field is zero (not available).
  selected_altitude_ft : Int32?
  /// "MCP/FCU", "FMS", or "N/A" when no altitude is selected.
  selected_altitude_source : String
  /// Barometric pressure setting in millibars; `None` when not available.
  baro_pressure_setting_mb : Double?
  /// Selected heading in degrees; `None` when the heading status bit is 0.
  selected_heading_deg : Double?
  nac_p : Int32
  nic_baro : Int32
  sil : Int32
  /// Autopilot / flight-director mode flags and the navigation modes. All
  /// `None` when the mode status bit is 0.
  autopilot : Bool?
  vnav_mode : Bool?
  altitude_hold_mode : Bool?
  approach_mode : Bool?
  lnav_mode : Bool?
  tcas_operational : Bool
}

///|
/// Aircraft operational status, TC 31 (BDS 6,5). The capability class and
/// operational mode regions are kept as raw 16-bit values: their sub-field
/// layout depends on both the ADS-B version and the surface/airborne subtype.
pub(all) struct OperationalStatus {
  subtype : Int32
  capability_class : Int32
  operational_mode : Int32
  version : Int32
  nic_supplement_a : Int32
  nac_p : Int32
  gva : Int32
  sil : Int32
  /// Airborne subtype 0 and version >= 1 only.
  nic_baro : Int32?
  /// 0 = true north, 1 = magnetic north.
  hrd : Int32
  /// ADS-B version 2 only.
  sil_supplement : Int32?
}

///|
/// A decoded ADS-B extended squitter.
pub(all) enum Adsb {
  Identification(Identification)
  AirbornePosition(AirbornePosition)
  SurfacePosition(SurfacePosition)
  AirborneVelocity(AirborneVelocity)
  AircraftStatus(AircraftStatus)
  TargetStateAndStatus(TargetStateAndStatus)
  OperationalStatus(OperationalStatus)
  /// A type code this decoder does not interpret (0, 23-27, 30 and others).
  Reserved(typecode~ : Int32)
}

///|
/// Decode the ME payload of a DF17/DF18 frame. The caller has already
/// checked the frame length and, if it cares, the CRC.
pub fn decode_adsb(frame : Frame) -> Adsb {
  let p = frame.payload_me()
  let tc = frame.typecode()
  if tc >= 1 && tc <= 4 {
    Identification(decode_identification(p, tc))
  } else if tc >= 5 && tc <= 8 {
    SurfacePosition(decode_surface_position(p, tc))
  } else if (tc >= 9 && tc <= 18) || (tc >= 20 && tc <= 22) {
    AirbornePosition(decode_airborne_position(p, tc))
  } else if tc == 19 {
    AirborneVelocity(decode_velocity(p))
  } else if tc == 28 {
    AircraftStatus(decode_aircraft_status(p))
  } else if tc == 29 {
    TargetStateAndStatus(decode_target_state(p))
  } else if tc == 31 {
    OperationalStatus(decode_operational_status(p))
  } else {
    Reserved(typecode=tc)
  }
}

///|
/// Emergency state text for the 3-bit field of TC 28 subtype 1, per the
/// DO-260B table. `None` for 7 (reserved) and out-of-range values.
pub fn emergency_text(state : Int32) -> String? {
  if state == 0 {
    Some("No emergency")
  } else if state == 1 {
    Some("General emergency")
  } else if state == 2 {
    Some("Lifeguard/medical emergency")
  } else if state == 3 {
    Some("Minimum fuel")
  } else if state == 4 {
    Some("No communications")
  } else if state == 5 {
    Some("Unlawful interference")
  } else if state == 6 {
    Some("Downed aircraft")
  } else {
    None
  }
}

///|
/// TC 28 (BDS 6,1): subtype 1 emergency status and squawk, subtype 2 ACAS
/// resolution advisory broadcast.
pub fn decode_aircraft_status(payload : Int64) -> AircraftStatus {
  let subtype = ((payload >> 48) & 0x7L).to_int()
  if subtype == 1 {
    let state = ((payload >> 45) & 0x7L).to_int()
    Emergency({
      emergency_state: state,
      emergency_text: emergency_text(state),
      squawk: squawk_from_idcode(((payload >> 32) & 0x1FFFL).to_int()),
    })
  } else if subtype == 2 {
    AcasRaBroadcast(decode_acas_ra(payload))
  } else {
    Other(subtype~)
  }
}

///|
/// TC 29 (BDS 6,2): target state and status.
pub fn decode_target_state(payload : Int64) -> TargetStateAndStatus {
  let subtype = ((payload >> 49) & 0x3L).to_int()
  let alt_source_bit = ((payload >> 47) & 1L) == 1L
  let alt_raw = ((payload >> 36) & 0x7FFL).to_int()
  let selected_altitude_ft = if alt_raw == 0 {
    None
  } else {
    Some((alt_raw - 1) * 32)
  }
  let selected_altitude_source = if alt_raw == 0 {
    "N/A"
  } else if alt_source_bit {
    "FMS"
  } else {
    "MCP/FCU"
  }
  let baro_raw = ((payload >> 27) & 0x1FFL).to_int()
  let baro_pressure_setting_mb = if baro_raw == 0 {
    None
  } else {
    Some(800.0 + (baro_raw - 1).to_double() * 0.8)
  }
  let hdg_status = ((payload >> 26) & 1L) == 1L
  let hdg_raw = ((payload >> 17) & 0x1FFL).to_int()
  let selected_heading_deg = if hdg_status {
    Some(hdg_raw.to_double() * 360.0 / 512.0)
  } else {
    None
  }
  let mode_status = ((payload >> 9) & 1L) == 1L
  let autopilot = if mode_status { Some(bds_bit(payload, 47)) } else { None }
  let vnav_mode = if mode_status { Some(bds_bit(payload, 48)) } else { None }
  let altitude_hold_mode = if mode_status {
    Some(bds_bit(payload, 49))
  } else {
    None
  }
  let approach_mode = if mode_status {
    Some(bds_bit(payload, 51))
  } else {
    None
  }
  let lnav_mode = if mode_status { Some(bds_bit(payload, 53)) } else { None }
  {
    subtype,
    selected_altitude_ft,
    selected_altitude_source,
    baro_pressure_setting_mb,
    selected_heading_deg,
    nac_p: ((payload >> 13) & 0xFL).to_int(),
    nic_baro: ((payload >> 12) & 1L).to_int(),
    sil: ((payload >> 10) & 3L).to_int(),
    autopilot,
    vnav_mode,
    altitude_hold_mode,
    approach_mode,
    lnav_mode,
    tcas_operational: bds_bit(payload, 52),
  }
}

///|
/// TC 31 (BDS 6,5): aircraft operational status.
pub fn decode_operational_status(payload : Int64) -> OperationalStatus {
  let subtype = ((payload >> 48) & 0x7L).to_int()
  let version = ((payload >> 13) & 0x7L).to_int()
  let nic_baro = if subtype == 0 && version >= 1 {
    Some(((payload >> 3) & 1L).to_int())
  } else {
    None
  }
  let sil_supplement = if version == 2 {
    Some(((payload >> 1) & 1L).to_int())
  } else {
    None
  }
  {
    subtype,
    capability_class: ((payload >> 32) & 0xFFFFL).to_int(),
    operational_mode: ((payload >> 16) & 0xFFFFL).to_int(),
    version,
    nic_supplement_a: ((payload >> 12) & 1L).to_int(),
    nac_p: ((payload >> 8) & 0xFL).to_int(),
    gva: ((payload >> 6) & 3L).to_int(),
    sil: ((payload >> 4) & 3L).to_int(),
    nic_baro,
    hrd: ((payload >> 2) & 1L).to_int(),
    sil_supplement,
  }
}

///|
/// TC 1-4: category is the three bits after the type code, callsign is
/// the remaining 48 bits, 6 bits per character.
pub fn decode_identification(payload : Int64, tc : Int32) -> Identification {
  let category = ((payload >> 48) & 0x7L).to_int()
  let callsign = callsign(payload & 0xFFFFFFFFFFFFL)
  { typecode: tc, category, callsign, }
}

///|
/// TC 9-18 (barometric) and 20-22 (GNSS): altitude, surveillance status,
/// NIC supplement B, CPR. The NUCp / NIC value comes from the type code.
pub fn decode_airborne_position(
  payload : Int64,
  tc : Int32,
) -> AirbornePosition {
  let cpr = cpr_from_airborne(payload, tc)
  let ss = ((payload >> 49) & 0x3L).to_int()
  let nic_b = ((payload >> 48) & 1L).to_int()
  {
    typecode: tc,
    altitude_ft: cpr.altitude_ft,
    cpr,
    surveillance_status: ss,
    nic_b,
    nuc_p: nuc_p_of(tc),
  }
}

///|
/// TC 5-8: movement, track, CPR.
pub fn decode_surface_position(payload : Int64, tc : Int32) -> SurfacePosition {
  let cpr = cpr_from_surface(payload)
  let movement = ((payload >> 44) & 0x7FL).to_int()
  let track_valid = ((payload >> 43) & 1L) == 1L
  let track_raw = ((payload >> 36) & 0x7FL).to_int()
  let track_deg = if track_valid {
    Some(track_raw.to_double() * 360.0 / 128.0)
  } else {
    None
  }
  {
    typecode: tc,
    movement,
    groundspeed_kt: surface_movement_kt(movement),
    track_valid,
    track_deg,
    cpr,
  }
}

///|
/// TC 19: subtype 1/2 ground speed, 3/4 airspeed, plus the common trailer
/// (vertical rate, GNSS-baro difference).
pub fn decode_velocity(payload : Int64) -> AirborneVelocity {
  let subtype = ((payload >> 48) & 0x7L).to_int()
  let nac_v = ((payload >> 43) & 0x7L).to_int()
  let mut groundspeed_kt : Double? = None
  let mut track_deg : Double? = None
  let mut airspeed_kt : Int32? = None
  let mut airspeed_type : String? = None
  let mut heading_deg : Double? = None
  if subtype == 1 || subtype == 2 {
    let v_ew_sign = (payload >> 42) & 1L
    let v_ew_mag = ((payload >> 32) & 0x3FFL).to_int()
    let v_ns_sign = (payload >> 31) & 1L
    let v_ns_mag = ((payload >> 21) & 0x3FFL).to_int()
    if v_ew_mag != 0 && v_ns_mag != 0 {
      let scale = if subtype == 2 { 4.0 } else { 1.0 }
      let v_ew = (v_ew_mag - 1).to_double() * scale
      let v_ns = (v_ns_mag - 1).to_double() * scale
      let v_we = if v_ew_sign == 1L { -v_ew } else { v_ew }
      let v_sn = if v_ns_sign == 1L { -v_ns } else { v_ns }
      let spd = (v_we * v_we + v_sn * v_sn).sqrt()
      let mut trk = @math.atan2(v_we, v_sn) * 180.0 / 3.141592653589793
      if trk < 0.0 {
        trk = trk + 360.0
      }
      groundspeed_kt = Some(spd.to_int().to_double())
      track_deg = Some(trk)
    }
  } else if subtype == 3 || subtype == 4 {
    let hdg_status = ((payload >> 42) & 1L) == 1L
    let hdg_raw = ((payload >> 32) & 0x3FFL).to_int()
    let as_type = ((payload >> 31) & 1L) == 1L
    let as_mag = ((payload >> 21) & 0x3FFL).to_int()
    if hdg_status {
      heading_deg = Some(hdg_raw.to_double() / 1024.0 * 360.0)
    }
    if as_mag != 0 {
      let v = if subtype == 4 { (as_mag - 1) * 4 } else { as_mag - 1 }
      airspeed_kt = Some(v)
    }
    airspeed_type = Some(if as_type { "TAS" } else { "IAS" })
  }
  let vr_source = ((payload >> 20) & 1L) == 1L
  let vr_sign = (payload >> 19) & 1L
  let vr_mag = ((payload >> 10) & 0x1FFL).to_int()
  let vertical_rate_fpm = if vr_mag == 0 {
    None
  } else {
    let mag = (vr_mag - 1) * 64
    Some(if vr_sign == 1L { -mag } else { mag })
  }
  let diff_sign = (payload >> 7) & 1L
  let diff_mag = (payload & 0x7FL).to_int()
  let geo_minus_baro_ft = if diff_mag == 0 || diff_mag == 127 {
    None
  } else {
    let mag = (diff_mag - 1) * 25
    Some(if diff_sign == 1L { -mag } else { mag })
  }
  {
    subtype,
    nac_v,
    groundspeed_kt,
    track_deg,
    airspeed_kt,
    airspeed_type,
    heading_deg,
    vertical_rate_source: if vr_source {
      "BARO"
    } else {
      "GNSS"
    },
    vertical_rate_fpm,
    geo_minus_baro_ft,
  }
}

///| NUCp / NIC from the type code, DO-260B Table A-2-1: TC 5-8 surface
/// give NUCp 9, 8, 7, 6; TC 9-18 airborne give 9 down to 0; TC 20-22 give
/// NUCp 9, 8, 0. Everything else is 0 (no integrity information).

///|
pub fn nuc_p_of(tc : Int32) -> Int32 {
  if tc >= 5 && tc <= 8 {
    9 - (tc - 5)
  } else if tc >= 9 && tc <= 18 {
    9 - (tc - 9)
  } else if tc == 20 {
    9
  } else if tc == 21 {
    8
  } else {
    0
  }
}
