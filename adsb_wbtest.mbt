///| Every expected value in this file is what pyModeS 3.7 prints for the
/// same message; the frame strings are the published examples the pyModeS
/// documentation itself uses.

///|
/// 8D4840D6202CC371C32CE0576098: DF17 identification, KLM1023.
test "identification decodes the KLM1023 frame" {
  let f = Frame::parse("8D4840D6202CC371C32CE0576098")
  assert_eq(f.df, 17)
  assert_eq(f.icao, Some("4840D6"))
  assert_true(f.crc_valid)
  match decode_adsb(f) {
    Identification(id) => {
      assert_eq(id.typecode, 4)
      assert_eq(id.category, 0)
      assert_eq(id.callsign, "KLM1023")
    }
    _ => fail("expected Identification")
  }
}

///|
/// 8D40621D58C382D690C8AC2863A7: airborne position, TC 11, 38000 ft,
/// even CPR.
test "airborne position decodes the 40621D frame" {
  let f = Frame::parse("8D40621D58C382D690C8AC2863A7")
  assert_eq(f.icao, Some("40621D"))
  match decode_adsb(f) {
    AirbornePosition(p) => {
      assert_eq(p.typecode, 11)
      assert_eq(p.altitude_ft, Some(38000))
      assert_eq(p.surveillance_status, 0)
      assert_eq(p.nic_b, 0)
      assert_eq(p.nuc_p, 7)
      assert_eq(p.cpr.odd, false)
      assert_eq(p.cpr.lat, 93000)
      assert_eq(p.cpr.lon, 51372)
    }
    _ => fail("expected AirbornePosition")
  }
}

///|
/// 8D485020994409940838175B284F: TC 19 subtype 1 ground speed.
test "velocity decodes the 485020 ground speed frame" {
  let f = Frame::parse("8D485020994409940838175B284F")
  assert_eq(f.icao, Some("485020"))
  match decode_adsb(f) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 1)
      assert_eq(v.nac_v, 0)
      assert_eq(v.groundspeed_kt, Some(159.0))
      assert_true(
        (v.track_deg.unwrap() - 182.8803775528476).abs() < 0.000000001,
      )
      assert_eq(v.vertical_rate_source, "GNSS")
      assert_eq(v.vertical_rate_fpm, Some(-832))
      assert_eq(v.geo_minus_baro_ft, Some(550))
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// 8DA05F219B06B6AF189400CBC33F: TC 19 subtype 3 airspeed.
test "velocity decodes the A05F21 airspeed frame" {
  let f = Frame::parse("8DA05F219B06B6AF189400CBC33F")
  assert_eq(f.icao, Some("A05F21"))
  match decode_adsb(f) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 3)
      assert_eq(v.airspeed_kt, Some(375))
      assert_eq(v.airspeed_type, Some("TAS"))
      assert_eq(v.heading_deg, Some(243.984375))
      assert_eq(v.vertical_rate_source, "BARO")
      assert_eq(v.vertical_rate_fpm, Some(-2304))
      assert_eq(v.geo_minus_baro_ft, None)
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// 8C4841753AAB238733C8CD4020B1: TC 7 surface position.
test "surface position decodes the 484175 frame" {
  let f = Frame::parse("8C4841753AAB238733C8CD4020B1")
  assert_eq(f.icao, Some("484175"))
  match decode_adsb(f) {
    SurfacePosition(s) => {
      assert_eq(s.typecode, 7)
      assert_eq(s.movement, 42)
      assert_eq(s.groundspeed_kt, Some(18.0))
      assert_eq(s.track_valid, true)
      assert_eq(s.track_deg, Some(140.625))
      assert_eq(s.cpr.odd, false)
      assert_eq(s.cpr.lat, 115609)
      assert_eq(s.cpr.lon, 116941)
    }
    _ => fail("expected SurfacePosition")
  }
}

