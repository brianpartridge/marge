import AppKit

// Renders the Marge app icon in one of several styles, or a labeled sheet of all of them.
// Usage: swift Scripts/make-icon.swift <output.png> [size] [style|sheet|marksheet|stripesheet]
// The shipped icon is stripes:scalloped. Styles: fork (default here), highsplit, merge, lane, mark, dark,
// mark:<beads|chain|necklace|rough|lavender|dark>, stripes:<flat|scalloped|eyes|solidbeads|dresscurve|outlined>.
// Sheets: sheet, marksheet, stripesheet.

enum Style: String, CaseIterable {
    case fork
    case highsplit
    case merge
    case lane
    case mark
    case dark

    var caption: String {
        switch self {
        case .fork: "A · Fork (current)"
        case .highsplit: "B · High split"
        case .merge: "C · Merge"
        case .lane: "D · Branch lane"
        case .mark: "E · Mark only"
        case .dark: "F · Dark plate"
        }
    }
}

let ink = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.14, alpha: 1)
let blue = NSColor(srgbRed: 0.20, green: 0.34, blue: 0.86, alpha: 1)
let blueBright = NSColor(srgbRed: 0.30, green: 0.46, blue: 0.98, alpha: 1)
let yellow = NSColor(srgbRed: 0.98, green: 0.83, blue: 0.14, alpha: 1)
let red = NSColor(srgbRed: 0.88, green: 0.26, blue: 0.18, alpha: 1)

func stroke(_ path: NSBezierPath, width: CGFloat, color: NSColor) {
    color.setStroke()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
}

func circle(at center: NSPoint, radius: CGFloat, fill: NSColor, outline: NSColor? = nil, width: CGFloat = 10) {
    let rect = NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    let path = NSBezierPath(ovalIn: rect)
    fill.setFill()
    path.fill()
    if let outline {
        stroke(path, width: width, color: outline)
    }
}

/// Evenly spaced points along a path.
func points(on path: NSBezierPath, count: Int) -> [NSPoint] {
    let flat = path.flattened
    var pts: [NSPoint] = []
    for index in 0..<flat.elementCount {
        var buffer = [NSPoint](repeating: .zero, count: 3)
        _ = flat.element(at: index, associatedPoints: &buffer)
        pts.append(buffer[0])
    }
    guard pts.count > 1 else { return [] }
    var lengths: [CGFloat] = [0]
    for index in 1..<pts.count {
        lengths.append(lengths[index - 1] + hypot(pts[index].x - pts[index - 1].x, pts[index].y - pts[index - 1].y))
    }
    let total = lengths.last!
    return (0..<count).map { step in
        let target = total * CGFloat(step) / CGFloat(max(count - 1, 1))
        let idx = lengths.firstIndex { $0 >= target } ?? pts.count - 1
        return pts[idx]
    }
}

func curve(from start: NSPoint, to end: NSPoint, via c1: NSPoint, _ c2: NSPoint) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: start)
    path.curve(to: end, controlPoint1: c1, controlPoint2: c2)
    return path
}

func line(from start: NSPoint, to end: NSPoint) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: start)
    path.line(to: end)
    return path
}

/// One piece of hair: a thick stroke, with scallops offset to one side when `side` is not zero.
struct Strand {
    let path: NSBezierPath
    let side: CGFloat
    var scallops = 7
    /// 1 is the full hairdo width. Smaller values draw a thinner strand.
    var thickness: CGFloat = 1
    /// 1 is the normal bump size. Larger values make rougher hair.
    var bumpScale: CGFloat = 1
    /// Alternate bump sizes so the edge looks less regular.
    var ragged = false
}

