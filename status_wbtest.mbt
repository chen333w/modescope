///| Tests for the ADS-B status messages (TC 28/29/31: BDS 6,1 / 6,2 / 6,5),
/// the Comm-B format-identified registers (BDS 1,0 / 1,7 / 3,0) and the ACAS
/// resolution advisory shared by BDS 3,0 and TC 28 subtype 2. Reference
/// values are what pyModeS prints for the same frames.

///|
/// TC 28 subtype 1: the pyModeS corpus frame reports no emergency and
/// squawk 6513; a synthetic frame with state 1 and identity code 0x0808
/// reports general emergency and squawk 1200.
test "TC 28 subtype 1 aircraft status" {
  let f = Frame::parse("8DA2C1B6E112B600000000760759")
  match decode_adsb(f) {
    AircraftStatus(Emergency(e)) => {
      assert_eq(e.emergency_state, 0)
      assert_eq(e.emergency_text, Some("No emergency"))
      assert_eq(e.squawk, "6513")
    }
    _ => fail("expected Emergency status")
  }
  match decode_adsb(Frame::parse("8D400004E1280800000000B7DF4E")) {
    AircraftStatus(Emergency(e)) => {
      assert_eq(e.emergency_state, 1)
      assert_eq(e.emergency_text, Some("General emergency"))
      assert_eq(e.squawk, "1200")
    }
    _ => fail("expected Emergency status")
  }
}

///|
/// Emergency state text for all eight codes; 7 is reserved.
test "emergency state text table" {
  assert_eq(emergency_text(0), Some("No emergency"))
  assert_eq(emergency_text(1), Some("General emergency"))
  assert_eq(emergency_text(2), Some("Lifeguard/medical emergency"))
  assert_eq(emergency_text(3), Some("Minimum fuel"))
  assert_eq(emergency_text(4), Some("No communications"))
  assert_eq(emergency_text(5), Some("Unlawful interference"))
  assert_eq(emergency_text(6), Some("Downed aircraft"))
  assert_eq(emergency_text(7), None)
}

///|
/// TC 28 subtype 1 with emergency state 7 (reserved): state is reported,
/// text is None.
test "TC 28 subtype 1 reserved emergency state" {
  match decode_adsb(Frame::parse("8D400007E1E80800000000126FEC")) {
    AircraftStatus(Emergency(e)) => {
      assert_eq(e.emergency_state, 7)
      assert_eq(e.emergency_text, None)
      assert_eq(e.squawk, "1200")
    }
    _ => fail("expected Emergency status")
  }
}

///|
/// TC 28 subtype 2: ACAS RA broadcast with a threat ICAO. Matches pyModeS
/// for the same frame: issued RA, corrective, upward, no-below, terminated.
test "TC 28 subtype 2 ACAS RA with threat ICAO" {
  match decode_adsb(Frame::parse("8D400003E2C00226AF37BC0B1079")) {
    AircraftStatus(AcasRaBroadcast(ra)) => {
      assert_eq(ra.threat_type_indicator, 1)
      assert_eq(ra.issued_ra, true)
      assert_eq(ra.corrective, true)
      assert_eq(ra.downward_sense, false)
      assert_eq(ra.increased_rate, false)
      assert_eq(ra.sense_reversal, false)
      assert_eq(ra.altitude_crossing, false)
      assert_eq(ra.positive, false)
      assert_eq(ra.no_below, true)
      assert_eq(ra.no_above, false)
      assert_eq(ra.no_left, false)
      assert_eq(ra.no_right, false)
      assert_eq(ra.ra_terminated, true)
      assert_eq(ra.multiple_threat, false)
      assert_eq(ra.threat_icao, Some("ABCDEF"))
      assert_eq(ra.threat_altitude_ft, None)
      assert_eq(ra.threat_range_nm, None)
      assert_eq(ra.threat_bearing_deg, None)
    }
    _ => fail("expected ACAS RA broadcast")
  }
}

///|
/// TC 28 subtype 2 with an altitude/range/bearing threat: 38000 ft,
/// 5.0 NM, 183 degrees.
test "TC 28 subtype 2 ACAS RA with altitude range bearing" {
  match decode_adsb(Frame::parse("8D400005E280020B070CDF61C711")) {
    AircraftStatus(AcasRaBroadcast(ra)) => {
      assert_eq(ra.threat_type_indicator, 2)
      assert_eq(ra.threat_altitude_ft, Some(38000))
      assert_eq(ra.threat_range_nm, Some(5.0))
      assert_eq(ra.threat_bearing_deg, Some(183))
      assert_eq(ra.threat_icao, None)
    }
    _ => fail("expected ACAS RA broadcast")
  }
}

