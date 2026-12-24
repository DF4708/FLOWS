// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

//! Swift boundary for the trip-planning engines: the plan state machine,
//! route variety, the share link, the fuel lines, the charge ask, traffic
//! ahead, the rest clock, spoken text, the voice roster, the wake phrase,
//! link set-up, places along the route, the Wikipedia trim, the walkthrough
//! radio and the meal windows. Implementations live in `flows-core`; this
//! file only crosses. One file for the group; each forwarder is named for
//! its core module.
//!
//! - Text columns cross as one joined string plus the UTF-8 length of each
//!   piece and the count; a count the lengths do not hold, or a panic
//!   inside, answers the module's fail-closed value.
//! - swift-bridge must never see an empty buffer, so Swift answers an empty
//!   input itself and never crosses with one. Returned text is never empty
//!   (`-` stands for none).

use crate::{contain, split_texts};
use flows_core::{
    charge_ask, delivery_link, fuel_points, lane_timing, link_setup, meal_windows, pixel_art,
    places_along, plan_run, pronounce, rest_clock, rest_filter, risk_spread, route_variety,
    share_link, spoken_text, stop_picks, traffic_ahead, tutorial, voice_rules, wake_phrase,
    walkthrough_radio, wiki_text,
};

#[swift_bridge::bridge]
mod ffi {
    extern "Rust" {
        fn flows_plan_next(state: i64, event: i64, elapsed_ms: f64) -> i64;
        fn flows_plan_is_terminal(state: i64) -> bool;

        fn flows_rv_legal(facts: &[f64], n: i64, limits: &[f64]) -> Vec<f64>;
        fn flows_rv_next(
            legal_count: i64,
            extra_used: i64,
            flavours_left: i64,
            dry_streak: i64,
        ) -> i64;
        fn flows_rv_via(
            from_lat: f64,
            from_lon: f64,
            to_lat: f64,
            to_lon: f64,
            attempt: i64,
            seed: i64,
        ) -> Vec<f64>;
        fn flows_rv_wind_via(
            from_lat: f64,
            from_lon: f64,
            to_lat: f64,
            to_lon: f64,
            windy: &[f64],
            attempt: i64,
        ) -> Vec<f64>;
        fn flows_rv_draw_order(count: i64, selected: i64) -> Vec<f64>;
        fn flows_rv_point_at_mile(route: &[f64], n: i64, mile: f64) -> Vec<f64>;

        fn flows_share_encode(
            nums: &[f64],
            names_joined: &str,
            name_lens: &[i64],
            name_count: i64,
            stop_count: i64,
        ) -> String;
        fn flows_share_decode(link: &str) -> Vec<f64>;
        fn flows_share_names(link: &str) -> String;

        fn flows_delivery_decode(link: &str) -> Vec<f64>;
        fn flows_delivery_names(link: &str) -> String;
        fn flows_delivery_phone(link: &str) -> String;
        fn flows_delivery_drop_reached(
            dest_lat: f64,
            dest_lon: f64,
            drop_lat: f64,
            drop_lon: f64,
        ) -> bool;

        fn flows_fuel_range(inputs: &[f64]) -> f64;
        fn flows_fuel_points(
            trip_miles: f64,
            dest_to_station_miles: f64,
            full_range: f64,
            cur_range: f64,
            stops: &[f64],
        ) -> Vec<f64>;
        fn flows_fuel_crossed(prev_mile: f64, cur_mile: f64, marks: &[f64], handled: &[f64])
            -> i64;
        fn flows_fuel_past_end(trip_miles: f64, stations: &[f64]) -> f64;

        fn flows_stop_fuel_order(
            here_mile: f64,
            end_mile: f64,
            budget: f64,
            stops: &[f64],
            marks: &[f64],
            rows: &[f64],
        ) -> Vec<f64>;
        fn flows_stop_rank(budget: f64, rows: &[f64]) -> Vec<f64>;
        fn flows_stop_fuel_worth(name: &str) -> f64;
        fn flows_stop_usual_cost(tiers: &[f64], counts: &[f64]) -> f64;

        fn flows_charge_should_ask(
            is_ev: bool,
            readable: bool,
            home_dwell_s: f64,
            asked: bool,
        ) -> bool;
        fn flows_charge_dwell(arrived_home_at: f64, now: f64, at_home_now: bool) -> f64;
        fn flows_charge_level_after_yes(current: f64) -> f64;

        fn flows_traffic_jam(
            expected_s: f64,
            typical_s: f64,
            route_m: f64,
            learned_delay_s: f64,
        ) -> Vec<f64>;
        fn flows_traffic_clear_minutes(delays: &[f64]) -> f64;
        fn flows_traffic_choose(
            through_s: f64,
            around_s: f64,
            around_legal: bool,
            clear_s: f64,
            to_jam_s: f64,
            min_save_s: f64,
        ) -> i64;
        fn flows_traffic_typical_mph(typical_s: f64, route_m: f64) -> f64;
        fn flows_traffic_stretch_length(delay_s: f64, jam_mph: f64, typical_mph: f64) -> f64;
        fn flows_traffic_spoken_notice(jam_mph: f64, to_jam_min: f64) -> String;

        fn flows_rest_evaluate(inputs: &[f64]) -> Vec<f64>;
        fn flows_rest_miles_shown(
            secs_to_due: f64,
            miles_to_due: f64,
            trip_meters: f64,
            trip_seconds: f64,
        ) -> f64;

        fn flows_risk_seasonal_sigma(weekly: &[f64], week: i64) -> f64;
        fn flows_risk_year_sigma(table: &[u8], zip: &str, family: &str, week: i64) -> f64;
        fn flows_risk_stand_in_family(kind_name: &str) -> String;

        fn flows_lane_kind_side(instruction: &str, speed_mps: f64) -> i64;
        fn flows_lane_side_from_lanes(recommended: &[i64], total: i64) -> i64;
        fn flows_lane_distances(kind: i64, speed_mps: f64, gap_m: f64, lanes: i64) -> Vec<f64>;
        fn flows_lane_mean_gap(exits: i64, stretch_m: f64) -> f64;
        fn flows_lane_phase(distance_m: f64, start_m: f64, in_lane_m: f64) -> i64;
        fn flows_lane_exits_ahead(route: &[f64], junctions: &[f64], within_m: f64) -> i64;
        fn flows_lane_line(phase: i64, side: i64, kind: i64) -> String;

        fn flows_spoken_expand(line: &str) -> String;

        fn flows_pronounce_line(
            line: &str,
            table: &[u8],
            hand: &str,
            hand_lens: &[i64],
            hand_count: i64,
        ) -> Vec<f64>;
        fn flows_pronounce_ipa(
            line: &str,
            table: &[u8],
            hand: &str,
            hand_lens: &[i64],
            hand_count: i64,
        ) -> String;
        fn flows_pronounce_phone_ipa(code: i64) -> String;
        fn flows_pronounce_check(table: &[u8]) -> i64;

        fn flows_voice_pick(
            names_joined: &str,
            name_lens: &[i64],
            langs_joined: &str,
            lang_lens: &[i64],
            quality: &[f64],
            count: i64,
            want: i64,
        ) -> i64;
        fn flows_voice_slot_in_use(
            names_joined: &str,
            name_lens: &[i64],
            langs_joined: &str,
            lang_lens: &[i64],
            count: i64,
            want: i64,
        ) -> i64;
        fn flows_radio_follow_may(
            playing: i64,
            paused: bool,
            pinned: bool,
            monitoring: bool,
        ) -> bool;

        fn flows_wake_match(text: &str) -> i64;
        fn flows_name_is_flows(token: &str) -> bool;
        fn flows_wake_next(state: i64, event: i64) -> i64;

        fn flows_link_box_state(test: i64, edited_since_test: bool) -> i64;

        fn flows_places_corridor(
            route: &[f64],
            n: i64,
            cand: &[f64],
            m: i64,
            max_off_mi: f64,
        ) -> Vec<f64>;
        fn flows_rest_filter(
            names_joined: &str,
            name_lens: &[i64],
            tags_joined: &str,
            tag_lens: &[i64],
            count: i64,
        ) -> Vec<f64>;

        fn flows_wiki_trim(text: &str, max: i64) -> String;

        fn flows_wt_radio_pick(region: &str, regions_joined: &str, lens: &[i64], count: i64)
            -> i64;

        fn flows_meal_windows(
            table: &[u8],
            eta_s: &[f64],
            lat: &[f64],
            lon: &[f64],
            device_off_s: &[f64],
            n: i64,
        ) -> Vec<f64>;

        fn flows_pixel_scene(scene: i64, seed: i64, picks: &[f64]) -> Vec<u32>;
        fn flows_pixel_scene_frame(scene: i64, seed: i64, picks: &[f64], frame: i64) -> Vec<u32>;

        fn flows_tutorial_place(
            stage_w: f64,
            stage_h: f64,
            x: f64,
            y: f64,
            w: f64,
            h: f64,
            words_w: f64,
            words_h: f64,
        ) -> Vec<f64>;
        fn flows_tutorial_rows(table: &str, set: &str) -> Vec<f64>;
    }
}

