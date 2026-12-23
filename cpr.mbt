///| Compact Position Reporting (CPR), DO-260B §A.1.7. An airborne position
/// message carries latitude and longitude as 17-bit fractions of a 360°
/// (even) or 360°/59 (odd) latitude zone and the matching longitude zone;
/// a surface message uses 90°/60 and 90°/59 zones. A single frame only
/// fixes the position modulo the zone size, so decoding either needs a
/// reference within 180 NM (airborne) / 45 NM (surface) or an even+odd pair
/// from the same aircraft.

///|
/// Number of longitude zones at a latitude (NL), DO-260B §A.1.7.2.
/// Computed with the closed-form expression rather than a lookup table:
/// NL(lat) = floor(2*pi / acos(1 - (1 - cos(pi/(2*NZ))) / cos(pi*lat/180)^2))
/// with NZ = 15, capped at 59, and 1 for |lat| >= 87.
pub fn cpr_nl(lat : Double) -> Int32 {
  let abs_lat = if lat < 0.0 { -lat } else { lat }
  if abs_lat > 87.0 {
    return 1
  }
  if abs_lat == 87.0 {
    return 2
  }
  let nz = 15.0
  let a = 1.0 - @math.cos(3.141592653589793 / (2.0 * nz))
  let c = @math.cos(3.141592653589793 * abs_lat / 180.0)
  let nl = 2.0 * 3.141592653589793 / @math.acos(1.0 - a / (c * c))
  @math.floor(nl).to_int()
}

///|
/// The CPR fields of one airborne position frame.
pub struct CprPosition {
  /// 0 = even frame, 1 = odd frame.
  odd : Bool
  lat : Int32
  lon : Int32
  altitude_ft : Int32?
}

///|
/// The 17-bit latitude/longitude fields of an airborne position frame
/// (TC 9-18 barometric, TC 20-22 GNSS). The altitude is decoded with the
/// matching range rules: barometric from the 12-bit AC field, GNSS as
/// metres converted to feet.
pub fn cpr_from_airborne(payload56 : Int64, tc : Int32) -> CprPosition {
  let odd = ((payload56 >> 34) & 1L) == 1L
  let lat = ((payload56 >> 17) & 0x1FFFFL).to_int()
  let lon = (payload56 & 0x1FFFFL).to_int()
  let ac12 = ((payload56 >> 36) & 0xFFFL).to_int()
  let altitude_ft = if tc >= 9 && tc <= 18 {
    altitude_es_to_ft(ac12)
  } else if tc >= 20 && tc <= 22 {
    Some((ac12.to_double() * 3.28084).to_int())
  } else {
    None
  }
  { odd, lat, lon, altitude_ft, }
}

///|
/// Resolve an absolute position from an even and an odd airborne frame.
/// `even_newer` picks which of the two frames' latitude zone is used: the
/// reported position is the newer frame's. Returns `None` when the two
/// frames do not fall in the same longitude zone (NL differs), which is the
/// only sanity check a pair can do without a time window.
pub fn cpr_airborne_pair(
  even : CprPosition,
  odd : CprPosition,
  even_newer~ : Bool,
) -> (Double, Double)? {
  let d = 131072.0
  let cprlat_even = even.lat.to_double() / d
  let cprlon_even = even.lon.to_double() / d
  let cprlat_odd = odd.lat.to_double() / d
  let cprlon_odd = odd.lon.to_double() / d
  let j = @math.floor(59.0 * cprlat_even - 60.0 * cprlat_odd + 0.5).to_int()
  let mut lat_even = 360.0 / 60.0 * (mod_i(j, 60).to_double() + cprlat_even)
  let mut lat_odd = 360.0 / 59.0 * (mod_i(j, 59).to_double() + cprlat_odd)
  if lat_even >= 270.0 {
    lat_even = lat_even - 360.0
  }
  if lat_odd >= 270.0 {
    lat_odd = lat_odd - 360.0
  }
  let nl_even = cpr_nl(lat_even)
  let nl_odd = cpr_nl(lat_odd)
  if nl_even != nl_odd {
    return None
  }
  let lat = if even_newer { lat_even } else { lat_odd }
  let nl = cpr_nl(lat)
  let ni = if even_newer {
    if nl > 1 {
      nl
    } else {
      1
    }
  } else if nl - 1 > 1 {
    nl - 1
  } else {
    1
  }
  let m = @math.floor(
    cprlon_even * (nl - 1).to_double() - cprlon_odd * nl.to_double() + 0.5,
  ).to_int()
  let cprlon = if even_newer { cprlon_even } else { cprlon_odd }
  let mut lon = 360.0 / ni.to_double() * (mod_i(m, ni).to_double() + cprlon)
  if lon > 180.0 {
    lon = lon - 360.0
  }
  if lat > 90.0 || lat < -90.0 || lon > 180.0 || lon < -180.0 {
    return None
  }
  Some((lat, lon))
}

