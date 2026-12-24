//! Rest-stop, shower and truck-parking rules: who belongs on which list.

use flows_core::rest_filter::{classify, KIND_SERVICES, KIND_TRUCK_STOP};

const BUCEES: &str = "amenity=fuel;brand=Buc-ee's";
const PILOT: &str = "amenity=fuel;brand=Pilot";

#[test]
fn bucees_is_a_rest_stop_only() {
    // Rest: kept, as a services stop that offers restrooms.
    let rest = classify("Buc-ee's", BUCEES);
    assert_eq!(rest[0], 1.0);
    assert_eq!(rest[1], KIND_SERVICES);
    // A Buc-ee's lot tagged as parking is not truck parking either.
    let lot = classify("Buc-ee's", "amenity=parking;hgv=yes;want=parking");
    assert_eq!(lot[0], 0.0);
    // Showers and truck parking: never (no shower, overnight parking not allowed).
    for want in ["want=shower", "want=parking"] {
        let tags = format!("{BUCEES};{want}");
        assert_eq!(classify("Buc-ee's", &tags)[0], 0.0, "{want}");
    }
}

#[test]
fn major_truck_stops_still_take_showers_and_parking() {
    for want in ["want=shower", "want=parking"] {
        let tags = format!("{PILOT};{want}");
        let r = classify("Pilot Travel Center", &tags);
        assert_eq!((r[0], r[1]), (1.0, KIND_TRUCK_STOP), "{want}");
    }
}