///|
/// TC 28 with a subtype other than 1 or 2 is kept as Other with its
/// subtype number. pyModeS reports the same subtype numbers for these
/// frames.
test "TC 28 other subtype" {
  let me = 28L << 51
  match decode_aircraft_status(me) {
    Other(subtype~) => assert_eq(subtype, 0)
    _ => fail("expected Other subtype")
  }
  match decode_adsb(Frame::parse("8D400008E31234560000004AE21C")) {
    AircraftStatus(Other(subtype~)) => assert_eq(subtype, 3)
    _ => fail("expected Other subtype 3")
  }
  match decode_adsb(Frame::parse("8D400008E7123456000000C4E1D2")) {
    AircraftStatus(Other(subtype~)) => assert_eq(subtype, 7)
    _ => fail("expected Other subtype 7")
  }
}

///|
/// TC 29 and TC 31 with subtypes other than the common ones still decode
/// with the same layout, as pyModeS does. Reference frames: TC 29 subtype 2
/// with FMS-selected 1568 ft, TC 31 subtype 3 version 2.
test "TC 29 and TC 31 uncommon subtypes" {
  match decode_adsb(Frame::parse("8D400009EC8320000000008FEADE")) {
    TargetStateAndStatus(t) => {
      assert_eq(t.subtype, 2)
      assert_eq(t.selected_altitude_ft, Some(1568))
      assert_eq(t.selected_altitude_source, "FMS")
      assert_eq(t.baro_pressure_setting_mb, None)
      assert_eq(t.selected_heading_deg, None)
      assert_eq(t.autopilot, None)
    }
    _ => fail("expected TargetStateAndStatus")
  }
  match decode_adsb(Frame::parse("8D40000AFB0000000040004D67D7")) {
    OperationalStatus(o) => {
      assert_eq(o.subtype, 3)
      assert_eq(o.version, 2)
      assert_eq(o.nic_baro, None)
      assert_eq(o.sil_supplement, Some(0))
    }
    _ => fail("expected OperationalStatus")
  }
}

///|
/// TC 29 target state: the golden DO-260B frame pyModeS uses reports
/// 16992 ft MCP/FCU, 1012.8 mbar, 66.796875 deg, AP/VNAV/LNAV on.
test "TC 29 target state and status" {
  match decode_adsb(Frame::parse("8DA05629EA21485CBF3F8CADAEEB")) {
    TargetStateAndStatus(t) => {
      assert_eq(t.subtype, 1)
      assert_eq(t.selected_altitude_ft, Some(16992))
      assert_eq(t.selected_altitude_source, "MCP/FCU")
      assert_eq(t.baro_pressure_setting_mb, Some(1012.8))
      assert_eq(t.selected_heading_deg, Some(66.796875))
      assert_eq(t.nac_p, 9)
      assert_eq(t.nic_baro, 1)
      assert_eq(t.sil, 3)
      assert_eq(t.autopilot, Some(true))
      assert_eq(t.vnav_mode, Some(true))
      assert_eq(t.altitude_hold_mode, Some(false))
      assert_eq(t.approach_mode, Some(false))
      assert_eq(t.lnav_mode, Some(true))
      assert_eq(t.tcas_operational, true)
    }
    _ => fail("expected TargetStateAndStatus")
  }
}

///|
/// TC 29 with every status bit clear: unavailable fields are None, source
/// is "N/A", the mode flags are None, and TCAS is not reported operational.
test "TC 29 all fields unavailable" {
  match decode_adsb(Frame::parse("8D400010E80000000000007478B4")) {
    TargetStateAndStatus(t) => {
      assert_eq(t.selected_altitude_ft, None)
      assert_eq(t.selected_altitude_source, "N/A")
      assert_eq(t.baro_pressure_setting_mb, None)
      assert_eq(t.selected_heading_deg, None)
      assert_eq(t.autopilot, None)
      assert_eq(t.vnav_mode, None)
      assert_eq(t.altitude_hold_mode, None)
      assert_eq(t.approach_mode, None)
      assert_eq(t.lnav_mode, None)
      assert_eq(t.tcas_operational, false)
    }
    _ => fail("expected TargetStateAndStatus")
  }
}

