///| Tests for the Comm-B register classification (BDS 1,0 / 1,7 / 2,0 /
/// 3,0) and the ACAS RA decoder. Real frames come from pyModeS's sample
/// data; the synthetic frames carry a reference CRC and their expected
/// values are what pyModeS prints for them.

///|
/// Real DF20 frame with a BDS 1,0 data link capability report: 1625 ft,
/// format byte 0x10, ACAS operational, subnetwork version 0.
test "Comm-B BDS 1,0 data link capability" {
  let f = Frame::parse("A000019910010080F500004315B2")
  let r = decode_commb(f)
  assert_eq(r.df, 20)
  assert_eq(r.flight_status, 0)
  assert_eq(r.altitude_ft, Some(1625))
  assert_eq(r.mb_format_byte, 0x10)
  assert_eq(r.callsign, None)
  match r.register {
    DataLinkCapability(c) => {
      assert_eq(c.config, false)
      assert_eq(c.overlay_command_capability, false)
      assert_eq(c.acas_operational, true)
      assert_eq(c.mode_s_subnetwork_version, 0)
      assert_eq(c.transponder_level5, false)
      assert_eq(c.mode_s_specific_services, true)
      assert_eq(c.uplink_elm_throughput, 0)
      assert_eq(c.downlink_elm_throughput, 0)
      assert_eq(c.aircraft_identification_capability, true)
      assert_eq(c.squitter_capability, true)
      assert_eq(c.surveillance_identifier_code, true)
      assert_eq(c.common_usage_gicb_capability, true)
      assert_eq(c.acas_hybrid_surveillance, false)
      assert_eq(c.acas_resolution_advisory, true)
      assert_eq(c.acas_rtca_version, 1)
      assert_eq(c.dte_status, 0)
    }
    _ => fail("expected DataLinkCapability")
  }
}

///|
/// A second real BDS 1,0 frame with the overlay command capability and
/// subnetwork version 5 set (35000 ft).
test "Comm-B BDS 1,0 overlay capability" {
  let r = decode_commb(Frame::parse("A000169010030A80FD0000C5CAAE"))
  assert_eq(r.altitude_ft, Some(35000))
  match r.register {
    DataLinkCapability(c) => {
      assert_eq(c.overlay_command_capability, true)
      assert_eq(c.mode_s_subnetwork_version, 5)
      assert_eq(c.acas_hybrid_surveillance, true)
    }
    _ => fail("expected DataLinkCapability")
  }
}

///|
/// A 0x10 format byte with non-zero reserved bits is not a BDS 1,0
/// report: pyModeS leaves it unclassified and so does this decoder.
test "BDS 1,0 reserved bits reject the register" {
  let r = decode_commb(Frame::parse("A8000808100400000000009F8987"))
  assert_eq(r.mb_format_byte, 0x10)
  assert_eq(r.callsign, None)
  assert_true(r.register is Unknown)
  assert_eq(is_bds10(0x10040000000000L), false)
  assert_eq(is_bds10(0x10010080F50000L), true)
}

///|
/// Real DF20 frame with a BDS 1,7 common usage GICB capability report at
/// 9200 ft: eleven registers supported, listed in map order.
test "Comm-B BDS 1,7 GICB capability report" {
  let r = decode_commb(Frame::parse("A0000638FA81C10000000081A92F"))
  assert_eq(r.altitude_ft, Some(9200))
  assert_eq(r.mb_format_byte, 0xFA)
  match r.register {
    GicbCapability(codes) => {
      assert_eq(codes.length(), 11)
      assert_eq(codes[0], "0,5")
      assert_eq(codes[1], "0,6")
      assert_eq(codes[5], "2,0")
      assert_eq(codes[6], "4,0")
      assert_eq(codes[8], "5,1")
      assert_eq(codes[10], "6,0")
    }
    _ => fail("expected GicbCapability")
  }
  // The map names cover 24 registers; index 6 is BDS 2,0, out of range is
  // None.
  assert_eq(gicb_register_name(0), Some("0,5"))
  assert_eq(gicb_register_name(6), Some("2,0"))
  assert_eq(gicb_register_name(23), Some("6,0"))
  assert_eq(gicb_register_name(24), None)
  assert_eq(gicb_register_name(-1), None)
  // A BDS 1,7 report without the mandatory BDS 2,0 bit is rejected, as is
  // the all-zero payload.
  assert_eq(is_bds17(0L), false)
  assert_eq(is_bds17(0x40000000000000L), false)
  assert_eq(is_bds17(0x2000000000000L), true)
  // A non-zero trailing bit breaks the reserved-bits-zero rule.
  assert_eq(is_bds17(0x2000000000001L), false)
}

///|
/// Comm-B BDS 3,0 ACAS resolution advisory with a threat ICAO (DF21).
test "Comm-B BDS 3,0 ACAS RA with threat ICAO" {
  let r = decode_commb(Frame::parse("A800080830C00206AF37BC0E3F19"))
  assert_eq(r.df, 21)
  assert_eq(r.squawk, Some("1200"))
  assert_eq(r.mb_format_byte, 0x30)
  assert_eq(r.callsign, None)
  match r.register {
    AcasRa(ra) => {
      assert_eq(ra.threat_type_indicator, 1)
      assert_eq(ra.issued_ra, true)
      assert_eq(ra.corrective, true)
      assert_eq(ra.downward_sense, false)
      assert_eq(ra.no_below, true)
      assert_eq(ra.ra_terminated, false)
      assert_eq(ra.threat_icao, Some("ABCDEF"))
    }
    _ => fail("expected AcasRa")
  }
}