/// Draws strands in two passes so the ink outline surrounds the whole hairdo.
func drawHair(_ strands: [Strand], color: NSColor) {
    for pass in 0..<2 {
        let outline = pass == 0
        let fill = outline ? ink : color
        for strand in strands {
            let width: CGFloat = (outline ? 230 : 210) * strand.thickness
            let radius: CGFloat = (outline ? 62 : 52) * strand.thickness
            stroke(strand.path, width: width, color: fill)
            guard strand.side != 0 else { continue }
            for (index, point) in points(on: strand.path, count: strand.scallops).enumerated() where index > 0 {
                let wobble: CGFloat = strand.ragged ? (index % 2 == 0 ? 1.25 : 0.85) : 1
                let bump = radius * strand.bumpScale * wobble
                let offset = (88 * strand.thickness) * (0.7 + 0.3 * strand.bumpScale * wobble)
                circle(at: NSPoint(x: point.x + strand.side * offset, y: point.y + 20), radius: bump, fill: fill)
            }
        }
    }
}

func drawNodes(_ nodes: [NSPoint]) {
    for point in nodes {
        circle(at: point, radius: 34, fill: .white, outline: ink, width: 12)
        circle(at: point, radius: 14, fill: ink)
    }
}

func drawFace(center headCenter: NSPoint = NSPoint(x: 512, y: 285)) {
    let radii = NSPoint(x: 190, y: 165)
    let rect = NSRect(x: headCenter.x - radii.x, y: headCenter.y - radii.y, width: radii.x * 2, height: radii.y * 2)
    let head = NSBezierPath(ovalIn: rect)
    yellow.setFill()
    head.fill()
    stroke(head, width: 12, color: ink)

    let eyeY = headCenter.y + 55
    for (cx, px) in [(headCenter.x - 60, headCenter.x - 44), (headCenter.x + 62, headCenter.x + 78)] {
        circle(at: NSPoint(x: cx, y: eyeY), radius: 62, fill: .white, outline: ink, width: 10)
        circle(at: NSPoint(x: px, y: eyeY - 4), radius: 14, fill: ink)
    }

    let smile = curve(
        from: NSPoint(x: headCenter.x - 42, y: headCenter.y - 53),
        to: NSPoint(x: headCenter.x + 68, y: headCenter.y - 45),
        via: NSPoint(x: headCenter.x - 7, y: headCenter.y - 81), NSPoint(x: headCenter.x + 38, y: headCenter.y - 75))
    stroke(smile, width: 10, color: ink)

    for step in 0..<7 {
        let angle = (-0.80 + 0.60 * CGFloat(step) / 6) * .pi
        let bead = NSPoint(x: headCenter.x + radii.x * cos(angle), y: headCenter.y + radii.y * sin(angle))
        circle(at: bead, radius: 24, fill: red, outline: ink, width: 8)
    }
}

func drawPlate(top: NSColor, bottom: NSColor) {
    let plate = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024), xRadius: 230, yRadius: 230)
    NSGradient(starting: top, ending: bottom)!.draw(in: plate, angle: -90)
}