///|
/// Resolve an airborne position frame against a nearby reference within
/// 180 NM, DO-260B §A.1.7.5. The longitude is folded into [-180, 180) the
/// same way the pair decoders do, so a decode near the date line comes back
/// as a valid longitude (-174.57) rather than 185.43.
pub fn cpr_airborne_local(
  pos : CprPosition,
  lat_ref : Double,
  lon_ref : Double,
) -> (Double, Double) {
  let d = 131072.0
  let cpr_lat = pos.lat.to_double() / d
  let cpr_lon = pos.lon.to_double() / d
  let f = if pos.odd { 1.0 } else { 0.0 }
  let d_lat = 360.0 / (60.0 - f)
  let j = @math.floor(0.5 + lat_ref / d_lat - cpr_lat).to_int()
  let lat = d_lat * (j.to_double() + cpr_lat)
  let nl = cpr_nl(lat)
  let ni = if nl.to_double() - f > 0.0 { nl.to_double() - f } else { 1.0 }
  let d_lon = 360.0 / ni
  let m = @math.floor(0.5 + lon_ref / d_lon - cpr_lon).to_int()
  let lon = d_lon * (m.to_double() + cpr_lon)
  (lat, wrap_lon(lon))
}

///|
/// A positive remainder: MoonBit's `%` keeps the sign of the dividend,
/// and the CPR formulas index zones with `j mod 60` / `m mod ni` which
/// must always wrap into [0, n).
fn mod_i(a : Int32, n : Int32) -> Int32 {
  let r = a % n
  if r < 0 {
    r + n
  } else {
    r
  }
}

///|
/// A surface position frame (TC 5-8, BDS 0,6). No altitude: the aircraft
/// is on the ground.
pub fn cpr_from_surface(payload56 : Int64) -> CprPosition {
  let odd = ((payload56 >> 34) & 1L) == 1L
  let lat = ((payload56 >> 17) & 0x1FFFFL).to_int()
  let lon = (payload56 & 0x1FFFFL).to_int()
  { odd, lat, lon, altitude_ft: None, }
}

///|
/// Ground speed in knots from the 7-bit MOV field of a surface frame, or
/// `None` for "no information" (0) and the reserved encodings (125-127).
/// The bins are 0.125 kt steps at taxi speed and 5 kt steps above 100 kt.
pub fn surface_movement_kt(mov : Int32) -> Double? {
  if mov == 0 || mov > 124 {
    return None
  }
  if mov == 1 {
    return Some(0.0)
  }
  if mov == 124 {
    return Some(175.0)
  }
  let lb = [2, 9, 13, 39, 94, 109, 124]
  let kts = [0.125, 1.0, 2.0, 15.0, 70.0, 100.0, 175.0]
  let step = [0.125, 0.25, 0.5, 1.0, 2.0, 5.0]
  let mut i = 0
  while i < lb.length() && lb[i] <= mov {
    i = i + 1
  }
  Some(kts[i - 1] + (mov - lb[i - 1]).to_double() * step[i - 1])
}

///|
/// Wrap degrees into [-180, 180).
fn wrap_lon(lon : Double) -> Double {
  let mut v = lon
  while v >= 180.0 {
    v = v - 360.0
  }
  while v < -180.0 {
    v = v + 360.0
  }
  v
}

///|
/// Absolute angular difference of two longitudes, in [0, 180].
fn lon_diff(a : Double, b : Double) -> Double {
  wrap_lon(a - b).abs()
}

