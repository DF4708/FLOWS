// -----------------------------------------------------------------------------
// Copyright (c) 2026 David B. Foster. All rights reserved.
// Contact: wizeman555@gmail.com
// Unauthorized copying, distribution, modification, or use of this file, in
// whole or in part, is strictly prohibited without the express written
// permission of the copyright holder.
// -----------------------------------------------------------------------------

// Cuts a walkthrough picture out of its flat pink (#FF00FF) ground and saves
// it as a PNG with a see-through ground. `scripts/build_walkthrough_art.sh`
// runs it for every picture and packs the results as WebP.
//
//   swift cut_walkthrough_art.swift <in> <out.png> [options]
//     --probe x,y        print the colour at a spot and stop
//     --nokey            keep every pixel (a background with no pink)
//     --lo N --hi N      pinkness where the cut starts and ends (60, 150)
//     --crop x,y,w,h     keep only this part of the picture (before the cut)
//     --cells N          split into parts at empty columns at least N wide;
//                        writes <out>-1.png, <out>-2.png, ...
//     --width N          scale the result to N pixels wide
//     --scale F          or scale it by F (0.5 is half size)
//     --pad N            see-through border kept round the cut (2)

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Options {
    var input = ""
    var output = ""
    var probe: (Int, Int)?
    var key = true
    var lo = 60.0
    var hi = 150.0
    var crop: CGRect?
    var cells: Int?
    var width: Int?
    var scale: Double?
    var pad = 2
}

func fail(_ words: String) -> Never {
    FileHandle.standardError.write(Data((words + "\n").utf8))
    exit(1)
}

func readOptions() -> Options {
    var o = Options()
    var rest = Array(CommandLine.arguments.dropFirst())
    var plain: [String] = []
    while !rest.isEmpty {
        let a = rest.removeFirst()
        func next() -> String {
            guard !rest.isEmpty else { fail("\(a) needs a value") }
            return rest.removeFirst()
        }
        func numbers(_ s: String) -> [Int] { s.split(separator: ",").compactMap { Int($0) } }
        switch a {
        case "--probe":
            let n = numbers(next())
            guard n.count == 2 else { fail("--probe x,y") }
            o.probe = (n[0], n[1])
        case "--nokey": o.key = false
        case "--lo": o.lo = Double(next()) ?? o.lo
        case "--hi": o.hi = Double(next()) ?? o.hi
        case "--crop":
            let n = numbers(next())
            guard n.count == 4 else { fail("--crop x,y,w,h") }
            o.crop = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
        case "--cells": o.cells = Int(next())
        case "--width": o.width = Int(next())
        case "--scale": o.scale = Double(next())
        case "--pad": o.pad = Int(next()) ?? o.pad
        default: plain.append(a)
        }
    }
    guard plain.count >= 1 else { fail("usage: cut_walkthrough_art.swift <in> <out.png> [options]") }
    o.input = plain[0]
    o.output = plain.count > 1 ? plain[1] : ""
    return o
}

/// A picture as plain bytes: red, green, blue, alpha (not multiplied).
struct Bitmap {
    var wide: Int
    var tall: Int
    var bytes: [UInt8]

    func at(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let i = (y * wide + x) * 4
        return (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3])
    }
}

func load(_ path: String, crop: CGRect?) -> Bitmap {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        var image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fail("cannot read \(path)") }
    if let crop, let part = image.cropping(to: crop) { image = part }
    let (w, h) = (image.width, image.height)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    bytes.withUnsafeMutableBytes { raw in
        let ctx = CGContext(
            data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    for i in stride(from: 3, to: bytes.count, by: 4) { bytes[i] = 255 }
    return Bitmap(wide: w, tall: h, bytes: bytes)
}

/// How pink a pixel is: 0 for none, 255 for the pure cut-out colour.
func pinkness(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
    Double(min(r, b)) - Double(g)
}

/// Makes the pink see-through. A pixel partly pink (an edge) keeps part of
/// its cover, and the pink is taken back out of its colour.
func cut(_ p: inout Bitmap, lo: Double, hi: Double) {
    for i in stride(from: 0, to: p.bytes.count, by: 4) {
        let (r, g, b) = (p.bytes[i], p.bytes[i + 1], p.bytes[i + 2])
        let m = pinkness(r, g, b)
        guard m > lo else { continue }
        let t = min(1, (m - lo) / (hi - lo))
        let cover = 1 - t * t * (3 - 2 * t)
        // Under a quarter cover the colour left is mostly noise, and solving
        // for it gives stray bright dots: drop the pixel.
        if cover < 0.25 {
            p.bytes[i] = 0
            p.bytes[i + 1] = 0
            p.bytes[i + 2] = 0
            p.bytes[i + 3] = 0
            continue
        }
        // colour = cover * own + (1 - cover) * pink; solve for own.
        func own(_ c: UInt8, _ pink: Double) -> UInt8 {
            UInt8(max(0, min(255, (Double(c) - (1 - cover) * pink) / cover)))
        }
        p.bytes[i] = own(r, 255)
        p.bytes[i + 1] = own(g, 0)
        p.bytes[i + 2] = own(b, 255)
        p.bytes[i + 3] = UInt8(cover * 255)
    }
}

/// The smallest box round everything that shows, in the column range given.
func box(_ p: Bitmap, columns: Range<Int>) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
    var (x0, y0, x1, y1) = (Int.max, Int.max, -1, -1)
    for y in 0..<p.tall {
        for x in columns where p.bytes[(y * p.wide + x) * 4 + 3] > 24 {
            x0 = min(x0, x)
            x1 = max(x1, x)
            y0 = min(y0, y)
            y1 = max(y1, y)
        }
    }
    return x1 < 0 ? nil : (x0, y0, x1, y1)
}