///|
/// Comm-B BDS 3,0 with an altitude/range/bearing threat: 38000 ft, 5.0 NM,
/// 183 degrees; and a TTI 0 frame with no threat identity.
test "Comm-B BDS 3,0 ACAS RA threat altitude and range" {
  match decode_commb(Frame::parse("A80008083080020B070CDF1DA6EB")).register {
    AcasRa(ra) => {
      assert_eq(ra.threat_type_indicator, 2)
      assert_eq(ra.threat_altitude_ft, Some(38000))
      assert_eq(ra.threat_range_nm, Some(5.0))
      assert_eq(ra.threat_bearing_deg, Some(183))
      assert_eq(ra.threat_icao, None)
    }
    _ => fail("expected AcasRa")
  }
  match decode_commb(Frame::parse("A800080830000050000000842E07")).register {
    AcasRa(ra) => {
      assert_eq(ra.threat_type_indicator, 0)
      assert_eq(ra.issued_ra, false)
      assert_eq(ra.no_right, true)
      assert_eq(ra.multiple_threat, true)
      assert_eq(ra.threat_icao, None)
      assert_eq(ra.threat_altitude_ft, None)
      assert_eq(ra.threat_range_nm, None)
      assert_eq(ra.threat_bearing_deg, None)
    }
    _ => fail("expected AcasRa")
  }
}

///|
/// BDS 3,0 validity: the reserved ARA bits (15..21) must be below 48 and
/// the threat type indicator must not be the reserved value 3.
test "BDS 3,0 validator bounds" {
  assert_eq(is_bds30(0x30800000000000L), true)
  assert_eq(is_bds30(0x30000000000000L), true)
  // ARA reserved bits = 47 is the largest accepted, 48 is rejected.
  assert_eq(is_bds30(0x30800000000000L | (0x2FL << 34)), true)
  assert_eq(is_bds30(0x30800000000000L | (0x30L << 34)), false)
  assert_eq(is_bds30(0x30800000000000L | (3L << 26)), false)
  assert_eq(is_bds30(0x20800000000000L), false)
  let tti3 = decode_commb(Frame::parse("A80008083000000C000000CB3446"))
  assert_true(tti3.register is Unknown)
  let ara48 = decode_commb(Frame::parse("A80008083000C004000000D30A5E"))
  assert_true(ara48.register is Unknown)
}

///|
/// BDS 2,0 callsigns: trailing spaces trimmed, interior space preserved,
/// an all-space payload is an empty callsign, and an invalid slot means
/// the payload is not BDS 2,0.
test "Comm-B BDS 2,0 callsign edge cases" {
  match decode_commb(Frame::parse("A8000808200815F1CB3820C85D60")).register {
    AircraftIdentification(callsign~) => assert_eq(callsign, "BAW123")
    _ => fail("expected AircraftIdentification")
  }
  match decode_commb(Frame::parse("A800080820081817C72CE0DC662F")).register {
    AircraftIdentification(callsign~) => assert_eq(callsign, "BA W123")
    _ => fail("expected AircraftIdentification")
  }
  match decode_commb(Frame::parse("A80008082082082082082060825A")).register {
    AircraftIdentification(callsign~) => assert_eq(callsign, "")
    _ => fail("expected AircraftIdentification with empty callsign")
  }
  let bad = decode_commb(Frame::parse("A800080820040000000000D7BCE2"))
  assert_true(bad.register is Unknown)
  assert_eq(bad.callsign, None)
  let zero = decode_commb(Frame::parse("A8000808000000000000008CEAFE"))
  assert_true(zero.register is Unknown)
  assert_eq(zero.mb_format_byte, 0)
}

///|
/// DF20 with a BDS 2,0 payload carries both an altitude and a callsign.
test "DF20 Comm-B with BDS 2,0 callsign" {
  let r = decode_commb(Frame::parse("A0000E38200815F1CB3820E7F9CC"))
  assert_eq(r.df, 20)
  assert_eq(r.altitude_ft, Some(22000))
  assert_eq(r.squawk, None)
  assert_eq(r.callsign, Some("BAW123"))
}

///|
/// The FS field of a Comm-B header is exposed, not hard-coded: the FS=6
/// frame from pyModeS's sample data reports 6.
test "Comm-B flight status field" {
  let r = decode_commb(Frame::parse("A6FAA2A000161DB2C80030A40000"))
  assert_eq(r.df, 20)
  assert_eq(r.flight_status, 6)
  assert_eq(r.mb_format_byte, 0)
  assert_true(r.register is Unknown)
}

///|
/// is_bds10 rejects a payload whose format byte is not 0x10.
test "is_bds10 rejects other format bytes" {
  assert_eq(is_bds10(0x20000000000000L), false)
  assert_eq(is_bds10(0x00000000000000L), false)
  assert_eq(is_bds10(0x10000000000000L), true)
}
