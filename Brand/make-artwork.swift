// Draws the app icons and the mark's SVG files. Run from the repository root:
//     swift Brand/make-artwork.swift
// The geometry matches `ChalkMark` in Chalk/Shared/ChalkMark.swift. Change both together.
import AppKit

let cobalt = "#1B3BD1", lilac = "#C9B5FF", night = "#170F42", periwinkle = "#6F86FF", white = "#FFFFFF"

/// A pointy-top hexagon around (50, 50), starting at the upper right corner.
func hexagon(_ radius: Double) -> [CGPoint] {
    [30.0, 90, 150, 210, 270, 330].map {
        CGPoint(x: 50 + radius * cos($0 * .pi / 180), y: 50 - radius * sin($0 * .pi / 180))
    }
}

let ringRadius = 35.0, ringWidth = 12.0, slot = 8.5, centerRadius = 16.5
let right = 50 + ringRadius * cos(.pi / 6)
let ring = [CGPoint(x: right, y: 50 - slot)] + hexagon(ringRadius) + [CGPoint(x: right, y: 50 + slot)]
let center = hexagon(centerRadius)

func color(_ hex: String) -> CGColor {
    let value = Int(hex.dropFirst(), radix: 16)!
    return CGColor(
        srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255,
        alpha: 1)
}

/// `scale` is the size of the mark's 100-unit box relative to the icon.
func png(_ file: String, background: String?, ring ringColor: String, center centerColor: String, scale: Double) throws {
    let size = 1024
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (background == nil ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    if let background {
        context.setFillColor(color(background))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    }
    let unit = Double(size) / 100 * scale
    context.translateBy(x: Double(size) / 2, y: Double(size) / 2)
    context.scaleBy(x: unit, y: -unit)
    context.translateBy(x: -50, y: -50)
    context.setLineWidth(ringWidth)
    context.setLineJoin(.miter)
    context.setStrokeColor(color(ringColor))
    context.addLines(between: ring)
    context.strokePath()
    context.setFillColor(color(centerColor))
    context.addLines(between: center)
    context.fillPath()
    let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: file))
}

func svg(_ file: String, ring ringColor: String, center centerColor: String) throws {
    func points(_ points: [CGPoint]) -> String {
        points.map { String(format: "%.3f,%.3f", $0.x, $0.y) }.joined(separator: " ")
    }
    try """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
          <polyline points="\(points(ring))" fill="none" stroke="\(ringColor)" stroke-width="12" stroke-miterlimit="10"/>
          <polygon points="\(points(center))" fill="\(centerColor)"/>
        </svg>

        """.write(toFile: file, atomically: true, encoding: .utf8)
}

let phone = "Chalk/Assets.xcassets/AppIcon.appiconset/"
try png(phone + "light.png", background: cobalt, ring: white, center: lilac, scale: 0.94)
try png(phone + "dark.png", background: night, ring: periwinkle, center: lilac, scale: 0.94)
// The system colors this one. It uses only the brightness.
try png(phone + "tinted.png", background: nil, ring: white, center: "#A6A6A6", scale: 0.94)

/// The icons to choose from in Settings. `AppIcon` in Chalk/Features/Settings has the light colors too.
typealias Look = (background: String, ring: String, center: String)
let alternates: [(name: String, light: Look, dark: Look)] = [
    ("Pink", ("#E0408A", white, "#FFDCEA"), ("#33091F", "#FF6FAE", "#FFDCEA")),
    ("Purple", ("#5B2FD0", white, lilac), ("#1E0B4B", "#A98BFF", white)),
    ("White", (white, cobalt, "#8B5CF6"), ("#101014", white, "#8B5CF6")),
    ("Night", (night, periwinkle, lilac), (night, periwinkle, lilac)),
]
for icon in alternates {
    let folder = "Chalk/Assets.xcassets/AppIcon-\(icon.name).appiconset/"
    for (file, look) in [("light.png", icon.light), ("dark.png", icon.dark)] {
        try png(folder + file, background: look.background, ring: look.ring, center: look.center, scale: 0.94)
    }
    try png(folder + "tinted.png", background: nil, ring: white, center: "#A6A6A6", scale: 0.94)
}

// The watch cuts the icon to a circle, so the mark is smaller.
try png("ChalkWatch/Assets.xcassets/AppIcon.appiconset/watch.png", background: cobalt, ring: white, center: lilac, scale: 0.8)

try svg("Brand/mark-on-cobalt.svg", ring: white, center: lilac)
try svg("Brand/mark-on-white.svg", ring: cobalt, center: "#8B5CF6")
try svg("Brand/mark-on-night.svg", ring: periwinkle, center: lilac)
try svg("Brand/mark-one-color.svg", ring: "#000000", center: "#000000")
