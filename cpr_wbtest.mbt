///|
/// CPR vectors from pyModeS: the 40621D even/odd pair decodes to
/// 52.26578017412606, 3.938912527901786, and NL values across the zone
/// steps match the closed-form expression.
test "NL zone counts" {
  assert_eq(cpr_nl(0.0), 59)
  assert_eq(cpr_nl(10.47), 59)
  assert_eq(cpr_nl(45.0), 42)
  assert_eq(cpr_nl(51.0), 37)
  assert_eq(cpr_nl(52.0), 36)
  assert_eq(cpr_nl(87.0), 2)
  assert_eq(cpr_nl(87.1), 1)
  assert_eq(cpr_nl(-45.0), 42)
}

///|
/// With the odd frame newer the pair decodes to 52.26578017412606,
/// 3.938912527901786; with the even frame newer to 52.2572021484375,
/// 3.91937255859375. Both are what pyModeS returns for the flags.
test "airborne pair resolves the classic 40621D position" {
  let even = CprPosition::{
    odd: false,
    lat: 93000,
    lon: 51372,
    altitude_ft: Some(38000),
  }
  let odd = CprPosition::{
    odd: true,
    lat: 74158,
    lon: 50194,
    altitude_ft: Some(38000),
  }
  let (lat, lon) = cpr_airborne_pair(even, odd, even_newer=true).unwrap()
  assert_true((lat - 52.2572021484375).abs() < 0.000000001)
  assert_true((lon - 3.91937255859375).abs() < 0.000000001)
  let (lat2, lon2) = cpr_airborne_pair(even, odd, even_newer=false).unwrap()
  assert_true((lat2 - 52.26578017412606).abs() < 0.000000001)
  assert_true((lon2 - 3.938912527901786).abs() < 0.000000001)
}

