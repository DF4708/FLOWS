// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! flows-core — FLOWS compute core (Phase R0 proof-of-concept).
//!
//! See docs/RUST_SWIFT_MIGRATION.md. This crate is the first slice of the
//! R → Rust port: pure, side-effect-free functions verified byte-identical
//! to their R oracle. It is the compute library behind the app's risk
//! equations and polyline decoding (through flows-bridge), the transit engine,
//! and the offline tooling (gtfs-ftt, the trainers).
//!
//! Modules:
//!   risk     — risk band classification (port of R/scoring.R)
//!   scoring  — piecewise hazard scoring + the R/forecast.R predictors
//!   families — hazard families and the two-tier realized-risk model
//!              (port of R/families.R: weights, noisy-OR, primary vs
//!              secondary, alert classification, area naming)
//!   distance — Euclidean distance kernel (scalar reference; R-bridge only)
//!   polyline — encoded-polyline decoder (safe; the hand-asm and raw-pointer
//!              variants were both retired on measurement — see bin/bench.rs)
//!   swift_text — Swift's String rules (clusters, casing, canonical
//!              equivalence, Foundation search, Double parsing) from the
//!              runtime's own tables
//!   places_text — brand, price and tag text on swift_text
//!   risk_field — the ZIP-level risk field: FRB1 reader, grid lookup,
//!              viewport selection, harmonic rescore
//!   forecast — the forecast predictors over climate + scoring
//!   route_blend — a whole road scored in one call: field, forecast,
//!              flood evidence, live feeds, alerts, closures
//!   corridor_watch — the live corridor watch's rules: window, slice,
//!              reading, fold
//!   route_designations — which route earns Safest, Cheapest,
//!              Efficient, the trucker badge, and time behind the fastest
//!   trip_readouts — the numbers behind the distance and time readouts:
//!              feet and miles, minutes and hours, alert share, grade
//!   viewport_point — the map sweep at one point: the families that show,
//!              the band input and what names the badge
//!   leg_geometry — one leg of road as numbers: matching a fix, the turn and
//!              the road left, the point ahead, halving, check points, steep signs
//!   hazard_feeds — live feed scores, the alert service's geometry and
//!              severity rules, the CRE fuel scan
//!   long_trips — the fuel warning, the long-trip share and the saved road
//!              corridors
//!   tags_and_replies — route tags, sensor replies, spoken replies and the
//!              radio directory's rules on swift_text
//!   recents_and_rides — pasted coordinates, recent places, rental counters
//!              and the emergency radio's station rules on swift_text
//!
//! flows-core has no FFI of its own and never will: `#[no_mangle]` is
//! rejected by `forbid(unsafe_code)`. The app reaches these functions through
//! the separate `flows-bridge` crate, whose swift-bridge declarations forward
//! here; this crate does not know Swift exists.
//!
//! Nothing here performs I/O or holds state; every function is a pure
//! transform, which is exactly why it can be verified against R exactly.
//!
//! # Safe-Rust enforcement (3.15)
//!
//! `unsafe_code` is FORBIDDEN crate-wide, with no carve-out — `forbid` cannot
//! be lifted by an inner `allow`, so this is the strongest form the compiler
//! offers. Getting here took three deletions rather than three rewrites: the
//! raw-pointer polyline kernel (retired on measurement, 3.15 being explicit
//! that a benchmark buys no exception), five FFI exports the Swift app never
//! referenced, and finally the two pointer-passing exports themselves —
//! `flows_polyline_decode`, whose Swift caller already had a value-identical
//! native decoder, and `flows_transit_plan`, which had no caller at all.
//!
//! Nothing here crosses a language boundary. `flows-bridge` holds the
//! swift-bridge declarations and forwards into this crate, so the domain code
//! stays dependency-free and free of unsafe. (swift-bridge's generated glue
//! does contain `unsafe`; it lives in flows-bridge, not here — see that
//! crate's Cargo.toml.)
#![forbid(unsafe_code)]

pub mod airports;
pub mod airports_table;
pub mod alert_text;
pub mod alerts;
pub mod badges;
pub mod box_cover;
pub mod bridges;
pub mod ch;
pub mod charge_ask;
pub mod climate;
pub mod corridor_watch;
pub mod delivery_link;
pub mod distance;
pub mod families;
pub mod fcmp;
pub mod ferries;
pub mod ferries_table;
pub(crate) mod fmath;
pub mod forecast;
pub mod fuel_points;
pub mod geo;
pub mod hazard_feeds;
pub mod intl_weather;
pub mod lane_timing;
pub mod learning;
pub mod leg_geometry;
pub mod link_setup;
pub mod live_warning;
pub mod long_trips;
pub mod maneuver;
pub mod meal_windows;
pub mod media_policy;
pub mod pixel_art;
pub mod places;
pub mod places_along;
pub mod places_text;
pub mod plan_run;
pub mod polyline;
pub mod preload;
pub mod pronounce;
pub mod recents_and_rides;
pub mod records;
pub mod rental_places;
mod rental_places_table;
pub mod rest_clock;
pub mod rest_filter;
pub mod risk;
pub mod risk_advice;
pub mod risk_area;
pub mod risk_field;
pub mod risk_spread;
pub mod risk_summary;
pub mod route_blend;
pub mod route_designations;
pub mod route_variety;
pub mod routing;
pub mod scoring;
pub mod seasonal;
pub mod share_link;
pub mod spoken_text;
pub mod stop_picks;
pub mod swift_text;
pub mod tags_and_replies;
pub mod time_zones;
pub mod tourist_info;
pub mod traffic_ahead;
pub mod transit;
pub mod travel_modes;
pub mod trip_readouts;
pub mod trip_shape;
pub mod trip_vehicle;
pub mod tutorial;
pub mod vehicle_policy;
pub mod viewport_point;
pub mod voice_rules;
pub mod wake_phrase;
pub mod walkthrough_radio;
pub mod wiki_text;
pub mod wind_stability;
pub mod wmo_alerts;

pub use families::{
    alert_family, dominant_family, family_weight, flood_elevation_multiplier, is_primary,
    is_secondary, noisy_or, peak_family, ranking_risk, realized_risk, SECONDARY_CEILING,
};
pub use risk::{risk_band, RiskBand, RISK_GREEN_MIN, RISK_RED_MIN, RISK_YELLOW_MIN};
pub use scoring::{
    forecast_composite, piecewise_score, piecewise_score_rowwise, pop_risk, temperature_anomalous,
    temperature_risk, wind_risk,
};