fn count_of(n: i64) -> Option<usize> {
    usize::try_from(n).ok()
}

pub fn flows_plan_next(state: i64, event: i64, elapsed_ms: f64) -> i64 {
    contain(plan_run::FAILED, || {
        plan_run::next(state, event, elapsed_ms)
    })
}

pub fn flows_plan_is_terminal(state: i64) -> bool {
    contain(true, || plan_run::is_terminal(state))
}

pub fn flows_rv_legal(facts: &[f64], n: i64, limits: &[f64]) -> Vec<f64> {
    // Fails closed: a bad count answers no route legal.
    contain(vec![0.0], || match count_of(n) {
        Some(n) if n > 0 => route_variety::legal(facts, n, limits),
        _ => vec![0.0],
    })
}

pub fn flows_rv_next(
    legal_count: i64,
    extra_used: i64,
    flavours_left: i64,
    dry_streak: i64,
) -> i64 {
    contain(100, || {
        route_variety::next(legal_count, extra_used, flavours_left, dry_streak)
    })
}

/// A point beside the windy stretch to push a road through; NaNs when the
/// rule gives none.
pub fn flows_rv_wind_via(
    from_lat: f64,
    from_lon: f64,
    to_lat: f64,
    to_lon: f64,
    windy: &[f64],
    attempt: i64,
) -> Vec<f64> {
    contain(vec![f64::NAN, f64::NAN], || {
        route_variety::wind_via(from_lat, from_lon, to_lat, to_lon, windy, attempt)
    })
}

