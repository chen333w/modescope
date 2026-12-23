///| ADS-B extended squitter payloads (DF17 / DF18, ME field). The 5-bit
/// type code at the top of the 56-bit payload selects the register:
/// TC 1-4 identification (BDS 0,8), 5-8 surface position (0,6), 9-18 and
/// 20-22 airborne position (0,5), 19 airborne velocity (0,9). Each type
/// code family is decoded into its own payload type, and `decode_adsb`
/// returns the typed union a CLI or API caller can match on.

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
/// A decoded ADS-B extended squitter.
pub(all) enum Adsb {
  Identification(Identification)
  AirbornePosition(AirbornePosition)
  SurfacePosition(SurfacePosition)
  AirborneVelocity(AirborneVelocity)
  /// A type code this decoder does not interpret (0, 23-31 and others).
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
  } else {
    Reserved(typecode=tc)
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