///|
/// TC19 subtype 2: supersonic ground speed is four times the subsonic
/// value. With ew_mag=100, ns_mag=50 the subsonic answer is 110 kt and the
/// supersonic one 441 kt; pyModeS prints the same pair for these frames.
test "velocity subtype 2 scales ground speed by four" {
  let sub1 = Frame::parse("8d485020990064064190323ad13b")
  match decode_adsb(sub1) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 1)
      assert_eq(v.groundspeed_kt, Some(110.0))
      assert_eq(v.vertical_rate_fpm, Some(6336))
      assert_eq(v.geo_minus_baro_ft, Some(1225))
    }
    _ => fail("expected AirborneVelocity")
  }
  let sub2 = Frame::parse("8d4850209a006406419032a1aa2b")
  match decode_adsb(sub2) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 2)
      assert_eq(v.groundspeed_kt, Some(441.0))
      assert_eq(v.track_deg, Some(63.66691427422022))
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// TC19 subtype 4: supersonic airspeed, and subtype 3's IAS/TAS flag.
test "velocity subtype 4 scales airspeed by four" {
  let sub3_ias = Frame::parse("8da05f219b05f419019032aee7cf")
  match decode_adsb(sub3_ias) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 3)
      assert_eq(v.airspeed_kt, Some(199))
      assert_eq(v.airspeed_type, Some("IAS"))
      assert_eq(v.heading_deg, Some(175.78125))
    }
    _ => fail("expected AirborneVelocity")
  }
  let sub4_tas = Frame::parse("8da05f219c05f499019032ba1a76")
  match decode_adsb(sub4_tas) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 4)
      assert_eq(v.airspeed_kt, Some(796))
      assert_eq(v.airspeed_type, Some("TAS"))
      assert_eq(v.heading_deg, Some(175.78125))
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// A subtype 3 frame with the heading status bit clear and the airspeed
/// field zero: both fields are unavailable, and the type flag is still
/// reported.
test "velocity fields can be unavailable" {
  let f = Frame::parse("8da05f219b01f400019032b1bd7c")
  match decode_adsb(f) {
    AirborneVelocity(v) => {
      assert_eq(v.airspeed_kt, None)
      assert_eq(v.heading_deg, None)
      assert_eq(v.airspeed_type, Some("IAS"))
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// GNSS altitude type codes: TC 20 converts the 12-bit metre field to
/// feet and reports NUCp 9; TC 22 is NUCp 0. pyModeS reports 12493 ft and
/// 9842 ft for these two frames.
test "GNSS altitude type codes" {
  let f20 = Frame::parse("8d40621da0ee02d690c8ac0ad7e6")
  match decode_adsb(f20) {
    AirbornePosition(p) => {
      assert_eq(p.typecode, 20)
      assert_eq(p.altitude_ft, Some(12493))
      assert_eq(p.nuc_p, 9)
    }
    _ => fail("expected AirbornePosition")
  }
  let f22 = Frame::parse("8d40621db0bb82d690c8ac8cd957")
  match decode_adsb(f22) {
    AirbornePosition(p) => {
      assert_eq(p.typecode, 22)
      assert_eq(p.altitude_ft, Some(9842))
      assert_eq(p.nuc_p, 0)
    }
    _ => fail("expected AirbornePosition")
  }
}

///|
/// A surface frame with the track status bit clear reports no track, but
/// its speed and CPR fields are still there.
test "surface frame without track" {
  let f = Frame::parse("8d4841753aa0038733c8cdcf7682")
  match decode_adsb(f) {
    SurfacePosition(s) => {
      assert_eq(s.track_valid, false)
      assert_eq(s.track_deg, None)
      assert_eq(s.groundspeed_kt, Some(18.0))
      assert_eq(s.cpr.lat, 115609)
    }
    _ => fail("expected SurfacePosition")
  }
}

///|
/// A type code with no ADS-B meaning is reported as Reserved, not
/// guessed into the nearest register. TC 0 is the reserved code above the
/// identification range.
test "reserved type code" {
  let f = Frame::parse("8d4840d600000000000000ad2f87")
  match decode_adsb(f) {
    Reserved(typecode~) => assert_eq(typecode, 0)
    _ => fail("expected Reserved")
  }
}

///|
/// Synthetic all-zero frames with valid CRCs cover the NUCp branches not
/// present in the real corpora: TC 5 (NUCp 9), TC 8 (NUCp 6), TC 21
/// (NUCp 8), and reserved TC 23.
test "NUCp for surface and GNSS type codes" {
  assert_eq(nuc_p_of(5), 9)
  assert_eq(nuc_p_of(6), 8)
  assert_eq(nuc_p_of(7), 7)
  assert_eq(nuc_p_of(8), 6)
  assert_eq(nuc_p_of(21), 8)
  assert_eq(nuc_p_of(0), 0)
  assert_eq(nuc_p_of(23), 0)
  match decode_adsb(Frame::parse("8D48417528000000000000D23453")) {
    SurfacePosition(s) => {
      assert_eq(s.typecode, 5)
      assert_eq(s.movement, 0)
      assert_eq(s.groundspeed_kt, None)
      assert_eq(s.track_valid, false)
      assert_eq(s.track_deg, None)
    }
    _ => fail("expected SurfacePosition")
  }
  match decode_adsb(Frame::parse("8D40621DA800000000000078F181")) {
    AirbornePosition(p) => {
      assert_eq(p.typecode, 21)
      assert_eq(p.nuc_p, 8)
      assert_eq(p.altitude_ft, Some(0))
    }
    _ => fail("expected AirbornePosition")
  }
  match decode_adsb(Frame::parse("8D406B90B8000000000000BE5F0F")) {
    Reserved(typecode~) => assert_eq(typecode, 23)
    _ => fail("expected Reserved")
  }
}

///|
/// Velocity frames with every magnitude field zero: speed, track, vertical
/// rate and geo-minus-baro are all unavailable, matching pyModeS.
test "velocity with all fields unavailable" {
  match decode_adsb(Frame::parse("8D406B90990000000000001203BE")) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 1)
      assert_eq(v.groundspeed_kt, None)
      assert_eq(v.track_deg, None)
      assert_eq(v.vertical_rate_fpm, None)
      assert_eq(v.geo_minus_baro_ft, None)
    }
    _ => fail("expected AirborneVelocity")
  }
  match decode_adsb(Frame::parse("8D406B909B000000000000550259")) {
    AirborneVelocity(v) => {
      assert_eq(v.subtype, 3)
      assert_eq(v.airspeed_kt, None)
      assert_eq(v.heading_deg, None)
      assert_eq(v.airspeed_type, Some("IAS"))
      assert_eq(v.vertical_rate_fpm, None)
    }
    _ => fail("expected AirborneVelocity")
  }
}

