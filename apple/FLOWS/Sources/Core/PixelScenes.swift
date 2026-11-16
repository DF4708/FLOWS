// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

import FlowsBridge
import Foundation

/// The walkthrough's scenes, drawn by Rust (`flows_core::pixel_art`): one
/// picture per call, one real pixel per pixel.
enum PixelScenes {
    /// The picture size.
    static let width = 480
    static let height = 270

    /// Scene numbers, as Rust numbers them.
    enum Scene: Int64 {
        case cliffRoad = 0
        case beach
        case garage
        case cottage
    }

    /// The garage's picks. `shape` follows `VehicleShape` order (car, SUV,
    /// pickup, van, box, semi, motorcycle, bus); `colour` is 0xRRGGBB;
    /// `fuel` is 0 gas, 1 diesel, 2 electric; nil means not picked yet.
    struct Picks: Equatable, Sendable {
        var shape: Int? = nil
        var colour: Int? = nil
        var fuel: Int? = nil
        /// Bit 0 roof rack, bit 1 tow hitch, bit 2 tyre sensor.
        var extras: Int = 0

        static let roofRack = 1
        static let towHitch = 2
        static let tireSensor = 4
    }

    struct Picture: Sendable {
        /// `width * height` words, 0xAARRGGBB with alpha 255, row by row from
        /// the top left. In memory these are BGRA bytes (little-endian), so
        /// a `CGImage` with `.premultipliedFirst | .byteOrder32Little` reads
        /// them as they are.
        let pixels: [UInt32]
        /// The row of the car's lowest tyre pixel (0 when the scene has no
        /// car).
        let carBottomRow: Int
    }

    /// Frames in one loop: 5 seconds at 24 frames a second (Rust's FRAMES).
    static let loopFrames = 120

    /// One scene, or nil when Rust gave no picture. `frame` is a spot in the
    /// loop (0 is the still picture); it wraps.
    static func render(_ scene: Scene, seed: Int, picks: Picks = Picks(), frame: Int = 0) -> Picture? {
        let slots: [Double] = [
            Double(picks.shape ?? -1), Double(picks.colour ?? -1), Double(picks.fuel ?? -1),
            Double(picks.extras),
        ]
        let reply = Array(slots.lent { flows_pixel_scene_frame(scene.rawValue, Int64(seed), $0, Int64(frame)) })
        guard reply.count == width * height + 1 else { return nil }
        return Picture(pixels: Array(reply.dropLast()), carBottomRow: Int(reply[reply.count - 1]))
    }

    /// The picked vehicle alone on a see-through ground, facing right, for
    /// the painted garage. The 18 wheeler is its cab alone.
    struct VehicleLayer: Sendable {
        /// `width * height` words, 0xAARRGGBB with the colour already
        /// multiplied by the cover (0 is see-through).
        let pixels: [UInt32]
        /// The vehicle's left and right columns and its top row.
        let left: Int
        let right: Int
        let top: Int
        /// The row the tyres stand on.
        let tyreRow: Int
        /// The front wheel's middle column and radius, and the rear wheel's
        /// middle column.
        let frontWheel: Int
        let wheelRadius: Int
        let rearWheel: Int
    }

    /// Rust's scene number for the vehicle layer, and the words after its picture.
    private static let vehicleLayerScene: Int64 = 4
    private static let layerFacts = 8

    static func vehicleLayer(seed: Int, picks: Picks) -> VehicleLayer? {
        let slots: [Double] = [
            Double(picks.shape ?? -1), Double(picks.colour ?? -1), Double(picks.fuel ?? -1),
            Double(picks.extras),
        ]
        let reply = Array(slots.lent { flows_pixel_scene_frame(vehicleLayerScene, Int64(seed), $0, 0) })
        let count = width * height
        guard reply.count == count + layerFacts, reply[count + 7] == 1 else { return nil }
        let fact = { (i: Int) in Int(reply[count + i]) }
        guard fact(1) > fact(0), fact(3) > fact(2) else { return nil }
        return VehicleLayer(
            pixels: Array(reply.prefix(count)), left: fact(0), right: fact(1), top: fact(2),
            tyreRow: fact(3), frontWheel: fact(4), wheelRadius: fact(5), rearWheel: fact(6))
    }
}