pub fn flows_rv_via(
    from_lat: f64,
    from_lon: f64,
    to_lat: f64,
    to_lon: f64,
    attempt: i64,
    seed: i64,
) -> Vec<f64> {
    contain(vec![f64::NAN, f64::NAN], || {
        route_variety::via(
            from_lat,
            from_lon,
            to_lat,
            to_lon,
            attempt,
            u64::try_from(seed).unwrap_or(0),
        )
    })
}

pub fn flows_rv_draw_order(count: i64, selected: i64) -> Vec<f64> {
    contain(vec![0.0], || {
        let order = route_variety::draw_order(count, selected);
        if order.is_empty() {
            vec![f64::NAN]
        } else {
            order
        }
    })
}

pub fn flows_rv_point_at_mile(route: &[f64], n: i64, mile: f64) -> Vec<f64> {
    contain(vec![f64::NAN; 3], || match count_of(n) {
        Some(n) => route_variety::point_at_mile(route, n, mile),
        None => vec![f64::NAN; 3],
    })
}

pub fn flows_share_encode(
    nums: &[f64],
    names_joined: &str,
    name_lens: &[i64],
    name_count: i64,
    stop_count: i64,
) -> String {
    contain("-".to_string(), || {
        let (Some(names), Some(stops)) = (
            count_of(name_count).and_then(|c| split_texts(names_joined, name_lens, c)),
            count_of(stop_count),
        ) else {
            return "-".to_string();
        };
        let link = share_link::encode(nums, &names, stops);
        if link.is_empty() {
            "-".to_string()
        } else {
            link
        }
    })
}

pub fn flows_share_decode(link: &str) -> Vec<f64> {
    contain(vec![share_link::MALFORMED], || {
        share_link::decode_flat(link)
    })
}

pub fn flows_share_names(link: &str) -> String {
    contain("-".to_string(), || share_link::names_joined(link))
}

