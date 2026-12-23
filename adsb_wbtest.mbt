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