///|
/// An airborne position frame with altitude code zero reports no altitude.
test "airborne position with unknown altitude" {
  match decode_adsb(Frame::parse("8D40621D58000000000000EFE579")) {
    AirbornePosition(p) => {
      assert_eq(p.typecode, 11)
      assert_eq(p.altitude_ft, None)
      assert_eq(p.nuc_p, 7)
    }
    _ => fail("expected AirbornePosition")
  }
}

///|
/// Velocity frames with a negative GNSS-minus-barometric difference; the
/// first has a positive vertical rate, the second a negative one. pyModeS
/// reports -1000 for the difference and 640 / -640 fpm for the rate.
test "velocity with negative geo-minus-baro" {
  match decode_adsb(Frame::parse("8D406B9099006406402CA9406862")) {
    AirborneVelocity(v) => {
      assert_eq(v.groundspeed_kt, Some(110.0))
      assert_eq(v.vertical_rate_fpm, Some(640))
      assert_eq(v.geo_minus_baro_ft, Some(-1000))
    }
    _ => fail("expected AirborneVelocity")
  }
  match decode_adsb(Frame::parse("8D406B9099006406482CA92ECA6A")) {
    AirborneVelocity(v) => {
      assert_eq(v.vertical_rate_fpm, Some(-640))
      assert_eq(v.geo_minus_baro_ft, Some(-1000))
    }
    _ => fail("expected AirborneVelocity")
  }
}