pub fn flows_delivery_decode(link: &str) -> Vec<f64> {
    contain(vec![delivery_link::MALFORMED], || {
        delivery_link::decode_flat(link)
    })
}

pub fn flows_delivery_names(link: &str) -> String {
    contain("-".to_string(), || delivery_link::names_joined(link))
}

pub fn flows_delivery_phone(link: &str) -> String {
    contain(String::new(), || delivery_link::phone(link))
}

pub fn flows_delivery_drop_reached(
    dest_lat: f64,
    dest_lon: f64,
    drop_lat: f64,
    drop_lon: f64,
) -> bool {
    contain(false, || {
        delivery_link::drop_reached(dest_lat, dest_lon, drop_lat, drop_lon)
    })
}

pub fn flows_fuel_range(inputs: &[f64]) -> f64 {
    contain(f64::NAN, || fuel_points::range_miles(inputs))
}

pub fn flows_fuel_points(
    trip_miles: f64,
    dest_to_station_miles: f64,
    full_range: f64,
    cur_range: f64,
    stops: &[f64],
) -> Vec<f64> {
    contain(vec![fuel_points::STATUS_UNKNOWN, 0.0, 0.0], || {
        fuel_points::points(
            trip_miles,
            dest_to_station_miles,
            full_range,
            cur_range,
            stops,
        )
    })
}

/// Miles from the trip's end to the nearest station (`along, off` pairs); 0
/// for none.
pub fn flows_fuel_past_end(trip_miles: f64, stations: &[f64]) -> f64 {
    contain(0.0, || fuel_points::miles_past_end(trip_miles, stations))
}

/// The fuel list in the order to show it: `[from, yellow, red]` and then
/// `(row, band)` pairs. An empty answer when something went wrong.
pub fn flows_stop_fuel_order(
    here_mile: f64,
    end_mile: f64,
    budget: f64,
    stops: &[f64],
    marks: &[f64],
    rows: &[f64],
) -> Vec<f64> {
    contain(Vec::new(), || {
        let window = stop_picks::fuel_window(here_mile, stops, marks);
        let mut out = window.to_vec();
        out.extend(stop_picks::fuel_order(window, end_mile, budget, rows));
        out
    })
}

/// Row indexes, best first.
pub fn flows_stop_rank(budget: f64, rows: &[f64]) -> Vec<f64> {
    contain(Vec::new(), || stop_picks::rank(budget, rows))
}

pub fn flows_stop_fuel_worth(name: &str) -> f64 {
    contain(0.0, || stop_picks::fuel_stop_worth(name))
}

pub fn flows_stop_usual_cost(tiers: &[f64], counts: &[f64]) -> f64 {
    contain(f64::NAN, || stop_picks::usual_cost_tier(tiers, counts))
}

pub fn flows_fuel_crossed(prev_mile: f64, cur_mile: f64, marks: &[f64], handled: &[f64]) -> i64 {
    contain(-1, || {
        fuel_points::crossed(prev_mile, cur_mile, marks, handled)
    })
}

pub fn flows_charge_should_ask(
    is_ev: bool,
    readable: bool,
    home_dwell_s: f64,
    asked: bool,
) -> bool {
    contain(false, || {
        charge_ask::should_ask(is_ev, readable, home_dwell_s, asked)
    })
}

pub fn flows_charge_dwell(arrived_home_at: f64, now: f64, at_home_now: bool) -> f64 {
    contain(0.0, || charge_ask::dwell(arrived_home_at, now, at_home_now))
}

pub fn flows_charge_level_after_yes(current: f64) -> f64 {
    contain(current, || charge_ask::level_after_yes(current))
}

pub fn flows_traffic_jam(
    expected_s: f64,
    typical_s: f64,
    route_m: f64,
    learned_delay_s: f64,
) -> Vec<f64> {
    contain(vec![f64::NAN, f64::NAN], || {
        traffic_ahead::jam(expected_s, typical_s, route_m, learned_delay_s)
    })
}

pub fn flows_traffic_clear_minutes(delays: &[f64]) -> f64 {
    contain(f64::NAN, || traffic_ahead::clear_minutes(delays))
}