///|
/// TC 29 with FMS selected as altitude source and all mode flags set:
/// synthetic frame, verified against pyModeS: 3136 ft FMS, 1038.4 mbar,
/// heading 180, AP on, VNAV off, ALT HOLD on, approach on, LNAV off.
test "TC 29 FMS source and mode flags" {
  match decode_adsb(Frame::parse("8D400012EA86395E00FB5809E60D")) {
    TargetStateAndStatus(t) => {
      assert_eq(t.subtype, 1)
      assert_eq(t.selected_altitude_ft, Some(3136))
      assert_eq(t.selected_altitude_source, "FMS")
      assert_eq(t.baro_pressure_setting_mb, Some(1038.4))
      assert_eq(t.selected_heading_deg, Some(180.0))
      assert_eq(t.nac_p, 7)
      assert_eq(t.sil, 2)
      assert_eq(t.autopilot, Some(true))
      assert_eq(t.vnav_mode, Some(false))
      assert_eq(t.altitude_hold_mode, Some(true))
      assert_eq(t.approach_mode, Some(true))
      assert_eq(t.lnav_mode, Some(false))
    }
    _ => fail("expected TargetStateAndStatus")
  }
}

///|
/// TC 31 operational status: v2 airborne synthetic frame with capability
/// class 0x1234, operational mode 0x5678, NIC baro and SIL supplement.
test "TC 31 operational status version 2 airborne" {
  match decode_adsb(Frame::parse("8D400000F8123456785A3A8E48D6")) {
    OperationalStatus(o) => {
      assert_eq(o.subtype, 0)
      assert_eq(o.capability_class, 0x1234)
      assert_eq(o.operational_mode, 0x5678)
      assert_eq(o.version, 2)
      assert_eq(o.nic_supplement_a, 1)
      assert_eq(o.nac_p, 10)
      assert_eq(o.gva, 0)
      assert_eq(o.sil, 3)
      assert_eq(o.nic_baro, Some(1))
      assert_eq(o.hrd, 0)
      assert_eq(o.sil_supplement, Some(1))
    }
    _ => fail("expected OperationalStatus")
  }
}

///|
/// TC 31 operational status: v1 airborne frame has NIC baro but no SIL
/// supplement (that field is defined for version 2 only).
test "TC 31 operational status version 1 airborne" {
  match decode_adsb(Frame::parse("8D400013F8000000002510C79AA0")) {
    OperationalStatus(o) => {
      assert_eq(o.version, 1)
      assert_eq(o.nac_p, 5)
      assert_eq(o.sil, 1)
      assert_eq(o.nic_baro, Some(0))
      assert_eq(o.sil_supplement, None)
    }
    _ => fail("expected OperationalStatus")
  }
}

///|
/// TC 31 surface subtype 1 with version 2: no NIC baro (airborne only), SIL
/// supplement present. Reference values from pyModeS.
test "TC 31 operational status surface subtype" {
  match decode_adsb(Frame::parse("8D400001F900FF0001482404C720")) {
    OperationalStatus(o) => {
      assert_eq(o.subtype, 1)
      assert_eq(o.capability_class, 255)
      assert_eq(o.operational_mode, 1)
      assert_eq(o.version, 2)
      assert_eq(o.nac_p, 8)
      assert_eq(o.sil, 2)
      assert_eq(o.hrd, 1)
      assert_eq(o.nic_baro, None)
      assert_eq(o.sil_supplement, Some(0))
    }
    _ => fail("expected OperationalStatus")
  }
  // Version 0 airborne: NIC baro is not defined and stays None.
  match decode_adsb(Frame::parse("8D400002F8000000000000A3ADD7")) {
    OperationalStatus(o) => {
      assert_eq(o.version, 0)
      assert_eq(o.nic_baro, None)
      assert_eq(o.sil_supplement, None)
    }
    _ => fail("expected OperationalStatus")
  }
}

///|
/// TC 30 is not decoded by this library (an operational-status extension
/// some transponders use); it comes back as Reserved, not misread.
test "TC 30 stays reserved" {
  assert_eq(nuc_p_of(30), 0)
  let f = Frame::parse("8D400006F000000000000044C2C3")
  assert_eq(f.crc_valid, true)
  match decode_adsb(f) {
    Reserved(typecode~) => assert_eq(typecode, 30)
    _ => fail("expected Reserved for TC 30")
  }
}