///|
/// Local decoding against several references, as pyModeS returns them.
test "airborne local decode against a reference" {
  let pos = CprPosition::{
    odd: false,
    lat: 93000,
    lon: 51372,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_airborne_local(pos, 52.0, 4.0)
  assert_true((lat - 52.2572021484375).abs() < 0.000000001)
  assert_true((lon - 3.91937255859375).abs() < 0.000000001)
  let (lat2, lon2) = cpr_airborne_local(pos, 0.0, 0.0)
  assert_true((lat2 - -1.7427978515625).abs() < 0.000000001)
  assert_true((lon2 - 2.3914815611758473).abs() < 0.000000001)
  let (lat3, lon3) = cpr_airborne_local(pos, -45.0, -70.0)
  assert_true((lat3 - -43.7427978515625).abs() < 0.000000001)
  assert_true((lon3 - -72.06750204396803).abs() < 0.000000001)
}

///|
/// The airborne position payload of 8D40621D58C382D690C8AC2863A7 must
/// expose the same CPR fields pyModeS reports: odd=0, lat=93000, lon=51372,
/// altitude 38000 ft.
test "airborne payload fields" {
  let f = Frame::parse("8D40621D58C382D690C8AC2863A7")
  let payload = f.payload_me()
  let tc = f.typecode()
  assert_eq(tc, 11)
  let p = cpr_from_airborne(payload, tc)
  assert_eq(p.odd, false)
  assert_eq(p.lat, 93000)
  assert_eq(p.lon, 51372)
  assert_eq(p.altitude_ft, Some(38000))
}

///|
/// Surface CPR: the 484175 even/odd pair at EHAM, with the reference the
/// pyModeS docs use (52.26, 4.0).
test "surface pair resolves the 484175 position" {
  let even = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 39199,
    lon: 110269,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_pair(
    even,
    odd,
    lat_ref=52.26,
    lon_ref=4.0,
    even_newer=true,
  ).unwrap()
  assert_true((lat - 52.32304000854492).abs() < 0.000000001)
  assert_true((lon - 4.730472564697266).abs() < 0.000000001)
  let (lat2, lon2) = cpr_surface_pair(
    even,
    odd,
    lat_ref=52.26,
    lon_ref=4.0,
    even_newer=false,
  ).unwrap()
  assert_true((lat2 - 52.320607072215964).abs() < 0.000000001)
  assert_true((lon2 - 4.734734671456465).abs() < 0.000000001)
}

///|
/// Surface local decode against the same reference pyModeS used.
test "surface local decode against a reference" {
  let even = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 39199,
    lon: 110269,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_local(even, 52.26, 4.0)
  assert_true((lat - 52.32304000854492).abs() < 0.000000001)
  assert_true((lon - 4.730472564697266).abs() < 0.000000001)
  let (lat2, lon2) = cpr_surface_local(odd, 52.26, 4.0)
  assert_true((lat2 - 52.320607072215964).abs() < 0.000000001)
  assert_true((lon2 - 4.734734671456474).abs() < 0.000000001)
}

///|
/// Surface movement bins, edges fixed against pyModeS's table.
test "surface movement speed bins" {
  assert_eq(surface_movement_kt(0), None)
  assert_eq(surface_movement_kt(1), Some(0.0))
  assert_eq(surface_movement_kt(2), Some(0.125))
  assert_eq(surface_movement_kt(8), Some(0.875))
  assert_eq(surface_movement_kt(9), Some(1.0))
  assert_eq(surface_movement_kt(12), Some(1.75))
  assert_eq(surface_movement_kt(13), Some(2.0))
  assert_eq(surface_movement_kt(38), Some(14.5))
  assert_eq(surface_movement_kt(39), Some(15.0))
  assert_eq(surface_movement_kt(93), Some(69.0))
  assert_eq(surface_movement_kt(94), Some(70.0))
  assert_eq(surface_movement_kt(109), Some(100.0))
  assert_eq(surface_movement_kt(123), Some(170.0))
  assert_eq(surface_movement_kt(124), Some(175.0))
  assert_eq(surface_movement_kt(125), None)
  assert_eq(surface_movement_kt(127), None)
}

///|
/// The surface payload's fields match pyModeS for 8C4841753AAB238733C8CD4020B1:
/// TC 7, even, lat 115609, lon 116941, movement 42 -> 18 kt.
test "surface payload fields" {
  let f = Frame::parse("8C4841753AAB238733C8CD4020B1")
  assert_eq(f.typecode(), 7)
  let p = cpr_from_surface(f.payload_me())
  assert_eq(p.odd, false)
  assert_eq(p.lat, 115609)
  assert_eq(p.lon, 116941)
  let mov = get_bits(f.bytes, 37, 7)
  assert_eq(mov, 42)
  assert_eq(surface_movement_kt(mov), Some(18.0))
}

///|
/// NL is 1 above 87 degrees; the local decoder must not divide by zero
/// when NL - f is 0.
test "polar latitude keeps one longitude zone" {
  assert_eq(cpr_nl(88.0), 1)
  assert_eq(cpr_nl(-87.5), 1)
  let pos = CprPosition::{
    odd: true,
    lat: 93000,
    lon: 51372,
    altitude_ft: None,
  }
  let (_, lon) = cpr_airborne_local(pos, 88.0, 0.0)
  assert_true(lon >= -180.0 && lon <= 180.0)
}

///|
/// The surface pair can land in the southern 90-degree latitude zone when
/// the reference is southern: pyModeS gives -37.67695999145508,
/// 5.538234304874493 for this pair with lat_ref -52, lon_ref -4.
test "surface pair chooses the southern latitude zone" {
  let even = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 39199,
    lon: 110269,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_pair(
    even,
    odd,
    lat_ref=-52.0,
    lon_ref=-4.0,
    even_newer=true,
  ).unwrap()
  assert_true((lat - -37.67695999145508).abs() < 0.000000001)
  assert_true((lon - 5.538234304874493).abs() < 0.000000001)
  let (lat2, lon2) = cpr_surface_pair(
    even,
    odd,
    lat_ref=-52.0,
    lon_ref=-4.0,
    even_newer=false,
  ).unwrap()
  assert_true((lat2 - -37.679392927784036).abs() < 0.000000001)
  assert_true((lon2 - 5.55903725002122).abs() < 0.000000001)
}

///|
/// Surface local decode in the southern hemisphere, and with a longitude
/// quadrant other than the first: pyModeS returns -52.67695999145508,
/// -2.7695274353027344 for the same frame against lat_ref -52, lon_ref -4.
test "surface local decode picks the southern zone and a far quadrant" {
  let pos = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_local(pos, -52.0, -4.0)
  assert_true((lat - -52.67695999145508).abs() < 0.000000001)
  assert_true((lon - -2.7695274353027344).abs() < 0.000000001)
  // Reference near the date line: the quadrant 180 degrees from the frame
  // base is the closest one.
  let (_, lon180) = cpr_surface_local(pos, 52.26, 179.0)
  assert_true((lon180 - 179.73047256469727).abs() < 0.000000001)
}

///|
/// cpr_from_airborne with a non-position type code has no altitude.
test "cpr_from_airborne without a position type code" {
  let p = cpr_from_airborne(1L << 34, 19)
  assert_eq(p.altitude_ft, None)
  assert_eq(p.odd, true)
}

///|
/// Polar pairs sit in NL = 1, so the longitude zone count falls back to
/// one. Reference values from pyModeS airborne_position_pair and
/// surface_position_pair.
test "polar pairs use one longitude zone" {
  let (lat, lon) = cpr_airborne_pair(
    CprPosition::{ odd: false, lat: 85581, lon: 1000, altitude_ft: None, },
    CprPosition::{ odd: true, lat: 53711, lon: 2000, altitude_ft: None, },
    even_newer=false,
  ).unwrap()
  assert_true((lat - 87.924096058991).abs() < 0.000000001)
  assert_true((lon - 5.4931640625).abs() < 0.000000001)
  let even = CprPosition::{
    odd: false,
    lat: 51741,
    lon: 18593,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 54673,
    lon: 32106,
    altitude_ft: None,
  }
  let (la1, lo1) = cpr_surface_pair(
    even,
    odd,
    lat_ref=89.0,
    lon_ref=0.0,
    even_newer=true,
  ).unwrap()
  assert_true((la1 - 87.59212875366211).abs() < 0.000000001)
  assert_true((lo1 - 12.766799926757812).abs() < 0.000000001)
  let (la2, lo2) = cpr_surface_pair(
    even,
    odd,
    lat_ref=89.0,
    lon_ref=0.0,
    even_newer=false,
  ).unwrap()
  assert_true((la2 - 87.58544016692598).abs() < 0.000000001)
  assert_true((lo2 - 22.045440673828125).abs() < 0.000000001)
}

///|
/// A pair whose decoded latitude lands beyond the poles is rejected, as
/// pyModeS does for the same raw fields.
test "airborne pair rejects an impossible latitude" {
  let even = CprPosition::{
    odd: false,
    lat: 124405,
    lon: 91694,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 70515,
    lon: 37381,
    altitude_ft: None,
  }
  assert_true(cpr_airborne_pair(even, odd, even_newer=true) is None)
}

///|
/// Surface pair picks a longitude quadrant away from the base value,
/// matching pyModeS surface_position_pair for the same fields.
test "surface pair chooses a far longitude quadrant" {
  let even = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let odd = CprPosition::{
    odd: true,
    lat: 39199,
    lon: 110269,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_pair(
    even,
    odd,
    lat_ref=-52.0,
    lon_ref=-60.0,
    even_newer=true,
  ).unwrap()
  assert_true((lat - -37.67695999145508).abs() < 0.000000001)
  assert_true((lon - -84.46176569512551).abs() < 0.000000001)
}

///|
/// Surface local decode also folds a longitude that lands below -180 back
/// into [-180, 180). With a reference on the antimeridian the raw zone
/// base is -180.164; the folded answer is 179.835.
test "surface local decode folds longitude past -180" {
  let pos = CprPosition::{
    odd: false,
    lat: 115609,
    lon: 116941,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_local(pos, 0.0, -180.0)
  assert_true((lat - -0.17695999145507812).abs() < 0.000000001)
  assert_true((lon - 179.83554258184918).abs() < 0.000000001)
}

///|
/// An odd surface frame at a polar latitude has NL = 1, so the zone count
/// nl - f drops to zero and the longitude span falls back to one zone of
/// 90 degrees. pyModeS gives 87.67513469114141, 23.475723266601562 for
/// these raw fields against lat_ref 88, lon_ref 0.
test "surface local decode in a single-zone polar latitude" {
  let pos = CprPosition::{
    odd: true,
    lat: 62380,
    lon: 34189,
    altitude_ft: None,
  }
  let (lat, lon) = cpr_surface_local(pos, 88.0, 0.0)
  assert_true((lat - 87.67513469114141).abs() < 0.000000001)
  assert_true((lon - 23.475723266601562).abs() < 0.000000001)
}