pub fn flows_traffic_choose(
    through_s: f64,
    around_s: f64,
    around_legal: bool,
    clear_s: f64,
    to_jam_s: f64,
    min_save_s: f64,
) -> i64 {
    contain(0, || {
        traffic_ahead::choose(
            through_s,
            around_s,
            around_legal,
            clear_s,
            to_jam_s,
            min_save_s,
        )
    })
}

pub fn flows_traffic_typical_mph(typical_s: f64, route_m: f64) -> f64 {
    contain(f64::NAN, || traffic_ahead::typical_mph(typical_s, route_m))
}

pub fn flows_traffic_stretch_length(delay_s: f64, jam_mph: f64, typical_mph: f64) -> f64 {
    contain(f64::NAN, || {
        traffic_ahead::stretch_length_m(delay_s, jam_mph, typical_mph)
    })
}

pub fn flows_traffic_spoken_notice(jam_mph: f64, to_jam_min: f64) -> String {
    contain("-".to_string(), || {
        traffic_ahead::spoken_notice(jam_mph, to_jam_min)
    })
}

pub fn flows_rest_evaluate(inputs: &[f64]) -> Vec<f64> {
    contain(vec![0.0, 1.0, f64::NAN, f64::NAN, 0.0], || {
        rest_clock::evaluate(inputs)
    })
}

/// `rest_clock::miles_shown`. A panic answers NaN: the window shows minutes.
pub fn flows_rest_miles_shown(
    secs_to_due: f64,
    miles_to_due: f64,
    trip_meters: f64,
    trip_seconds: f64,
) -> f64 {
    contain(f64::NAN, || {
        rest_clock::miles_shown(secs_to_due, miles_to_due, trip_meters, trip_seconds)
    })
}

pub fn flows_spoken_expand(line: &str) -> String {
    contain(line.to_string(), || spoken_text::expand(line))
}

pub fn flows_pronounce_line(
    line: &str,
    table: &[u8],
    hand: &str,
    hand_lens: &[i64],
    hand_count: i64,
) -> Vec<f64> {
    contain(vec![0.0], || {
        let Some(lines) = count_of(hand_count).and_then(|c| split_texts(hand, hand_lens, c)) else {
            return vec![0.0];
        };
        pronounce::line_ranges(line, table, &lines)
    })
}

pub fn flows_pronounce_ipa(
    line: &str,
    table: &[u8],
    hand: &str,
    hand_lens: &[i64],
    hand_count: i64,
) -> String {
    contain("-".to_string(), || {
        let Some(lines) = count_of(hand_count).and_then(|c| split_texts(hand, hand_lens, c)) else {
            return "-".to_string();
        };
        pronounce::line_ipa(line, table, &lines)
    })
}

pub fn flows_pronounce_phone_ipa(code: i64) -> String {
    contain("-".to_string(), || {
        pronounce::phone_ipa(code).unwrap_or_else(|| "-".to_string())
    })
}

pub fn flows_pronounce_check(table: &[u8]) -> i64 {
    contain(0, || pronounce::check(table))
}

pub fn flows_voice_pick(
    names_joined: &str,
    name_lens: &[i64],
    langs_joined: &str,
    lang_lens: &[i64],
    quality: &[f64],
    count: i64,
    want: i64,
) -> i64 {
    contain(-1, || {
        let Some(c) = count_of(count) else { return -1 };
        let (Some(names), Some(langs)) = (
            split_texts(names_joined, name_lens, c),
            split_texts(langs_joined, lang_lens, c),
        ) else {
            return -1;
        };
        voice_rules::pick(&names, &langs, quality, want)
    })
}

pub fn flows_voice_slot_in_use(
    names_joined: &str,
    name_lens: &[i64],
    langs_joined: &str,
    lang_lens: &[i64],
    count: i64,
    want: i64,
) -> i64 {
    contain(-1, || {
        let Some(c) = count_of(count) else { return -1 };
        let (Some(names), Some(langs)) = (
            split_texts(names_joined, name_lens, c),
            split_texts(langs_joined, lang_lens, c),
        ) else {
            return -1;
        };
        voice_rules::slot_in_use(&names, &langs, want)
    })
}

pub fn flows_radio_follow_may(playing: i64, paused: bool, pinned: bool, monitoring: bool) -> bool {
    contain(false, || {
        voice_rules::radio_follow_may(playing, paused, pinned, monitoring)
    })
}