///|
/// Resolve a surface position pair against a reference within 45 NM.
/// Surface CPR uses 90-degree latitude zones and four longitude quadrants,
/// so a reference is required to pick which one the aircraft is in.
pub fn cpr_surface_pair(
  even : CprPosition,
  odd : CprPosition,
  lat_ref~ : Double,
  lon_ref~ : Double,
  even_newer~ : Bool,
) -> (Double, Double)? {
  let d = 131072.0
  let cprlat_even = even.lat.to_double() / d
  let cprlon_even = even.lon.to_double() / d
  let cprlat_odd = odd.lat.to_double() / d
  let cprlon_odd = odd.lon.to_double() / d
  let j = @math.floor(59.0 * cprlat_even - 60.0 * cprlat_odd + 0.5).to_int()
  let lat_even_n = 90.0 / 60.0 * (mod_i(j, 60).to_double() + cprlat_even)
  let lat_odd_n = 90.0 / 59.0 * (mod_i(j, 59).to_double() + cprlat_odd)
  let lat_even_s = lat_even_n - 90.0
  let lat_odd_s = lat_odd_n - 90.0
  let (lat_even, lat_odd) = if even_newer {
    if (lat_ref - lat_even_n).abs() <= (lat_ref - lat_even_s).abs() {
      (lat_even_n, lat_odd_n)
    } else {
      (lat_even_s, lat_odd_s)
    }
  } else if (lat_ref - lat_odd_n).abs() <= (lat_ref - lat_odd_s).abs() {
    (lat_even_n, lat_odd_n)
  } else {
    (lat_even_s, lat_odd_s)
  }
  if cpr_nl(lat_even) != cpr_nl(lat_odd) {
    return None
  }
  let lat = if even_newer { lat_even } else { lat_odd }
  let nl = cpr_nl(lat)
  let ni = if even_newer {
    if nl > 1 {
      nl
    } else {
      1
    }
  } else if nl - 1 > 1 {
    nl - 1
  } else {
    1
  }
  let m = @math.floor(
    cprlon_even * (nl - 1).to_double() - cprlon_odd * nl.to_double() + 0.5,
  ).to_int()
  let cprlon = if even_newer { cprlon_even } else { cprlon_odd }
  let lon_base = 90.0 / ni.to_double() * (mod_i(m, ni).to_double() + cprlon)
  let mut best = wrap_lon(lon_base)
  let mut best_d = lon_diff(best, lon_ref)
  for q = 1; q < 4; q = q + 1 {
    let c = wrap_lon(lon_base + 90.0 * q.to_double())
    let dd = lon_diff(c, lon_ref)
    if dd < best_d {
      best = c
      best_d = dd
    }
  }
  // The latitude above is built from a modulo-60 / modulo-59 zone index, so
  // it lies in [0, 90) (north zone) or [-90, 0) (south zone) by construction.
  // Unlike the airborne path, where a zone can overshoot and needs a range
  // check, there is no out-of-range latitude to reject here.
  Some((lat, best))
}

///|
/// Resolve one surface frame against a reference within 45 NM.
///
/// The reference picks the latitude directly: `j` is chosen so the solution
/// is the nearest 90-degree zone, which is the north zone or the one 90
/// degrees south of it. Longitude then follows the same local formula with
/// a 90-degree span; the result is wrapped into [-180, 180). Without a
/// reference the four quadrants would be indistinguishable, which is why
/// this function requires one.
pub fn cpr_surface_local(
  pos : CprPosition,
  lat_ref : Double,
  lon_ref : Double,
) -> (Double, Double) {
  let d = 131072.0
  let cpr_lat = pos.lat.to_double() / d
  let cpr_lon = pos.lon.to_double() / d
  let f = if pos.odd { 1.0 } else { 0.0 }
  let d_lat = 90.0 / (60.0 - f)
  let j = @math.floor(0.5 + lat_ref / d_lat - cpr_lat).to_int()
  let lat = d_lat * (j.to_double() + cpr_lat)
  let nl = cpr_nl(lat)
  let ni = if nl.to_double() - f > 0.0 { nl.to_double() - f } else { 1.0 }
  let d_lon = 90.0 / ni
  let m = @math.floor(0.5 + lon_ref / d_lon - cpr_lon).to_int()
  let lon = d_lon * (m.to_double() + cpr_lon)
  (lat, wrap_lon(lon))
}