func draw(style: Style) {
    let lavenderTop = NSColor(srgbRed: 0.78, green: 0.72, blue: 0.90, alpha: 1)
    let lavenderBottom = NSColor(srgbRed: 0.55, green: 0.47, blue: 0.74, alpha: 1)
    let center = NSPoint(x: 512, y: 285)

    switch style {
    case .fork, .dark:
        if style == .dark {
            drawPlate(
                top: NSColor(srgbRed: 0.16, green: 0.18, blue: 0.32, alpha: 1),
                bottom: NSColor(srgbRed: 0.07, green: 0.08, blue: 0.16, alpha: 1))
        } else {
            drawPlate(top: lavenderTop, bottom: lavenderBottom)
        }
        let fork = NSPoint(x: 512, y: 505)
        let left = curve(from: fork, to: NSPoint(x: 300, y: 880), via: NSPoint(x: 512, y: 640), NSPoint(x: 330, y: 700))
        let right = curve(from: fork, to: NSPoint(x: 724, y: 880), via: NSPoint(x: 512, y: 640), NSPoint(x: 694, y: 700))
        drawHair(
            [
                Strand(path: line(from: NSPoint(x: 512, y: 300), to: fork), side: 0),
                Strand(path: left, side: -1), Strand(path: right, side: 1),
            ],
            color: style == .dark ? blueBright : blue)
        drawNodes([fork, NSPoint(x: 300, y: 880), NSPoint(x: 724, y: 880)])
        drawFace(center: center)

    case .highsplit:
        drawPlate(top: lavenderTop, bottom: lavenderBottom)
        let split = NSPoint(x: 512, y: 740)
        let left = curve(from: split, to: NSPoint(x: 372, y: 930), via: NSPoint(x: 512, y: 820), NSPoint(x: 400, y: 860))
        let right = curve(from: split, to: NSPoint(x: 652, y: 930), via: NSPoint(x: 512, y: 820), NSPoint(x: 624, y: 860))
        let trunk = line(from: NSPoint(x: 512, y: 300), to: split)
        drawHair(
            [
                Strand(path: trunk, side: -1, scallops: 5), Strand(path: trunk, side: 1, scallops: 5),
                Strand(path: left, side: -1, scallops: 3), Strand(path: right, side: 1, scallops: 3),
            ],
            color: blue)
        drawNodes([split, NSPoint(x: 372, y: 930), NSPoint(x: 652, y: 930)])
        drawFace(center: center)

    case .merge:
        drawPlate(top: lavenderTop, bottom: lavenderBottom)
        let join = NSPoint(x: 512, y: 700)
        let left = curve(from: NSPoint(x: 400, y: 330), to: join, via: NSPoint(x: 300, y: 520), NSPoint(x: 470, y: 620))
        let right = curve(from: NSPoint(x: 624, y: 330), to: join, via: NSPoint(x: 724, y: 520), NSPoint(x: 554, y: 620))
        let top = line(from: join, to: NSPoint(x: 512, y: 900))
        drawHair(
            [
                Strand(path: left, side: -1, scallops: 6), Strand(path: right, side: 1, scallops: 6),
                Strand(path: top, side: -1, scallops: 3), Strand(path: top, side: 1, scallops: 3),
            ],
            color: blue)
        drawNodes([join, NSPoint(x: 512, y: 900)])
        drawFace(center: center)

    case .lane:
        drawPlate(top: lavenderTop, bottom: lavenderBottom)
        let main = line(from: NSPoint(x: 430, y: 300), to: NSPoint(x: 430, y: 900))
        let branchOff = NSPoint(x: 430, y: 440)
        let merge = NSPoint(x: 430, y: 800)
        let sideLane = curve(
            from: branchOff, to: merge, via: NSPoint(x: 800, y: 440), NSPoint(x: 800, y: 800))
        drawHair(
            [
                Strand(path: main, side: -1, scallops: 8),
                Strand(path: sideLane, side: 1, scallops: 6, thickness: 0.62),
            ],
            color: blue)
        drawNodes([branchOff, NSPoint(x: 706, y: 620), merge, NSPoint(x: 430, y: 900)])
        drawFace(center: NSPoint(x: 430, y: 285))

    case .mark:
        drawPlate(
            top: NSColor(srgbRed: 0.99, green: 0.87, blue: 0.25, alpha: 1),
            bottom: NSColor(srgbRed: 0.93, green: 0.73, blue: 0.06, alpha: 1))
        let fork = NSPoint(x: 512, y: 440)
        let left = curve(from: fork, to: NSPoint(x: 280, y: 880), via: NSPoint(x: 512, y: 600), NSPoint(x: 310, y: 680))
        let right = curve(from: fork, to: NSPoint(x: 744, y: 880), via: NSPoint(x: 512, y: 600), NSPoint(x: 714, y: 680))
        drawHair(
            [
                Strand(path: line(from: NSPoint(x: 512, y: 170), to: fork), side: 0),
                Strand(path: left, side: -1), Strand(path: right, side: 1),
            ],
            color: blue)
        drawNodes([fork, NSPoint(x: 280, y: 880), NSPoint(x: 744, y: 880), NSPoint(x: 512, y: 170)])
    }
}