pub fn flows_wake_match(text: &str) -> i64 {
    contain(-1, || wake_phrase::wake_match(text))
}

pub fn flows_name_is_flows(token: &str) -> bool {
    contain(false, || wake_phrase::name_is_flows(token))
}

pub fn flows_wake_next(state: i64, event: i64) -> i64 {
    contain(wake_phrase::SUSPENDED, || wake_phrase::next(state, event))
}

pub fn flows_link_box_state(test: i64, edited_since_test: bool) -> i64 {
    contain(link_setup::GREY, || {
        link_setup::box_state(test, edited_since_test)
    })
}

pub fn flows_places_corridor(
    route: &[f64],
    n: i64,
    cand: &[f64],
    m: i64,
    max_off_mi: f64,
) -> Vec<f64> {
    // Fails to nothing found, never to unrelated places; NaN marks "none".
    contain(vec![f64::NAN], || match (count_of(n), count_of(m)) {
        (Some(n), Some(m)) => {
            let found = places_along::corridor(route, n, cand, m, max_off_mi);
            if found.is_empty() {
                vec![f64::NAN]
            } else {
                found
            }
        }
        _ => vec![f64::NAN],
    })
}

pub fn flows_rest_filter(
    names_joined: &str,
    name_lens: &[i64],
    tags_joined: &str,
    tag_lens: &[i64],
    count: i64,
) -> Vec<f64> {
    contain(vec![0.0, 4.0, 0.0], || {
        let Some(c) = count_of(count) else {
            return vec![0.0, 4.0, 0.0];
        };
        let (Some(names), Some(tags)) = (
            split_texts(names_joined, name_lens, c),
            split_texts(tags_joined, tag_lens, c),
        ) else {
            return vec![0.0, 4.0, 0.0];
        };
        rest_filter::filter(&names, &tags)
    })
}

pub fn flows_wiki_trim(text: &str, max: i64) -> String {
    contain("-".to_string(), || {
        wiki_text::trim(text, usize::try_from(max).unwrap_or(0))
    })
}

pub fn flows_wt_radio_pick(region: &str, regions_joined: &str, lens: &[i64], count: i64) -> i64 {
    contain(-1, || {
        let Some(regions) = count_of(count).and_then(|c| split_texts(regions_joined, lens, c))
        else {
            return -1;
        };
        walkthrough_radio::pick(region, &regions)
    })
}

pub fn flows_meal_windows(
    table: &[u8],
    eta_s: &[f64],
    lat: &[f64],
    lon: &[f64],
    device_off_s: &[f64],
    n: i64,
) -> Vec<f64> {
    contain(vec![0.0], || {
        let take = count_of(n)
            .unwrap_or(0)
            .min(eta_s.len())
            .min(lat.len())
            .min(lon.len())
            .min(device_off_s.len());
        meal_windows::windows_zoned(
            table,
            &eta_s[..take],
            &lat[..take],
            &lon[..take],
            &device_off_s[..take],
        )
    })
}

/// One walkthrough scene: `480 * 270` pixel words (0xAARRGGBB, row by row)
/// then the car's bottom row. `picks` is `[shape, colour, fuel, extras]`
/// (anything missing is unanswered); an unknown scene draws the cliff road.
/// A panic answers one zero word, which Swift treats as no picture.
pub fn flows_pixel_scene(scene: i64, seed: i64, picks: &[f64]) -> Vec<u32> {
    contain(vec![0], || {
        let scene = u32::try_from(scene).unwrap_or(0);
        let seed = u32::try_from(seed.rem_euclid(i64::from(u32::MAX))).unwrap_or(0);
        pixel_art::render(scene, seed, &pixel_art::Picks::from_slots(picks))
    })
}

/// One frame of a walkthrough scene's loop (5 s at 24 fps); same
/// layout and failure answer as `flows_pixel_scene`. `frame` wraps, so frame
/// `f` and `f + FRAMES` are the same picture.
pub fn flows_pixel_scene_frame(scene: i64, seed: i64, picks: &[f64], frame: i64) -> Vec<u32> {
    contain(vec![0], || {
        let scene = u32::try_from(scene).unwrap_or(0);
        let seed = u32::try_from(seed.rem_euclid(i64::from(u32::MAX))).unwrap_or(0);
        let frame = u32::try_from(frame.rem_euclid(i64::from(pixel_art::FRAMES))).unwrap_or(0);
        pixel_art::render_frame(scene, seed, &pixel_art::Picks::from_slots(picks), frame)
    })
}

