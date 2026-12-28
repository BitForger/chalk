// Draws the App Store screenshots, the README pictures and the logo lockups from the captures in Brand/Screens.
// Run from the repository root:
//     swift Brand/make-store-images.swift
// How to take new captures: AppStore/README.md. The words on the pictures are in `shots` below.
import AppKit

let cobalt = "#1B3BD1", lilac = "#C9B5FF", night = "#170F42", periwinkle = "#6F86FF", white = "#FFFFFF"

/// A picture for the App Store, in the order people see them.
struct Shot {
    let screen: String, title: String, background: String, text: String
}

let shots = [
    Shot(screen: "set", title: "One tap\nto log a set", background: cobalt, text: white),
    Shot(screen: "rest", title: "Rest you can read\nfrom the bench", background: lilac, text: night),
    Shot(screen: "home", title: "Your next workout,\nready to start", background: night, text: white),
    Shot(screen: "progress", title: "See which muscles\nyou’ve worked", background: periwinkle, text: night),
    Shot(screen: "exercise", title: "Watch your\nlifts go up", background: cobalt, text: white),
    Shot(screen: "month", title: "Every workout\non one calendar", background: lilac, text: night),
    Shot(screen: "plan", title: "No plan yet?\nBuild one here", background: night, text: white),
    Shot(screen: "history", title: "No account. Your\nhistory stays yours", background: periwinkle, text: night),
]

func color(_ hex: String) -> CGColor {
    let value = Int(hex.dropFirst(), radix: 16)!
    return CGColor(
        srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255,
        alpha: 1)
}

// MARK: Drawing. Every canvas counts from the top left corner.

func canvas(_ width: Double, _ height: Double, background: String?, _ draw: (CGContext) throws -> Void) rethrows -> CGImage {
    let context = CGContext(
        data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        // The App Store refuses pictures with an alpha channel.
        bitmapInfo: (background == nil ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    context.interpolationQuality = .high
    if let background {
        context.setFillColor(color(background))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    context.translateBy(x: 0, y: height)
    context.scaleBy(x: 1, y: -1)
    try draw(context)
    return context.makeImage()!
}

func image(_ file: String) throws -> CGImage {
    NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: file)))!.cgImage!
}