/// Variations of the mark-only icon with necklace beads as commit nodes.
enum MarkVariant: String, CaseIterable {
    case beads
    case chain
    case necklace
    case rough
    case lavender
    case dark

    var caption: String {
        switch self {
        case .beads: "E1 · Beads at fork and tips"
        case .chain: "E2 · Bead chain along branches"
        case .necklace: "E3 · Necklace at the base"
        case .rough: "E4 · Rougher hair"
        case .lavender: "E5 · Lavender plate"
        case .dark: "E6 · Dark plate"
        }
    }
}

func drawBead(at point: NSPoint, radius: CGFloat = 32) {
    circle(at: point, radius: radius, fill: red, outline: ink, width: 10)
    circle(at: NSPoint(x: point.x - radius * 0.3, y: point.y + radius * 0.3), radius: radius * 0.22, fill: .white)
}

func draw(mark variant: MarkVariant) {
    switch variant {
    case .lavender:
        drawPlate(
            top: NSColor(srgbRed: 0.78, green: 0.72, blue: 0.90, alpha: 1),
            bottom: NSColor(srgbRed: 0.55, green: 0.47, blue: 0.74, alpha: 1))
    case .dark:
        drawPlate(
            top: NSColor(srgbRed: 0.16, green: 0.18, blue: 0.32, alpha: 1),
            bottom: NSColor(srgbRed: 0.07, green: 0.08, blue: 0.16, alpha: 1))
    default:
        drawPlate(
            top: NSColor(srgbRed: 0.99, green: 0.87, blue: 0.25, alpha: 1),
            bottom: NSColor(srgbRed: 0.93, green: 0.73, blue: 0.06, alpha: 1))
    }

    let base = NSPoint(x: 512, y: 190)
    let fork = NSPoint(x: 512, y: 450)
    let leftTip = NSPoint(x: 290, y: 870)
    let rightTip = NSPoint(x: 734, y: 870)
    let trunk = line(from: base, to: fork)
    let left = curve(from: fork, to: leftTip, via: NSPoint(x: 512, y: 600), NSPoint(x: 320, y: 680))
    let right = curve(from: fork, to: rightTip, via: NSPoint(x: 512, y: 600), NSPoint(x: 704, y: 680))

    let rough = variant == .rough
    let bumpScale: CGFloat = rough ? 1.35 : 1.2
    let count = rough ? 10 : 9
    let strands = [
        Strand(path: trunk, side: -1, scallops: 4, bumpScale: bumpScale, ragged: rough),
        Strand(path: trunk, side: 1, scallops: 4, bumpScale: bumpScale, ragged: rough),
        Strand(path: left, side: -1, scallops: count, bumpScale: bumpScale, ragged: rough),
        Strand(path: left, side: 1, scallops: count - 3, thickness: 0.8, bumpScale: bumpScale, ragged: rough),
        Strand(path: right, side: 1, scallops: count, bumpScale: bumpScale, ragged: rough),
        Strand(path: right, side: -1, scallops: count - 3, thickness: 0.8, bumpScale: bumpScale, ragged: rough),
    ]
    drawHair(strands, color: variant == .dark ? blueBright : blue)

    switch variant {
    case .chain:
        for branch in [left, right] {
            for point in points(on: branch, count: 5).dropFirst() {
                drawBead(at: point, radius: 28)
            }
        }
        drawBead(at: fork)
        drawBead(at: base)
    case .necklace:
        for step in 0..<5 {
            let angle = (-0.85 + 0.70 * CGFloat(step) / 4) * .pi
            drawBead(at: NSPoint(x: 512 + 150 * cos(angle), y: 250 + 120 * sin(angle)), radius: 30)
        }
        drawBead(at: leftTip)
        drawBead(at: rightTip)
    default:
        for point in [base, fork, leftTip, rightTip] {
            drawBead(at: point)
        }
    }
}