/// Runs of columns with something in them, split at gaps at least `gap` wide.
func runs(_ p: Bitmap, gap: Int) -> [Range<Int>] {
    var filled = [Bool](repeating: false, count: p.wide)
    for x in 0..<p.wide {
        var n = 0
        for y in 0..<p.tall where p.bytes[(y * p.wide + x) * 4 + 3] > 24 { n += 1 }
        filled[x] = n >= 2
    }
    var out: [Range<Int>] = []
    var start: Int?
    var empty = 0
    for x in 0..<p.wide {
        if filled[x] {
            if start == nil { start = x }
            empty = 0
        } else if let s = start {
            empty += 1
            if empty >= gap {
                out.append(s..<(x - empty + 1))
                start = nil
            }
        }
    }
    if let s = start { out.append(s..<p.wide) }
    return out
}

func save(_ p: Bitmap, part: (x0: Int, y0: Int, x1: Int, y1: Int), pad: Int, width: Int?, scale: Double? = nil, to path: String) {
    let x0 = max(0, part.x0 - pad)
    let y0 = max(0, part.y0 - pad)
    let x1 = min(p.wide - 1, part.x1 + pad)
    let y1 = min(p.tall - 1, part.y1 + pad)
    let (w, h) = (x1 - x0 + 1, y1 - y0 + 1)
    // Multiply the colour by the cover, which is what the image wants.
    var out = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
        for x in 0..<w {
            let s = ((y + y0) * p.wide + x + x0) * 4
            let d = (y * w + x) * 4
            let a = Int(p.bytes[s + 3])
            out[d] = UInt8(Int(p.bytes[s]) * a / 255)
            out[d + 1] = UInt8(Int(p.bytes[s + 1]) * a / 255)
            out[d + 2] = UInt8(Int(p.bytes[s + 2]) * a / 255)
            out[d + 3] = UInt8(a)
        }
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let provider = CGDataProvider(data: Data(out) as CFData),
        var image = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { fail("cannot build the picture") }
    let width = width ?? scale.map { max(1, Int((Double(w) * $0).rounded())) }
    if let width, width != w {
        let tall = max(1, Int((Double(h) * Double(width) / Double(w)).rounded()))
        guard
            let ctx = CGContext(
                data: nil, width: width, height: tall, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: info)
        else { fail("cannot scale the picture") }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: tall))
        guard let scaled = ctx.makeImage() else { fail("cannot scale the picture") }
        image = scaled
    }
    guard
        let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("cannot write \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fail("cannot write \(path)") }
    print("\(path) box=\(x0),\(y0),\(w),\(h) saved=\(image.width)x\(image.height)")
}

let options = readOptions()
var picture = load(options.input, crop: options.crop)
if let (x, y) = options.probe {
    let c = picture.at(x, y)
    print("\(x),\(y): r=\(c.r) g=\(c.g) b=\(c.b) pink=\(Int(pinkness(c.r, c.g, c.b)))")
    exit(0)
}
guard !options.output.isEmpty else { fail("no output path") }
if options.key { cut(&picture, lo: options.lo, hi: options.hi) }
let stem = options.output.hasSuffix(".png") ? String(options.output.dropLast(4)) : options.output
if let gap = options.cells {
    for (n, columns) in runs(picture, gap: gap).enumerated() {
        guard let part = box(picture, columns: columns) else { continue }
        save(picture, part: part, pad: options.pad, width: options.width, scale: options.scale, to: "\(stem)-\(n + 1).png")
    }
} else {
    let whole = (x0: 0, y0: 0, x1: picture.wide - 1, y1: picture.tall - 1)
    let part = options.key ? (box(picture, columns: 0..<picture.wide) ?? whole) : whole
    save(picture, part: part, pad: options.key ? options.pad : 0, width: options.width, scale: options.scale, to: "\(stem).png")
}
