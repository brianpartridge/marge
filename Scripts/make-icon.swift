import AppKit

// Renders the Marge app icon: a stylized face under a tall blue hairdo that forks
// like a git branch. Usage: swift Scripts/make-icon.swift <output.png> [size]

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let size: CGFloat = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2]) ?? 1024) : 1024
let scale = size / 1024

let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }
    context.scaleBy(x: scale, y: scale)

    let ink = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.14, alpha: 1)
    let blue = NSColor(srgbRed: 0.20, green: 0.34, blue: 0.86, alpha: 1)
    let yellow = NSColor(srgbRed: 0.98, green: 0.83, blue: 0.14, alpha: 1)
    let red = NSColor(srgbRed: 0.88, green: 0.26, blue: 0.18, alpha: 1)

    // Background: macOS rounded square with a soft lavender gradient.
    let plate = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024), xRadius: 230, yRadius: 230)
    let gradient = NSGradient(
        starting: NSColor(srgbRed: 0.78, green: 0.72, blue: 0.90, alpha: 1),
        ending: NSColor(srgbRed: 0.55, green: 0.47, blue: 0.74, alpha: 1)
    )!
    gradient.draw(in: plate, angle: -90)

    func stroke(_ path: NSBezierPath, width: CGFloat, color: NSColor) {
        color.setStroke()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    func circle(at center: NSPoint, radius: CGFloat, fill: NSColor, outline: NSColor? = nil, width: CGFloat = 10) {
        let path = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        fill.setFill()
        path.fill()
        if let outline {
            stroke(path, width: width, color: outline)
        }
    }

    // Hair: a trunk that forks into two curved branches, drawn as thick strokes with
    // scallops along the outside so it reads as a beehive.
    let fork = NSPoint(x: 512, y: 505)
    let trunk = NSBezierPath()
    trunk.move(to: NSPoint(x: 512, y: 300))
    trunk.line(to: fork)
    let left = NSBezierPath()
    left.move(to: fork)
    left.curve(to: NSPoint(x: 300, y: 880), controlPoint1: NSPoint(x: 512, y: 640), controlPoint2: NSPoint(x: 330, y: 700))
    let right = NSBezierPath()
    right.move(to: fork)
    right.curve(to: NSPoint(x: 724, y: 880), controlPoint1: NSPoint(x: 512, y: 640), controlPoint2: NSPoint(x: 694, y: 700))

    // Scallop centers along each branch, offset outward.
    func points(on path: NSBezierPath, count: Int) -> [NSPoint] {
        var result: [NSPoint] = []
        let flat = path.flattened  // polyline
        var pts: [NSPoint] = []
        for i in 0..<flat.elementCount {
            var p = [NSPoint](repeating: .zero, count: 3)
            _ = flat.element(at: i, associatedPoints: &p)
            pts.append(p[0])
        }
        guard pts.count > 1 else { return [] }
        var lengths: [CGFloat] = [0]
        for i in 1..<pts.count {
            lengths.append(lengths[i - 1] + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y))
        }
        let total = lengths.last!
        for k in 0..<count {
            let target = total * CGFloat(k) / CGFloat(max(count - 1, 1))
            let idx = lengths.firstIndex { $0 >= target } ?? pts.count - 1
            result.append(pts[idx])
        }
        return result
    }

    for branch in [left, right] {
        stroke(branch, width: 230, color: ink)
    }
    stroke(trunk, width: 250, color: ink)
    for (branch, sign) in [(left, CGFloat(-1)), (right, CGFloat(1))] {
        for (i, p) in points(on: branch, count: 7).enumerated() {
            let r: CGFloat = i == 0 ? 0 : 62
            if r > 0 {
                circle(at: NSPoint(x: p.x + sign * 88, y: p.y + 20), radius: r, fill: ink)
            }
        }
    }
    for (branch, sign) in [(left, CGFloat(-1)), (right, CGFloat(1))] {
        stroke(branch, width: 210, color: blue)
        for (i, p) in points(on: branch, count: 7).enumerated() where i > 0 {
            circle(at: NSPoint(x: p.x + sign * 88, y: p.y + 20), radius: 52, fill: blue)
        }
    }
    stroke(trunk, width: 230, color: blue)

    // Commit nodes: one at the fork and one at each branch tip.
    for p in [fork, NSPoint(x: 300, y: 880), NSPoint(x: 724, y: 880)] {
        circle(at: p, radius: 34, fill: .white, outline: ink, width: 12)
        circle(at: p, radius: 14, fill: ink)
    }

    // Head.
    let headCenter = NSPoint(x: 512, y: 285)
    let headRadii = NSPoint(x: 190, y: 165)
    let head = NSBezierPath(
        ovalIn: NSRect(
            x: headCenter.x - headRadii.x, y: headCenter.y - headRadii.y,
            width: headRadii.x * 2, height: headRadii.y * 2))
    yellow.setFill()
    head.fill()
    stroke(head, width: 12, color: ink)

    // Eyes: two big whites with pupils looking slightly right.
    for (cx, px) in [(CGFloat(452), CGFloat(468)), (CGFloat(574), CGFloat(590))] {
        circle(at: NSPoint(x: cx, y: 340), radius: 62, fill: .white, outline: ink, width: 10)
        circle(at: NSPoint(x: px, y: 336), radius: 14, fill: ink)
    }

    // A small smile.
    let smile = NSBezierPath()
    smile.move(to: NSPoint(x: 470, y: 232))
    smile.curve(to: NSPoint(x: 580, y: 240), controlPoint1: NSPoint(x: 505, y: 204), controlPoint2: NSPoint(x: 550, y: 210))
    stroke(smile, width: 10, color: ink)

    // Necklace: beads on the neckline, half over the chin edge.
    for i in 0..<7 {
        let t = CGFloat(i) / 6
        let angle = (-0.80 + 0.60 * t) * .pi  // from lower left to lower right
        let cx = headCenter.x + headRadii.x * cos(angle)
        let cy = headCenter.y + headRadii.y * sin(angle)
        circle(at: NSPoint(x: cx, y: cy), radius: 24, fill: red, outline: ink, width: 8)
    }

    return true
}

guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
    let png = rep.representation(using: .png, properties: [:])
else { fatalError("render failed") }
try png.write(to: output)
print("wrote \(output.path) at \(Int(size))px")