func render(mark variant: MarkVariant, size: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: size / 1024, y: size / 1024)
        draw(mark: variant)
        return true
    }
}

/// Horizontal layers in Marge's colors: hair, skin, necklace, skin, dress.
enum StripeVariant: String, CaseIterable {
    case flat
    case scalloped
    case eyes
    case solidBeads = "solidbeads"
    case dressCurve = "dresscurve"
    case outlined

    var caption: String {
        switch self {
        case .flat: "S1 · Flat layers, bead row"
        case .scalloped: "S2 · Scalloped hair edge"
        case .eyes: "S3 · Eyes in the skin band"
        case .solidBeads: "S4 · Solid red band"
        case .dressCurve: "S5 · Curved dress top"
        case .outlined: "S6 · Ink lines between layers"
        }
    }
}

let green = NSColor(srgbRed: 0.55, green: 0.75, blue: 0.30, alpha: 1)

func draw(stripes variant: StripeVariant) {
    let plate = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024), xRadius: 230, yRadius: 230)
    plate.addClip()

    // Band edges from the bottom, in points: dress, skin, necklace, skin, hair.
    // Eight beads span the width and touch each other. The scallops of the hair
    // stop well above the beads, so the skin shows between them.
    let beadCount = 8
    let beadRadius: CGFloat = 1024 / CGFloat(beadCount) / 2
    let dressTop: CGFloat = 240
    let beadsBottom: CGFloat = 336
    let beadsTop: CGFloat = beadsBottom + beadRadius * 2
    let hairBottom: CGFloat = 620

    yellow.setFill()
    NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()

    // Dress.
    let dress = NSBezierPath()
    if variant == .dressCurve {
        dress.move(to: NSPoint(x: 0, y: 0))
        dress.line(to: NSPoint(x: 0, y: dressTop - 40))
        dress.curve(
            to: NSPoint(x: 1024, y: dressTop - 40), controlPoint1: NSPoint(x: 340, y: dressTop + 110),
            controlPoint2: NSPoint(x: 684, y: dressTop + 110))
        dress.line(to: NSPoint(x: 1024, y: 0))
        dress.close()
    } else {
        dress.appendRect(NSRect(x: 0, y: 0, width: 1024, height: dressTop))
    }
    green.setFill()
    dress.fill()

    // Hair.
    let hair = NSBezierPath()
    if variant == .scalloped || variant == .outlined {
        hair.move(to: NSPoint(x: 0, y: 1024))
        hair.line(to: NSPoint(x: 0, y: hairBottom))
        let bumps = 7
        let step = 1024 / CGFloat(bumps)
        for index in 0..<bumps {
            let x0 = CGFloat(index) * step
            hair.curve(
                to: NSPoint(x: x0 + step, y: hairBottom), controlPoint1: NSPoint(x: x0 + step * 0.15, y: hairBottom - 95),
                controlPoint2: NSPoint(x: x0 + step * 0.85, y: hairBottom - 95))
        }
        hair.line(to: NSPoint(x: 1024, y: 1024))
        hair.close()
    } else {
        hair.appendRect(NSRect(x: 0, y: hairBottom, width: 1024, height: 1024 - hairBottom))
    }
    blue.setFill()
    hair.fill()

    // Necklace.
    if variant == .solidBeads {
        red.setFill()
        NSRect(x: 0, y: beadsBottom, width: 1024, height: beadsTop - beadsBottom).fill()
    } else {
        let step = 1024 / CGFloat(beadCount)
        for index in 0..<beadCount {
            let center = NSPoint(x: step * (CGFloat(index) + 0.5), y: (beadsTop + beadsBottom) / 2)
            circle(at: center, radius: beadRadius, fill: red, outline: variant == .outlined ? ink : nil, width: 8)
        }
    }

    if variant == .eyes {
        let eyeY = (hairBottom + beadsTop) / 2 + 6
        for (cx, px) in [(CGFloat(430), CGFloat(446)), (CGFloat(594), CGFloat(610))] {
            circle(at: NSPoint(x: cx, y: eyeY), radius: 46, fill: .white, outline: ink, width: 8)
            circle(at: NSPoint(x: px, y: eyeY - 3), radius: 11, fill: ink)
        }
    }

    if variant == .outlined {
        // Ink only along the inner edges, never along the plate's outline.
        let hairEdge = NSBezierPath()
        hairEdge.move(to: NSPoint(x: -20, y: hairBottom))
        let bumps = 7
        let step = 1024 / CGFloat(bumps)
        hairEdge.line(to: NSPoint(x: 0, y: hairBottom))
        for index in 0..<bumps {
            let x0 = CGFloat(index) * step
            hairEdge.curve(
                to: NSPoint(x: x0 + step, y: hairBottom), controlPoint1: NSPoint(x: x0 + step * 0.15, y: hairBottom - 95),
                controlPoint2: NSPoint(x: x0 + step * 0.85, y: hairBottom - 95))
        }
        hairEdge.line(to: NSPoint(x: 1044, y: hairBottom))
        stroke(hairEdge, width: 14, color: ink)
        stroke(line(from: NSPoint(x: -20, y: dressTop), to: NSPoint(x: 1044, y: dressTop)), width: 14, color: ink)
    }
}