/// Where a tutorial step's words and arrow go (see `tutorial::place`):
/// `[words x, words y, tail x, tail y, head x, head y, side]`, or nothing
/// when a size is not usable.
#[allow(clippy::too_many_arguments)]
pub fn flows_tutorial_place(
    stage_w: f64,
    stage_h: f64,
    x: f64,
    y: f64,
    w: f64,
    h: f64,
    words_w: f64,
    words_h: f64,
) -> Vec<f64> {
    contain(Vec::new(), || {
        tutorial::place([stage_w, stage_h], [x, y, w, h], [words_w, words_h])
    })
}

/// The usable rows of one set of the tutorial's table, five numbers each:
/// the row's line in the table (the heading is line 0) and its box as parts
/// of the picture (x, y, w, h). Swift reads the words from that line.
pub fn flows_tutorial_rows(table: &str, set: &str) -> Vec<f64> {
    contain(Vec::new(), || {
        let steps = tutorial::parse(table);
        let mut out = Vec::new();
        for i in tutorial::rows_of(&steps, set) {
            let s = &steps[i];
            out.push(s.line as f64);
            out.extend(s.boxed);
        }
        out
    })
}

pub fn flows_risk_seasonal_sigma(weekly: &[f64], week: i64) -> f64 {
    contain(0.0, || risk_spread::seasonal_sigma(weekly, week))
}

/// `risk_spread::year_sigma`; -1 when the table has no answer.
pub fn flows_risk_year_sigma(table: &[u8], zip: &str, family: &str, week: i64) -> f64 {
    contain(-1.0, || {
        risk_spread::year_sigma(table, zip, family, week).unwrap_or(-1.0)
    })
}

/// `risk_spread::stand_in_family`; "-" for none.
pub fn flows_risk_stand_in_family(kind_name: &str) -> String {
    contain("-".to_string(), || {
        let family = risk_spread::stand_in_family(kind_name);
        if family.is_empty() {
            "-".to_string()
        } else {
            family.to_string()
        }
    })
}

/// `lane_timing::kind_and_side` as `kind * 4 + side`. A panic answers no
/// reminder.
pub fn flows_lane_kind_side(instruction: &str, speed_mps: f64) -> i64 {
    contain(2, || {
        let [kind, side] = lane_timing::kind_and_side(instruction, speed_mps);
        kind * 4 + side
    })
}

pub fn flows_lane_side_from_lanes(recommended: &[i64], total: i64) -> i64 {
    contain(2, || lane_timing::side_from_lanes(recommended, total))
}

pub fn flows_lane_distances(kind: i64, speed_mps: f64, gap_m: f64, lanes: i64) -> Vec<f64> {
    contain(vec![0.0, 0.0], || {
        lane_timing::distances(kind, speed_mps, gap_m, lanes).to_vec()
    })
}

/// `lane_timing::mean_gap`. A panic answers 0: not known.
pub fn flows_lane_mean_gap(exits: i64, stretch_m: f64) -> f64 {
    contain(0.0, || lane_timing::mean_gap(exits, stretch_m))
}

pub fn flows_lane_phase(distance_m: f64, start_m: f64, in_lane_m: f64) -> i64 {
    contain(0, || lane_timing::phase(distance_m, start_m, in_lane_m))
}

/// `lane_timing::exits_ahead` over flat lat/lon pairs. A panic answers 0:
/// not known, so the default distances stand.
pub fn flows_lane_exits_ahead(route: &[f64], junctions: &[f64], within_m: f64) -> i64 {
    contain(0, || {
        lane_timing::exits_ahead(
            route,
            route.len() / 2,
            junctions,
            junctions.len() / 2,
            within_m,
        )
    })
}

/// `lane_timing::line`; `-` for none.
pub fn flows_lane_line(phase: i64, side: i64, kind: i64) -> String {
    contain("-".to_string(), || {
        let line = lane_timing::line(phase, side, kind);
        if line.is_empty() {
            "-".to_string()
        } else {
            line
        }
    })
}