func draw(_ image: CGImage, in rect: CGRect, on context: CGContext) {
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

func save(_ image: CGImage, _ file: String) throws {
    let url = URL(fileURLWithPath: file)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

/// Familjen Grotesk Bold, without installing it.
let typeface: CTFontDescriptor = {
    let url = URL(fileURLWithPath: "Brand/Fonts/FamiljenGrotesk.ttf") as CFURL
    let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(url) as! [CTFontDescriptor])[0]
    let weight = 0x7767_6874 // "wght"
    return CTFontDescriptorCreateCopyWithVariation(descriptor, weight as CFNumber, 700)
}()

/// Draws lines of text from `top` down and returns where they end. Shrinks them all until the longest fits.
@discardableResult
func draw(
    _ text: String, size: Double, color textColor: String, x: Double, top: Double, width: Double, isCentered: Bool,
    on context: CGContext
) -> Double {
    func lines(_ size: Double) -> [CTLine] {
        text.split(separator: "\n").map {
            CTLineCreateWithAttributedString(NSAttributedString(string: String($0), attributes: [
                .font: CTFontCreateWithFontDescriptor(typeface, size, nil), .kern: size * -0.035,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(textColor),
            ]))
        }
    }
    func length(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }
    let size = min(size, size * width / lines(size).map(length).max()!)
    var baseline = top + size * 0.8
    for line in lines(size) {
        context.saveGState()
        context.translateBy(x: isCentered ? x + (width - length(line)) / 2 : x, y: baseline)
        context.scaleBy(x: 1, y: -1)
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
        baseline += size * 1.02
    }
    return baseline - size * 1.02 + size * 0.22
}

enum Device: String {
    case iphone, ipad

    /// In points, on the device the captures come from.
    var screenWidth: Double { self == .iphone ? 440 : 1032 }
    var cornerRadius: Double { self == .iphone ? 62 : 30 }
    var bezel: Double { self == .iphone ? 11 : 24 }
}

/// A flat drawing of the device around a capture. `rect` is the outside of the device; its height follows the width.
func draw(_ device: Device, showing screen: String, x: Double, y: Double, width: Double, bezel: String, on context: CGContext) throws {
    let capture = try image("Brand/Screens/\(device.rawValue)/\(screen).png")
    let unit = width / (device.screenWidth + 2 * device.bezel)
    let inner = CGRect(
        x: x + device.bezel * unit, y: y + device.bezel * unit, width: device.screenWidth * unit,
        height: device.screenWidth * unit * Double(capture.height) / Double(capture.width))
    let outer = inner.insetBy(dx: -device.bezel * unit, dy: -device.bezel * unit)
    let radius = device.cornerRadius * unit, outerRadius = radius + device.bezel * unit
    context.setFillColor(color(bezel))
    context.addPath(CGPath(roundedRect: outer, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil))
    context.fillPath()
    context.saveGState()
    context.addPath(CGPath(roundedRect: inner, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    draw(capture, in: inner, on: context)
    if device == .iphone {
        // Captures leave out the Dynamic Island.
        let island = CGRect(x: inner.midX - 47.5 * unit, y: inner.minY + 14 * unit, width: 95 * unit, height: 37 * unit)
        context.setFillColor(color("#000000"))
        context.addPath(CGPath(roundedRect: island, cornerWidth: island.height / 2, cornerHeight: island.height / 2, transform: nil))
        context.fillPath()
    }
    context.restoreGState()
}

func height(of device: Device, width: Double) throws -> Double {
    let capture = try image("Brand/Screens/\(device.rawValue)/home.png")
    let unit = width / (device.screenWidth + 2 * device.bezel)
    return device.screenWidth * unit * Double(capture.height) / Double(capture.width) + 2 * device.bezel * unit
}

/// The bezel is darker than the background, except on Night, where it would disappear.
func bezel(on background: String) -> String { background == night ? "#43378C" : "#0B0724" }

// MARK: App Store

func storePicture(_ shot: Shot, device: Device, width: Double, height canvasHeight: Double) throws -> CGImage {
    try canvas(width, canvasHeight, background: shot.background) { context in
        let isPhone = device == .iphone
        let margin = canvasHeight * 0.038
        let end = draw(
            shot.title, size: width * (isPhone ? 0.112 : 0.078), color: shot.text, x: width * 0.07,
            top: canvasHeight * (isPhone ? 0.045 : 0.04), width: width * 0.86, isCentered: true, on: context)
        let top = max(end + margin, canvasHeight * (isPhone ? 0.19 : 0.195))
        let space = canvasHeight - margin - top
        let deviceWidth = 1000 * space / (try height(of: device, width: 1000))
        try draw(
            device, showing: shot.screen, x: (width - deviceWidth) / 2, y: top, width: deviceWidth,
            bezel: bezel(on: shot.background), on: context)
    }
}

for (folder, device, width, height) in [
    ("iphone-6.9", Device.iphone, 1320.0, 2868.0), ("iphone-6.3", .iphone, 1206, 2622), ("ipad-13", .ipad, 2064, 2752),
] {
    // On iPad the calendar leaves half the screen empty.
    let shown = device == .ipad ? shots.filter { $0.screen != "month" } : shots
    for (index, shot) in shown.enumerated() {
        try save(
            storePicture(shot, device: device, width: width, height: height),
            "AppStore/\(folder)/\(index + 1)-\(shot.screen).png")
    }
}
for (index, screen) in ["set", "rest", "list"].enumerated() {
    let capture = try image("Brand/Screens/watch/\(screen).png")
    try save(
        canvas(Double(capture.width), Double(capture.height), background: "#000000") {
            draw(capture, in: CGRect(x: 0, y: 0, width: capture.width, height: capture.height), on: $0)
        }, "AppStore/watch-46mm/\(index + 1)-\(screen).png")
}

// MARK: App Store header and search results (iOS 27)

typealias Joints = [String: CGPoint]

/// The squat from the app at 0, 25, 50, 75 and 100% of the way down, as the figure tests record it.
let squat: [Joints] = try {
    let file = "Packages/ChalkCore/Tests/ChalkCoreTests/Resources/figure-positions.json"
    let all = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: [[String: Any]]]
    return all["Barbell_Squat"]!.map { pose in
        pose.compactMapValues { ($0 as? [Double]).map { CGPoint(x: $0[0], y: $0[1]) } }
    }
}()

/// Draws a squat like `FigureCanvas` does in the app. `x` is the heel, `floor` the ground, `unit` the pixels in one
/// unit of the figure, which is about 100 tall when standing.
func drawSquat(_ pose: Joints, x: Double, floor: Double, unit: Double, body: String, plate: String, on context: CGContext) {
    func at(_ joint: String) -> CGPoint { pose[joint]! }
    func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
    }
    func stroke(_ points: [CGPoint], width: Double) {
        context.setLineWidth(width)
        context.addLines(between: points)
        context.strokePath()
    }
    context.saveGState()
    context.translateBy(x: x, y: floor)
    context.scaleBy(x: unit, y: -unit)
    // A layer of its own, so that the gaps show what is behind the figure.
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(3)
    context.setStrokeColor(color(plate))
    context.strokeEllipse(in: circle(at("hand"), 11.5))
    context.setStrokeColor(color(body))
    let head = at("head"), neck = at("neck")
    let part = 1 - 6 / hypot(head.x - neck.x, head.y - neck.y)
    stroke(
        [at("hip"), at("waist"), neck, CGPoint(x: neck.x + (head.x - neck.x) * part, y: neck.y + (head.y - neck.y) * part)],
        width: 3)
    context.setBlendMode(.destinationOut)
    context.fillEllipse(in: circle(head, 6))
    context.setBlendMode(.normal)
    context.strokeEllipse(in: circle(head, 6))
    stroke([at("hip"), at("knee"), at("foot"), at("toe")], width: 3)
    let shoulder = at("shoulder"), elbow = at("elbow")
    context.setBlendMode(.destinationOut)
    stroke(
        [CGPoint(x: shoulder.x + (elbow.x - shoulder.x) * 0.25, y: shoulder.y + (elbow.y - shoulder.y) * 0.25), elbow, at("hand")],
        width: 5.6)
    context.setBlendMode(.normal)
    stroke([shoulder, elbow, at("hand")], width: 3)
    context.endTransparencyLayer()
    context.restoreGState()
}

func drawFloor(at y: Double, width: Double, unit: Double, color floorColor: String, on context: CGContext) {
    context.setFillColor(color(floorColor))
    context.fill(CGRect(x: 0, y: y, width: width, height: 1.1 * unit))
}

/// One squat, down in the middle and up again towards both sides. The figure in the middle is inside Apple's safe area.
func squatRow(width: Double, height: Double, floor: Double, unit: Double) -> CGImage {
    canvas(width, height, background: cobalt) { context in
        drawFloor(at: floor, width: width, unit: unit, color: "#4A64E0", on: context)
        let spacing = 68 * unit, count = Int((width / 2 / spacing).rounded(.up))
        for step in -count...count where step != 0 {
            let phase = abs(step) % 4
            drawSquat(
                squat[[4, 2, 0, 2][phase]], x: width / 2 + Double(step) * spacing, floor: floor, unit: unit,
                body: "#4A64E0", plate: "#4A64E0", on: context)
        }
        // The bottom of a squat reaches from the hips, 17 behind the heel, to the toes, 10 in front of it.
        drawSquat(squat[4], x: width / 2 + 3 * unit, floor: floor, unit: unit, body: white, plate: lilac, on: context)
    }
}

/// The figure and the controls of a set, cut from the capture, with a headline. All of it inside Apple's safe area.
func searchPicture() throws -> CGImage {
    let safe = CGRect(x: 836, y: 765, width: 2168, height: 1030)
    return try canvas(3840, 2560, background: lilac) { context in
        draw(
            "One tap to log a set", size: 220, color: night, x: safe.minX, top: safe.minY, width: safe.width,
            isCentered: true, on: context)
        let unit = 9.6, floor = safe.maxY - 1.1 * unit
        drawFloor(at: floor, width: 3840, unit: unit, color: "#A18CDD", on: context)
        drawSquat(squat[4], x: safe.minX + 410, floor: floor, unit: unit, body: night, plate: cobalt, on: context)

        // In points on the captured phone: the sets, the weight, the reps and the button.
        let part = CGRect(x: 0, y: 618, width: 440, height: 250)
        let capture = try image("Brand/Screens/iphone/set.png").cropping(to: part.applying(.init(scaleX: 3, y: 3)))!
        let width = 1280.0, height = width * part.height / part.width, padding = 36.0
        let card = CGRect(
            x: safe.maxX - width, y: safe.maxY - height - padding, width: width, height: height + padding)
        context.setFillColor(color(white))
        let shape = CGPath(roundedRect: card, cornerWidth: 90, cornerHeight: 90, transform: nil)
        context.addPath(shape)
        context.fillPath()
        context.addPath(shape)
        context.clip()
        draw(capture, in: CGRect(x: card.minX, y: card.minY + padding, width: width, height: height), on: context)
    }
}

try save(squatRow(width: 3840, height: 1646, floor: 1140, unit: 8.6), "AppStore/header-and-search/header.png")
try save(searchPicture(), "AppStore/header-and-search/search-results.png")
try save(squatRow(width: 5244, height: 2950, floor: 1612, unit: 8.6), "AppStore/header-and-search/universal.png")

// MARK: Logo lockups

func text(of file: String) throws -> String { try String(contentsOfFile: file, encoding: .utf8) }

/// The mark and the wordmark side by side: the wordmark is half as tall as the mark, and they share a center line.
func lockup(mark: String, wordmark textColor: String) throws -> String {
    func inside(_ svg: String) -> String {
        String(svg[svg.index(after: svg.firstIndex(of: ">")!)..<svg.range(of: "</svg>")!.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let word = inside(try text(of: "Brand/wordmark-large.svg")).replacingOccurrences(of: night, with: textColor)
    let shape = inside(try text(of: "Brand/mark-on-\(mark).svg"))
    // The ring spans 13.689 to 86.311 across and 8.072 to 91.928 down, corners included.
    let scale = 41.9 / 135.83
    return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 270 100">
          \(shape)
          <g transform="translate(106 \(String(format: "%.3f", 50 - 41.9 / 2))) scale(\(String(format: "%.5f", scale)))">\(word)</g>
        </svg>

        """
}

let lockups = [("cobalt", white), ("white", night), ("night", white)]
for (mark, textColor) in lockups {
    try lockup(mark: mark, wordmark: textColor)
        .write(toFile: "Brand/lockup-on-\(mark).svg", atomically: true, encoding: .utf8)
}

func drawSVG(_ file: String, in rect: CGRect, on context: CGContext) {
    let picture = NSImage(contentsOfFile: file)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    picture.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

// MARK: GitHub

/// The name and the promise on the left, phones rising from the bottom on the right.
/// `x`, `y` and `phone`, the width of a phone, are for a banner 1280 wide.
func banner(
    width: Double, height: Double, phone: Double, screens: [(name: String, x: Double, y: Double)]
) throws -> CGImage {
    try canvas(width, height, background: cobalt) { context in
        let unit = width / 1280, left = 72 * unit
        let block = 270 * unit, top = (height - block) / 2
        drawSVG("Brand/lockup-on-cobalt.svg", in: CGRect(x: left - 12 * unit, y: top, width: 324 * unit, height: 120 * unit), on: context)
        draw(
            "A free workout tracker\nfor your first set\nor your thousandth.", size: 46 * unit, color: white, x: left,
            top: top + 136 * unit, width: 500 * unit, isCentered: false, on: context)
        for screen in screens {
            try draw(
                .iphone, showing: screen.name, x: screen.x * unit, y: screen.y * unit, width: phone * unit,
                bezel: bezel(on: cobalt), on: context)
        }
    }
}

try save(banner(
    width: 2560, height: 960, phone: 208, screens: [("home", 572, 140), ("set", 796, 72), ("rest", 1020, 140)]), "docs/images/banner.png")
// GitHub asks for 1280 × 640 and less than 1 MB.
try save(banner(
    width: 1280, height: 640, phone: 272, screens: [("rest", 924, 170), ("set", 624, 90)]), "docs/images/social-preview.png")
for screen in ["set", "rest", "progress", "month"] {
    let width = 560.0
    try save(
        canvas(width, height(of: .iphone, width: width).rounded(), background: nil) {
            try draw(.iphone, showing: screen, x: 0, y: 0, width: width, bezel: "#0B0724", on: $0)
        }, "docs/images/\(screen).png")
}