func render(stripes variant: StripeVariant, size: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: size / 1024, y: size / 1024)
        draw(stripes: variant)
        return true
    }
}

func render(style: Style, size: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: size / 1024, y: size / 1024)
        draw(style: style)
        return true
    }
}

func renderSheet(tile: CGFloat, tiles: [(String, NSImage)]) -> NSImage {
    let columns = 3
    let rows = (tiles.count + columns - 1) / columns
    let pad: CGFloat = 40
    let label: CGFloat = 44
    let width = pad + CGFloat(columns) * (tile + pad)
    let height = pad + CGFloat(rows) * (tile + label + pad)
    return NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        let font = NSFont.systemFont(ofSize: 22, weight: .semibold)
        for (index, entry) in tiles.enumerated() {
            let column = CGFloat(index % columns)
            let row = CGFloat(index / columns)
            let origin = NSPoint(x: pad + column * (tile + pad), y: pad + row * (tile + label + pad))
            entry.1.draw(in: NSRect(x: origin.x, y: origin.y, width: tile, height: tile))
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let text = NSAttributedString(string: entry.0, attributes: attributes)
            text.draw(at: NSPoint(x: origin.x, y: origin.y + tile + 10))
        }
        return true
    }
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let size: CGFloat = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2]) ?? 1024) : 1024
let mode = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "fork"
let image: NSImage
if mode == "sheet" {
    image = renderSheet(tile: size, tiles: Style.allCases.map { ($0.caption, render(style: $0, size: size)) })
} else if mode == "marksheet" {
    image = renderSheet(tile: size, tiles: MarkVariant.allCases.map { ($0.caption, render(mark: $0, size: size)) })
} else if mode.hasPrefix("mark:"), let variant = MarkVariant(rawValue: String(mode.dropFirst(5))) {
    image = render(mark: variant, size: size)
} else if mode == "stripesheet" {
    image = renderSheet(tile: size, tiles: StripeVariant.allCases.map { ($0.caption, render(stripes: $0, size: size)) })
} else if mode.hasPrefix("stripes:"), let variant = StripeVariant(rawValue: String(mode.dropFirst(8))) {
    image = render(stripes: variant, size: size)
} else {
    guard let style = Style(rawValue: mode) else {
        let names = Style.allCases.map(\.rawValue) + MarkVariant.allCases.map { "mark:\($0.rawValue)" }
        fatalError("unknown style \(mode); use one of \(names), sheet, or marksheet")
    }
    image = render(style: style, size: size)
}
guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
    let png = rep.representation(using: .png, properties: [:])
else { fatalError("render failed") }
try png.write(to: output)
print("wrote \(output.path) \(mode) at \(Int(size))px")
