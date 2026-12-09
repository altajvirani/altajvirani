import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// CLI: render_gifs <config_path> <out_dir> [only_target]
let args = CommandLine.arguments
let configPath = args.count > 1 ? args[1] : "config/profile.json"
let outPath = args.count > 2 ? args[2] : "assets/readme"
let onlyTarget = args.count > 3 ? args[3] : "all"

let outDir = URL(fileURLWithPath: outPath)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let configData = try Data(contentsOf: URL(fileURLWithPath: configPath))
guard let config = try JSONSerialization.jsonObject(with: configData) as? [String: Any] else {
    fatalError("Failed to parse config JSON at \(configPath)")
}

func parseHex(_ hexStr: String, fallback: UInt32 = 0x58A6FF) -> UInt32 {
    let cleaned = hexStr.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    return UInt32(cleaned, radix: 16) ?? fallback
}

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func makeContext(width: Int, height: Int) -> CGContext {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.setAllowsFontSmoothing(true)
    ctx.setShouldSmoothFonts(true)
    return ctx
}

func addRoundedPath(_ ctx: CGContext, rect: CGRect, radius: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
}

func fillRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, fill: CGColor, stroke: CGColor? = nil, lineWidth: CGFloat = 1.5) {
    ctx.saveGState()
    addRoundedPath(ctx, rect: rect, radius: radius)
    ctx.setFillColor(fill)
    ctx.fillPath()
    if let stroke = stroke {
        addRoundedPath(ctx, rect: rect, radius: radius)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func drawText(
    _ ctx: CGContext,
    _ str: String,
    x: CGFloat,
    y: CGFloat,
    size: CGFloat,
    mono: Bool = false,
    color cgColor: CGColor,
    align: String = "left",
    bold: Bool = false
) {
    let fontName = mono
        ? (bold ? "Menlo-Bold" : "Menlo-Regular")
        : (bold ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium")
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    let attrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
        NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): cgColor
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: attrs))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))

    var drawX = x
    if align == "center" { drawX = x - width / 2.0 }
    else if align == "right" { drawX = x - width }

    ctx.saveGState()
    ctx.translateBy(x: drawX, y: y)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func easeOutCubic(_ t: CGFloat) -> CGFloat {
    let p = max(0, min(1, t))
    return 1 - pow(1 - p, 3)
}

func encodeSingleGIFFrame(_ img: CGImage) -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.gif.identifier as CFString, 1, nil) else {
        fatalError("Failed CFMutableData GIF destination")
    }
    let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary
    CGImageDestinationAddImage(dest, img, props)
    CGImageDestinationFinalize(dest)
    return data as Data
}

struct ParsedSingleGIF {
    let lsd: Data
    let gct: Data?
    let gce: Data?
    let imgDesc: Data
    let lct: Data?
    let imageData: Data
}

func skipSubBlocks(_ bytes: [UInt8], from start: Int) -> Int {
    var i = start
    while i < bytes.count {
        let len = Int(bytes[i])
        i += 1
        if len == 0 { break }
        i += len
    }
    return i
}

func parseSingleGIF(_ data: Data) -> ParsedSingleGIF {
    let b = [UInt8](data)
    let lsd = Data(b[6..<13])
    var pos = 13
    var gct: Data? = nil
    if (b[10] & 0x80) != 0 {
        let sz = 3 * (1 << (Int(b[10] & 0x07) + 1))
        gct = Data(b[pos..<(pos + sz)])
        pos += sz
    }
    var gce: Data? = nil
    var imgDesc = Data()
    var lct: Data? = nil
    var imgData = Data()

    while pos < b.count {
        let tag = b[pos]
        if tag == 0x3B { break }
        if tag == 0x21 {
            let label = b[pos + 1]
            if label == 0xF9 {
                let blockSize = Int(b[pos + 2])
                let end = pos + 3 + blockSize + 1
                gce = Data(b[pos..<end])
                pos = end
            } else {
                pos += 2
                if label == 0xFF || label == 0x01 {
                    let headLen = Int(b[pos])
                    pos += 1 + headLen
                }
                pos = skipSubBlocks(b, from: pos)
            }
        } else if tag == 0x2C {
            imgDesc = Data(b[pos..<(pos + 10)])
            let packed = b[pos + 9]
            pos += 10
            if (packed & 0x80) != 0 {
                let sz = 3 * (1 << (Int(packed & 0x07) + 1))
                lct = Data(b[pos..<(pos + sz)])
                pos += sz
            }
            let dataStart = pos
            pos += 1
            pos = skipSubBlocks(b, from: pos)
            imgData = Data(b[dataStart..<pos])
            break
        } else {
            pos += 1
        }
    }
    return ParsedSingleGIF(lsd: lsd, gct: gct, gce: gce, imgDesc: imgDesc, lct: lct, imageData: imgData)
}

struct RenderedFrame {
    let image: CGImage
    let pixels: [UInt8]
}

func makeRenderedFrame(ctx: CGContext) -> RenderedFrame {
    let img = ctx.makeImage()!
    let ptr = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let count = ctx.bytesPerRow * ctx.height
    let px = Array(UnsafeBufferPointer(start: ptr, count: count))
    return RenderedFrame(image: img, pixels: px)
}

func diffBoundingBox(prev: [UInt8], curr: [UInt8], width: Int, height: Int) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
    var minX = width, minY = height, maxX = -1, maxY = -1
    for y in 0..<height {
        let rowOff = y * width * 4
        for x in 0..<width {
            let i = rowOff + x * 4
            if prev[i] != curr[i] || prev[i+1] != curr[i+1] || prev[i+2] != curr[i+2] || prev[i+3] != curr[i+3] {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    if maxX < 0 { return nil }
    return (minX, minY, maxX, maxY)
}

func saveOptimizedGIF(frames: [RenderedFrame], width: Int, height: Int, url: URL, baseDelayCs: Int) {
    struct KeyFrame {
        let idx: Int
        var delayCs: Int
        let cropRect: (x: Int, y: Int, w: Int, h: Int)?
    }

    var keyframes: [KeyFrame] = []
    var lastUniqueIdx = 0
    keyframes.append(KeyFrame(idx: 0, delayCs: baseDelayCs, cropRect: nil))

    for i in 1..<frames.count {
        if let box = diffBoundingBox(prev: frames[lastUniqueIdx].pixels, curr: frames[i].pixels, width: width, height: height) {
            let rw = box.maxX - box.minX + 1
            let rh = box.maxY - box.minY + 1
            let useCrop = (rw * rh) < Int(Double(width * height) * 0.88) && box.minX >= 22 && box.minY >= 22 && box.maxX <= (width - 23) && box.maxY <= (height - 23)
            keyframes.append(KeyFrame(idx: i, delayCs: baseDelayCs, cropRect: useCrop ? (box.minX, box.minY, rw, rh) : nil))
            lastUniqueIdx = i
        } else {
            keyframes[keyframes.count - 1].delayCs += baseDelayCs
        }
    }

    var out = Data()
    out.append(contentsOf: Array("GIF89a".utf8))
    let f0Parsed = parseSingleGIF(encodeSingleGIFFrame(frames[0].image))
    out.append(f0Parsed.lsd)
    if let gct0 = f0Parsed.gct { out.append(gct0) }

    let netscape: [UInt8] = [
        0x21, 0xFF, 0x0B,
        0x4E, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2E, 0x30,
        0x03, 0x01, 0x00, 0x00, 0x00
    ]
    out.append(contentsOf: netscape)

    for (kIdx, kf) in keyframes.enumerated() {
        let parsed: ParsedSingleGIF
        let left: Int
        let top: Int
        let isCroppedOpaque: Bool

        if kIdx == 0 {
            parsed = f0Parsed
            left = 0; top = 0; isCroppedOpaque = false
        } else if let c = kf.cropRect {
            let subImg = frames[kf.idx].image.cropping(to: CGRect(x: c.x, y: c.y, width: c.w, height: c.h))!
            parsed = parseSingleGIF(encodeSingleGIFFrame(subImg))
            left = c.x; top = c.y; isCroppedOpaque = true
        } else {
            parsed = parseSingleGIF(encodeSingleGIFFrame(frames[kf.idx].image))
            left = 0; top = 0; isCroppedOpaque = false
        }

        var gceBytes: [UInt8] = parsed.gce != nil ? [UInt8](parsed.gce!) : [0x21, 0xF9, 0x04, 0x04, 0x00, 0x00, 0x00, 0x00]
        gceBytes[3] = isCroppedOpaque ? 0x04 : ((gceBytes[3] & 0x01) | 0x04)
        gceBytes[4] = UInt8(kf.delayCs & 0xFF)
        gceBytes[5] = UInt8((kf.delayCs >> 8) & 0xFF)
        out.append(contentsOf: gceBytes)

        var desc = [UInt8](parsed.imgDesc)
        desc[1] = UInt8(left & 0xFF)
        desc[2] = UInt8((left >> 8) & 0xFF)
        desc[3] = UInt8(top & 0xFF)
        desc[4] = UInt8((top >> 8) & 0xFF)

        if kIdx > 0 {
            if let lct = parsed.lct {
                out.append(contentsOf: desc)
                out.append(lct)
            } else if let gct = parsed.gct {
                let sizeBits = [UInt8](parsed.lsd)[4] & 0x07
                desc[9] = (desc[9] & 0x40) | 0x80 | sizeBits
                out.append(contentsOf: desc)
                out.append(gct)
            } else {
                out.append(contentsOf: desc)
            }
        } else {
            out.append(contentsOf: desc)
            if let lct = parsed.lct { out.append(lct) }
        }
        out.append(parsed.imageData)
    }

    out.append(0x3B)
    try! out.write(to: url)
    print("Saved \(url.lastPathComponent): \(keyframes.count)/\(frames.count) frames, \(out.count / 1024) KB")
}

// =========================================================================
// 1. HERO GIF
// =========================================================================
struct ThemePalette {
    let isDark: Bool
    let bg: UInt32
    let surface: UInt32
    let surfaceAlt: UInt32
    let border: UInt32
    let gridDot: UInt32
    let textPrimary: UInt32
    let textBody: UInt32
    let textMuted: UInt32
    let blue: UInt32
    let green: UInt32
    let purple: UInt32
    let orange: UInt32
    let coral: UInt32
    let snakeGreens: [UInt32]
}

func loadTheme(mode: String) -> ThemePalette {
    let themes = config["themes"] as? [String: Any] ?? [:]
    let raw = themes[mode] as? [String: Any] ?? [:]
    let isDark = (mode == "dark")
    let rawGreens = raw["snakeGreens"] as? [String] ?? []
    let defaultGreens: [UInt32] = isDark
        ? [0x161B22, 0x0E4429, 0x006D32, 0x26A641, 0x39D353]
        : [0xEBEDF0, 0x9BE9A8, 0x40C463, 0x30A14E, 0x216E39]
    let greens = rawGreens.count >= 5 ? rawGreens.map { parseHex($0) } : defaultGreens
    return ThemePalette(
        isDark: isDark,
        bg: parseHex(raw["bg"] as? String ?? (isDark ? "#0D1117" : "#F7F4EE")),
        surface: parseHex(raw["surface"] as? String ?? (isDark ? "#161B22" : "#FFFFFF")),
        surfaceAlt: parseHex(raw["surfaceAlt"] as? String ?? (isDark ? "#1B2436" : "#EFF6FF")),
        border: parseHex(raw["border"] as? String ?? (isDark ? "#30363D" : "#DCD5C9")),
        gridDot: parseHex(raw["gridDot"] as? String ?? (isDark ? "#30363D" : "#CBD5E1")),
        textPrimary: parseHex(raw["textPrimary"] as? String ?? (isDark ? "#F0F6FC" : "#18181B")),
        textBody: parseHex(raw["textBody"] as? String ?? (isDark ? "#C9D1D9" : "#3F3F46")),
        textMuted: parseHex(raw["textMuted"] as? String ?? (isDark ? "#8B949E" : "#52525B")),
        blue: parseHex(raw["blue"] as? String ?? (isDark ? "#58A6FF" : "#2563EB")),
        green: parseHex(raw["green"] as? String ?? (isDark ? "#39D353" : "#059669")),
        purple: parseHex(raw["purple"] as? String ?? (isDark ? "#A371F7" : "#7C3AED")),
        orange: parseHex(raw["orange"] as? String ?? (isDark ? "#F0883E" : "#D97706")),
        coral: parseHex(raw["coral"] as? String ?? (isDark ? "#FF5E4F" : "#EA580C")),
        snakeGreens: greens
    )
}

func loadMascotImage() -> CGImage? {
    let repoRoot = URL(fileURLWithPath: configPath).deletingLastPathComponent().deletingLastPathComponent()
    let mascotUrl = repoRoot.appendingPathComponent("src/assets/mascot.png")
    guard let src = CGImageSourceCreateWithURL(mascotUrl as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func renderHeroGIF(mode: String, t: ThemePalette, modeOutDir: URL) {
    let heroCfg = config["hero"] as? [String: Any] ?? [:]
    let promptStr = heroCfg["prompt"] as? String ?? "~/altajvirani"
    let headline = heroCfg["headline"] as? String ?? "Hey, I'm Altaj Virani"
    let subtitle = heroCfg["subtitle"] as? String ?? ""
    let rawLines = heroCfg["promptLines"] as? [[String: Any]] ?? []
    let colorKey = t.isDark ? "colorDark" : "colorLight"
    let lines: [(String, UInt32)] = rawLines.isEmpty
        ? [("building with MCP, Microsoft Foundry & FastAPI", t.blue)]
        : rawLines.map { ($0["text"] as? String ?? "", parseHex(($0[colorKey] ?? $0["color"]) as? String ?? "#58A6FF")) }

    let W = 1200, H = 340
    let framesPerLine = 20
    let totalFrames = max(40, lines.count * framesPerLine)
    let baseDelayCs = 6
    var frames: [RenderedFrame] = []
    let mascotImg = loadMascotImage()

    for f in 0..<totalFrames {
        let p = Double(f) / Double(totalFrames)
        let ctx = makeContext(width: W, height: H)
        let cardRect = CGRect(x: 2, y: 2, width: CGFloat(W - 4), height: CGFloat(H - 4))

        ctx.saveGState()
        addRoundedPath(ctx, rect: cardRect, radius: 22)
        ctx.clip()

        ctx.setFillColor(color(t.bg))
        ctx.fill(cardRect)

        for gy in stride(from: 24, to: H - 16, by: 28) {
            for gx in stride(from: 24, to: W - 16, by: 28) {
                ctx.setFillColor(color(t.gridDot, alpha: t.isDark ? 0.65 : 0.75))
                ctx.fillEllipse(in: CGRect(x: CGFloat(gx), y: CGFloat(gy), width: 2, height: 2))
            }
        }

        drawText(ctx, promptStr, x: 58, y: 66, size: 18, mono: true, color: color(t.green), bold: true)
        drawText(ctx, headline, x: 58, y: 138, size: 54, mono: false, color: color(t.textPrimary), bold: true)

        let curIdx = (f / framesPerLine) % lines.count
        let nextIdx = (curIdx + 1) % lines.count
        let localF = f % framesPerLine
        let transFrames = 5
        let slideT: CGFloat = localF >= (framesPerLine - transFrames)
            ? easeOutCubic(CGFloat(localF - (framesPerLine - transFrames)) / CGFloat(transFrames))
            : 0.0

        let cmdBox = CGRect(x: 58, y: 168, width: 656, height: 54)
        fillRoundedRect(ctx, rect: cmdBox, radius: 12, fill: color(t.surface), stroke: color(t.border), lineWidth: 1.5)
        ctx.saveGState()
        addRoundedPath(ctx, rect: cmdBox, radius: 12)
        ctx.clip()

        let drawLine: (Int, CGFloat) -> Void = { idx, yOff in
            let (txt, col) = lines[idx]
            drawText(ctx, ">", x: 80, y: 201 + yOff, size: 18.5, mono: true, color: color(t.green), bold: true)
            drawText(ctx, txt, x: 102, y: 201 + yOff, size: 17, mono: true, color: color(col), bold: true)
        }
        if slideT == 0 {
            drawLine(curIdx, 0)
        } else {
            drawLine(curIdx, -54.0 * slideT)
            drawLine(nextIdx, 54.0 * (1.0 - slideT))
        }
        ctx.restoreGState()

        drawText(ctx, subtitle, x: 58, y: 278, size: 16, mono: true, color: color(t.textMuted), bold: true)

        let cx: CGFloat = 970, cy: CGFloat = 172
        ctx.setFillColor(color(t.blue, alpha: t.isDark ? 0.10 : 0.12))
        ctx.fillEllipse(in: CGRect(x: cx - 140, y: cy - 140, width: 280, height: 280))
        ctx.setFillColor(color(t.green, alpha: t.isDark ? 0.08 : 0.09))
        ctx.fillEllipse(in: CGRect(x: cx - 96, y: cy - 96, width: 192, height: 192))

        let glyphs: [(String, Double, UInt32)] = [
            ("< />", 0.0, t.blue), ("{ }", Double.pi * 0.5, t.green),
            ("λ", Double.pi, t.purple), ("//", Double.pi * 1.5, t.coral),
        ]
        for (gStr, offset, gCol) in glyphs {
            let ang = p * 2.0 * Double.pi + offset
            let gx = cx + CGFloat(cos(ang) * 158.0)
            let gy = cy + CGFloat(sin(ang) * 114.0)
            drawText(ctx, gStr, x: gx, y: gy, size: 15, mono: true, color: color(gCol, alpha: t.isDark ? 0.85 : 0.92), align: "center", bold: true)
        }

        if let mImg = mascotImg {
            let bobY = CGFloat(sin(p * 2.0 * Double.pi) * 4.5)
            let mascotSize: CGFloat = 286
            let mascotRect = CGRect(x: cx - mascotSize / 2, y: cy - mascotSize / 2 + bobY, width: mascotSize, height: mascotSize)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: mascotRect.origin.y + mascotRect.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(mImg, in: CGRect(x: mascotRect.origin.x, y: 0, width: mascotRect.width, height: mascotRect.height))
            ctx.restoreGState()
        }

        ctx.restoreGState()
        addRoundedPath(ctx, rect: cardRect, radius: 22)
        ctx.setStrokeColor(color(t.border))
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        frames.append(makeRenderedFrame(ctx: ctx))
    }

    saveOptimizedGIF(frames: frames, width: W, height: H, url: modeOutDir.appendingPathComponent("hero.gif"), baseDelayCs: baseDelayCs)
}

// =========================================================================
// 2. AGENT ECOSYSTEM RADAR GIF
// =========================================================================
func renderAgentRadarGIF(mode: String, t: ThemePalette, modeOutDir: URL) {
    let aiCfg = config["aiEcosystem"] as? [String: Any] ?? [:]
    let titleText = aiCfg["title"] as? String ?? "AI & AGENT ECOSYSTEM"
    let rawItems = aiCfg["items"] as? [[String: Any]] ?? []
    let colorKey = t.isDark ? "colorDark" : "colorLight"
    let items: [(label: String, col: UInt32)] = rawItems.isEmpty
        ? [("MCP", t.blue)]
        : rawItems.map { ($0["label"] as? String ?? "", parseHex(($0[colorKey] ?? $0["color"]) as? String ?? "#58A6FF")) }

    let W = 580, H = 192
    let framesPerItem = 8
    let totalFrames = max(8, items.count * framesPerItem)
    let baseDelayCs = 8
    var frames: [RenderedFrame] = []

    for f in 0..<totalFrames {
        let activeIdx = (f / framesPerItem) % items.count
        let ctx = makeContext(width: W, height: H)
        let cardRect = CGRect(x: 2, y: 2, width: CGFloat(W - 4), height: CGFloat(H - 4))

        ctx.saveGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.clip()

        ctx.setFillColor(color(t.bg))
        ctx.fill(cardRect)

        ctx.saveGState()
        ctx.setStrokeColor(color(t.gridDot, alpha: t.isDark ? 0.35 : 0.45))
        ctx.setLineWidth(1.0)
        for gx in stride(from: 24, to: W, by: 24) {
            ctx.move(to: CGPoint(x: gx, y: 0)); ctx.addLine(to: CGPoint(x: gx, y: H))
        }
        for gy in stride(from: 24, to: H, by: 24) {
            ctx.move(to: CGPoint(x: 0, y: gy)); ctx.addLine(to: CGPoint(x: W, y: gy))
        }
        ctx.strokePath()
        ctx.restoreGState()

        ctx.setFillColor(color(items[activeIdx].col))
        ctx.fill(CGRect(x: 2, y: 2, width: 6, height: CGFloat(H - 4)))

        fillRoundedRect(ctx, rect: CGRect(x: 26, y: 20, width: 220, height: 28), radius: 14, fill: color(t.surface), stroke: color(t.border), lineWidth: 1.2)
        ctx.setFillColor(color(items[activeIdx].col))
        ctx.fillEllipse(in: CGRect(x: 38, y: 29.5, width: 9, height: 9))
        drawText(ctx, titleText, x: 54, y: 39, size: 12.5, mono: true, color: color(t.textBody), bold: true)

        drawText(ctx, items[activeIdx].label, x: 552, y: 39, size: 13.5, mono: true, color: color(items[activeIdx].col), align: "right", bold: true)

        let cols = 4
        let pillW: CGFloat = 124
        let pillH: CGFloat = 46
        let gapX: CGFloat = 10
        let gapY: CGFloat = 12
        let startX: CGFloat = 26
        let startY: CGFloat = 64

        for (idx, item) in items.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let px = startX + CGFloat(c) * (pillW + gapX)
            let py = startY + CGFloat(r) * (pillH + gapY)
            let isLit = idx == activeIdx

            fillRoundedRect(
                ctx,
                rect: CGRect(x: px, y: py, width: pillW, height: pillH),
                radius: 10,
                fill: color(isLit ? t.surfaceAlt : t.surface),
                stroke: color(isLit ? item.col : t.border),
                lineWidth: isLit ? 2.0 : 1.2
            )

            ctx.setFillColor(color(item.col, alpha: isLit ? 1.0 : 0.45))
            ctx.fillEllipse(in: CGRect(x: px + 8, y: py + 8, width: 5, height: 5))

            let words = item.label.split(separator: " ").map(String.init)
            if words.count == 2 && item.label.count > 12 {
                drawText(ctx, words[0], x: px + pillW / 2, y: py + 20, size: 12, mono: true, color: color(isLit ? t.textPrimary : t.textBody), align: "center", bold: true)
                drawText(ctx, words[1], x: px + pillW / 2, y: py + 36, size: 12, mono: true, color: color(isLit ? item.col : t.textMuted), align: "center", bold: true)
            } else {
                drawText(ctx, item.label, x: px + pillW / 2, y: py + 28, size: 12.5, mono: true, color: color(isLit ? t.textPrimary : t.textBody), align: "center", bold: true)
            }
        }

        ctx.restoreGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.setStrokeColor(color(t.border))
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        frames.append(makeRenderedFrame(ctx: ctx))
    }

    saveOptimizedGIF(frames: frames, width: W, height: H, url: modeOutDir.appendingPathComponent("agent-radar.gif"), baseDelayCs: baseDelayCs)
}

// =========================================================================
// 3. CODER DESK GIF
// =========================================================================
func renderCoderDeskGIF(mode: String, t: ThemePalette, modeOutDir: URL) {
    let deskCfg = config["coderDesk"] as? [String: Any] ?? [:]
    let fileLabel = deskCfg["fileLabel"] as? String ?? "mcp_server.py"
    let termCmd = deskCfg["terminalCmd"] as? String ?? "$ uvicorn mcp:app"
    let caption = deskCfg["caption"] as? String ?? "code · agents · caffeine"

    let W = 460, H = 330
    let totalFrames = 64
    let baseDelayCs = 7
    var frames: [RenderedFrame] = []

    let codeBlocks: [[(len: CGFloat, col: UInt32)]] = [
        [(52, 0xFF7B72), (88, 0x79C0FF), (44, 0xD2A8FF)],
        [(28, 0x8B949E), (110, 0xA5D6FF)],
        [(36, 0x79C0FF), (64, 0x7EE787), (52, 0xFFA657)],
        [(68, 0xD2A8FF), (76, 0x79C0FF)],
        [(24, 0x8B949E), (96, 0x7EE787), (38, 0xFF7B72)],
        [(48, 0xFFA657), (80, 0xA5D6FF)],
        [(62, 0x79C0FF), (54, 0xD2A8FF), (40, 0x7EE787)],
        [(32, 0xFF7B72), (104, 0x79C0FF)],
    ]

    for f in 0..<totalFrames {
        let p = Double(f) / Double(totalFrames)
        let ctx = makeContext(width: W, height: H)
        let cardRect = CGRect(x: 2, y: 2, width: CGFloat(W - 4), height: CGFloat(H - 4))

        ctx.saveGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.clip()

        ctx.setFillColor(color(t.bg))
        ctx.fill(cardRect)

        let stars: [(CGFloat, CGFloat, Double)] = [
            (395, 36, 0.0), (422, 56, 1.5), (370, 62, 3.0), (432, 28, 4.2), (354, 34, 2.2)
        ]
        for (sx, sy, phase) in stars {
            let alpha = 0.35 + 0.55 * (0.5 + 0.5 * sin(p * 2.0 * Double.pi + phase))
            ctx.setFillColor(color(t.isDark ? 0xA5D6FF : t.blue, alpha: alpha))
            ctx.fillEllipse(in: CGRect(x: sx, y: sy, width: 3.5, height: 3.5))
        }

        ctx.setFillColor(color(t.blue, alpha: t.isDark ? 0.12 : 0.08))
        ctx.fillEllipse(in: CGRect(x: 34, y: 24, width: 320, height: 220))

        ctx.setFillColor(color(t.isDark ? 0x161B22 : 0xEAE4DA))
        ctx.fill(CGRect(x: 0, y: 266, width: CGFloat(W), height: 64))
        ctx.setFillColor(color(t.border))
        ctx.fill(CGRect(x: 0, y: 266, width: CGFloat(W), height: 2))

        ctx.setFillColor(color(t.isDark ? 0x21262D : 0x475569))
        ctx.fill(CGRect(x: 168, y: 230, width: 32, height: 38))
        fillRoundedRect(ctx, rect: CGRect(x: 135, y: 260, width: 98, height: 10), radius: 5, fill: color(t.isDark ? 0x30363D : 0x64748B))

        let monRect = CGRect(x: 32, y: 40, width: 304, height: 194)
        fillRoundedRect(ctx, rect: monRect, radius: 14, fill: color(0x161B22), stroke: color(t.isDark ? 0x30363D : 0x475569), lineWidth: 2.5)
        let scrRect = CGRect(x: 42, y: 50, width: 284, height: 170)
        fillRoundedRect(ctx, rect: scrRect, radius: 8, fill: color(0x090D16))

        ctx.saveGState()
        addRoundedPath(ctx, rect: scrRect, radius: 8)
        ctx.clip()

        ctx.setFillColor(color(0x111827))
        ctx.fill(CGRect(x: 42, y: 50, width: 42, height: 170))
        ctx.fill(CGRect(x: 42, y: 50, width: 284, height: 20))
        ctx.setFillColor(color(0xEF4444)); ctx.fillEllipse(in: CGRect(x: 50, y: 57, width: 6, height: 6))
        ctx.setFillColor(color(0xF59E0B)); ctx.fillEllipse(in: CGRect(x: 60, y: 57, width: 6, height: 6))
        ctx.setFillColor(color(0x10B981)); ctx.fillEllipse(in: CGRect(x: 70, y: 57, width: 6, height: 6))
        drawText(ctx, fileLabel, x: 96, y: 64, size: 10.5, mono: true, color: color(0x8B949E), bold: true)

        let lineH: CGFloat = 18
        let cycleH = CGFloat(codeBlocks.count) * lineH
        let scrollOffset = CGFloat(p) * cycleH

        ctx.saveGState()
        ctx.clip(to: CGRect(x: 88, y: 74, width: 234, height: 118))
        for copyIdx in 0..<2 {
            for (rowIdx, tokens) in codeBlocks.enumerated() {
                let y = 84 + CGFloat(rowIdx) * lineH + CGFloat(copyIdx) * cycleH - scrollOffset
                var x: CGFloat = 98
                if rowIdx % 3 == 1 { x += 14 }
                if rowIdx % 3 == 2 { x += 26 }
                for (tLen, tCol) in tokens {
                    fillRoundedRect(ctx, rect: CGRect(x: x, y: y, width: tLen * 0.72, height: 7), radius: 3.5, fill: color(tCol, alpha: 0.9))
                    x += tLen * 0.72 + 8
                }
            }
        }
        ctx.restoreGState()

        ctx.setFillColor(color(0x0D1522))
        ctx.fill(CGRect(x: 84, y: 194, width: 242, height: 26))
        ctx.setFillColor(color(0x30363D))
        ctx.fill(CGRect(x: 84, y: 194, width: 242, height: 1))
        drawText(ctx, termCmd, x: 94, y: 211, size: 10.5, mono: true, color: color(0x39D353), bold: true)
        if (f / 6) % 2 == 0 {
            ctx.setFillColor(color(0x58A6FF))
            ctx.fill(CGRect(x: 214, y: 201, width: 7, height: 12))
        }
        ctx.restoreGState()

        fillRoundedRect(ctx, rect: CGRect(x: 74, y: 274, width: 220, height: 16), radius: 5, fill: color(0x21262D), stroke: color(0x30363D), lineWidth: 1)
        let glowCol: UInt32 = (f / 16) % 2 == 0 ? 0x58A6FF : 0xA371F7
        ctx.setFillColor(color(glowCol, alpha: 0.45))
        ctx.fill(CGRect(x: 84, y: 288, width: 200, height: 3))

        let bx: CGFloat = 362, by: CGFloat = 148
        let botBob = CGFloat(sin(p * 2.0 * Double.pi) * 2.5)
        ctx.saveGState()
        ctx.setStrokeColor(color(0x58A6FF))
        ctx.setLineWidth(2.2)
        ctx.move(to: CGPoint(x: bx + 26, y: by - 12 + botBob))
        ctx.addLine(to: CGPoint(x: bx + 26, y: by + botBob))
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setFillColor(color(0x39D353))
        ctx.fillEllipse(in: CGRect(x: bx + 22.5, y: by - 16 + botBob, width: 7, height: 7))
        fillRoundedRect(ctx, rect: CGRect(x: bx, y: by + botBob, width: 52, height: 38), radius: 10, fill: color(0x1E293B), stroke: color(0x58A6FF), lineWidth: 1.8)
        fillRoundedRect(ctx, rect: CGRect(x: bx + 7, y: by + 8 + botBob, width: 38, height: 22), radius: 6, fill: color(0x090D16))
        if f >= 28 && f <= 31 {
            ctx.setFillColor(color(0x38BDF8))
            ctx.fill(CGRect(x: bx + 14, y: by + 18 + botBob, width: 8, height: 2))
            ctx.fill(CGRect(x: bx + 30, y: by + 18 + botBob, width: 8, height: 2))
        } else {
            ctx.setFillColor(color(0x38BDF8))
            ctx.fillEllipse(in: CGRect(x: bx + 14, y: by + 15 + botBob, width: 8, height: 8))
            ctx.fillEllipse(in: CGRect(x: bx + 30, y: by + 15 + botBob, width: 8, height: 8))
        }

        let mx: CGFloat = 362, my: CGFloat = 234
        ctx.saveGState()
        ctx.setStrokeColor(color(0xF78166))
        ctx.setLineWidth(4.5)
        ctx.strokeEllipse(in: CGRect(x: mx + 34, y: my + 12, width: 20, height: 24))
        ctx.restoreGState()
        fillRoundedRect(ctx, rect: CGRect(x: mx, y: my, width: 44, height: 48), radius: 8, fill: color(0xF78166), stroke: color(0xFFA657), lineWidth: 1.5)
        ctx.setFillColor(color(0x3E2723))
        ctx.fillEllipse(in: CGRect(x: mx + 4, y: my + 3, width: 36, height: 8))

        for sIdx in 0..<3 {
            let sxBase = mx + 12 + CGFloat(sIdx) * 10
            let phase = p * 2.0 * Double.pi + Double(sIdx) * 2.1
            ctx.saveGState()
            ctx.setStrokeColor(color(t.isDark ? 0xC9D1D9 : 0x64748B, alpha: 0.52))
            ctx.setLineWidth(2.4)
            ctx.setLineCap(.round)
            ctx.beginPath()
            for step in 0...12 {
                let t = Double(step) / 12.0
                let sy = my - 6 - CGFloat(t * 28.0)
                let sx = sxBase + CGFloat(sin(phase + t * 5.0) * 4.5)
                if step == 0 { ctx.move(to: CGPoint(x: sx, y: sy)) }
                else { ctx.addLine(to: CGPoint(x: sx, y: sy)) }
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        drawText(ctx, caption, x: 230, y: 312, size: 12.5, mono: true, color: color(t.textMuted), align: "center", bold: true)

        ctx.restoreGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.setStrokeColor(color(t.border))
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        frames.append(makeRenderedFrame(ctx: ctx))
    }

    saveOptimizedGIF(frames: frames, width: W, height: H, url: modeOutDir.appendingPathComponent("coder-desk.gif"), baseDelayCs: baseDelayCs)
}

// =========================================================================
// 4. ENGINEERING FIELD NOTES GIF
// =========================================================================
func drawNoteIcon(_ ctx: CGContext, kind: String, cx: CGFloat, cy: CGFloat, col: UInt32, phase: Double) {
    let pulse = CGFloat(0.5 + 0.5 * sin(phase * 2.0 * Double.pi))
    ctx.setFillColor(color(col, alpha: 0.10 + 0.05 * pulse))
    ctx.fillEllipse(in: CGRect(x: cx - 38, y: cy - 38, width: 76, height: 76))
    ctx.setStrokeColor(color(col, alpha: 0.35 + 0.20 * pulse))
    ctx.setLineWidth(1.5)
    ctx.strokeEllipse(in: CGRect(x: cx - 38, y: cy - 38, width: 76, height: 76))

    ctx.saveGState()
    ctx.setStrokeColor(color(col))
    ctx.setFillColor(color(col))
    ctx.setLineWidth(2.6)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    if kind == "gauge" {
        ctx.addArc(center: CGPoint(x: cx, y: cy + 6), radius: 18, startAngle: CGFloat.pi * 1.05, endAngle: CGFloat.pi * 1.95, clockwise: false)
        ctx.strokePath()
        ctx.move(to: CGPoint(x: cx, y: cy + 6))
        ctx.addLine(to: CGPoint(x: cx + 10, y: cy - 8))
        ctx.strokePath()
        ctx.fillEllipse(in: CGRect(x: cx - 3.5, y: cy + 2.5, width: 7, height: 7))
    } else if kind == "shield" {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: cy - 18))
        ctx.addLine(to: CGPoint(x: cx + 15, y: cy - 12))
        ctx.addLine(to: CGPoint(x: cx + 15, y: cy + 1))
        ctx.addQuadCurve(to: CGPoint(x: cx, y: cy + 19), control: CGPoint(x: cx + 13, y: cy + 13))
        ctx.addQuadCurve(to: CGPoint(x: cx - 15, y: cy + 1), control: CGPoint(x: cx - 13, y: cy + 13))
        ctx.addLine(to: CGPoint(x: cx - 15, y: cy - 12))
        ctx.closePath()
        ctx.strokePath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 6, y: cy + 1))
        ctx.addLine(to: CGPoint(x: cx - 1, y: cy + 6))
        ctx.addLine(to: CGPoint(x: cx + 7, y: cy - 5))
        ctx.strokePath()
    } else if kind == "layers" {
        let drawDiamond: (CGFloat) -> Void = { dy in
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx, y: cy + dy - 7))
            ctx.addLine(to: CGPoint(x: cx + 17, y: cy + dy))
            ctx.addLine(to: CGPoint(x: cx, y: cy + dy + 7))
            ctx.addLine(to: CGPoint(x: cx - 17, y: cy + dy))
            ctx.closePath()
            ctx.strokePath()
        }
        drawDiamond(-8)
        ctx.move(to: CGPoint(x: cx - 17, y: cy + 2)); ctx.addLine(to: CGPoint(x: cx, y: cy + 9)); ctx.addLine(to: CGPoint(x: cx + 17, y: cy + 2)); ctx.strokePath()
        ctx.move(to: CGPoint(x: cx - 17, y: cy + 10)); ctx.addLine(to: CGPoint(x: cx, y: cy + 17)); ctx.addLine(to: CGPoint(x: cx + 17, y: cy + 10)); ctx.strokePath()
    } else {
        ctx.strokeEllipse(in: CGRect(x: cx - 17, y: cy - 17, width: 34, height: 34))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 7, y: cy + 7))
        ctx.addLine(to: CGPoint(x: cx - 2, y: cy - 2))
        ctx.addLine(to: CGPoint(x: cx + 7, y: cy - 7))
        ctx.addLine(to: CGPoint(x: cx + 2, y: cy + 2))
        ctx.closePath()
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func renderEngineeringNotesGIF(mode: String, t: ThemePalette, modeOutDir: URL) {
    let notesCfg = config["engineeringNotes"] as? [String: Any] ?? [:]
    let leftTitle = notesCfg["headerLabel"] as? String ?? "// field-notes.log"
    let rightLabel = notesCfg["headerRight"] as? String ?? "lessons from building"
    let rawItems = notesCfg["items"] as? [[String: Any]] ?? []
    let colorKey = t.isDark ? "colorDark" : "colorLight"

    struct NoteItem {
        let num: String
        let title: String
        let summary: String
        let sub: String
        let icon: String
        let col: UInt32
    }

    let items: [NoteItem] = rawItems.isEmpty
        ? [NoteItem(num: "01", title: "Measure First", summary: "Telemetry settles arguments faster than intuition.", sub: "Logs and traces before tuning.", icon: "gauge", col: t.blue)]
        : rawItems.map {
            NoteItem(
                num: $0["num"] as? String ?? "01",
                title: $0["title"] as? String ?? "",
                summary: $0["summary"] as? String ?? "",
                sub: $0["sub"] as? String ?? "",
                icon: $0["icon"] as? String ?? "gauge",
                col: parseHex(($0[colorKey] ?? $0["color"]) as? String ?? "#58A6FF")
            )
        }

    let W = 1200, H = 186
    let framesPerItem = 26
    let transFrames = 6
    let totalFrames = max(26, items.count * framesPerItem)
    let baseDelayCs = 7
    var frames: [RenderedFrame] = []

    for f in 0..<totalFrames {
        let p = Double(f) / Double(totalFrames)
        let curIdx = (f / framesPerItem) % items.count
        let nextIdx = (curIdx + 1) % items.count
        let localF = f % framesPerItem
        let slideT: CGFloat = localF >= (framesPerItem - transFrames)
            ? easeOutCubic(CGFloat(localF - (framesPerItem - transFrames)) / CGFloat(transFrames))
            : 0.0

        let activeItem = items[curIdx]
        let ctx = makeContext(width: W, height: H)
        let cardRect = CGRect(x: 2, y: 2, width: CGFloat(W - 4), height: CGFloat(H - 4))

        ctx.saveGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.clip()

        ctx.setFillColor(color(t.bg))
        ctx.fill(cardRect)

        for gy in stride(from: 20, to: H - 14, by: 24) {
            for gx in stride(from: 24, to: W - 16, by: 24) {
                ctx.setFillColor(color(t.gridDot, alpha: t.isDark ? 0.42 : 0.55))
                ctx.fillEllipse(in: CGRect(x: CGFloat(gx), y: CGFloat(gy), width: 1.8, height: 1.8))
            }
        }

        // Left accent rail
        ctx.setFillColor(color(activeItem.col))
        ctx.fill(CGRect(x: 2, y: 2, width: 6, height: CGFloat(H - 4)))

        // Top header bar
        fillRoundedRect(ctx, rect: CGRect(x: 28, y: 18, width: 196, height: 26), radius: 13, fill: color(t.surface), stroke: color(t.border), lineWidth: 1.2)
        ctx.setFillColor(color(activeItem.col))
        ctx.fillEllipse(in: CGRect(x: 40, y: 26.5, width: 9, height: 9))
        drawText(ctx, leftTitle, x: 56, y: 36, size: 12.5, mono: true, color: color(t.textBody), bold: true)

        drawText(ctx, rightLabel, x: 242, y: 36, size: 12.5, mono: true, color: color(t.textMuted), bold: false)

        // Step selector pills top-right
        let pillW: CGFloat = 38, pillGap: CGFloat = 8
        let rightEdge = CGFloat(W - 28)
        for (idx, item) in items.enumerated() {
            let px = rightEdge - CGFloat(items.count - idx) * (pillW + pillGap) + pillGap
            let isLit = (idx == curIdx)
            fillRoundedRect(
                ctx,
                rect: CGRect(x: px, y: 18, width: pillW, height: 26),
                radius: 8,
                fill: color(isLit ? t.surfaceAlt : t.surface),
                stroke: color(isLit ? item.col : t.border),
                lineWidth: isLit ? 1.8 : 1.2
            )
            drawText(ctx, item.num, x: px + pillW / 2, y: 35.5, size: 12, mono: true, color: color(isLit ? item.col : t.textMuted), align: "center", bold: true)
        }

        // Content viewport clip for crisp vertical slide transition
        let viewport = CGRect(x: 28, y: 54, width: CGFloat(W - 56), height: 118)
        ctx.saveGState()
        ctx.clip(to: viewport)

        let drawNote: (Int, CGFloat) -> Void = { idx, yOff in
            let item = items[idx]
            drawNoteIcon(ctx, kind: item.icon, cx: 92, cy: 112 + yOff, col: item.col, phase: p)

            let badgeRect = CGRect(x: 158, y: 74 + yOff, width: 72, height: 24)
            fillRoundedRect(ctx, rect: badgeRect, radius: 7, fill: color(t.surface), stroke: color(item.col, alpha: 0.7), lineWidth: 1.2)
            drawText(ctx, "NOTE \(item.num)", x: 194, y: 90.5 + yOff, size: 11.5, mono: true, color: color(item.col), align: "center", bold: true)

            drawText(ctx, item.title, x: 244, y: 94 + yOff, size: 24, mono: false, color: color(t.textPrimary), bold: true)
            drawText(ctx, item.summary, x: 158, y: 128 + yOff, size: 18, mono: false, color: color(t.textBody), bold: true)
            drawText(ctx, item.sub, x: 158, y: 154 + yOff, size: 13.5, mono: true, color: color(t.textMuted), bold: false)
        }

        if slideT == 0 {
            drawNote(curIdx, 0)
        } else {
            drawNote(curIdx, -118.0 * slideT)
            drawNote(nextIdx, 118.0 * (1.0 - slideT))
        }
        ctx.restoreGState()

        // Bottom continuous progress rail
        ctx.setFillColor(color(t.surface))
        ctx.fill(CGRect(x: 2, y: CGFloat(H - 6), width: CGFloat(W - 4), height: 4))
        let itemProg = (CGFloat(curIdx) + (CGFloat(localF) + 1.0) / CGFloat(framesPerItem)) / CGFloat(items.count)
        ctx.setFillColor(color(activeItem.col, alpha: 0.85))
        ctx.fill(CGRect(x: 2, y: CGFloat(H - 6), width: CGFloat(W - 4) * itemProg, height: 4))

        ctx.restoreGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.setStrokeColor(color(t.border))
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        frames.append(makeRenderedFrame(ctx: ctx))
    }

    saveOptimizedGIF(frames: frames, width: W, height: H, url: modeOutDir.appendingPathComponent("engineering-notes.gif"), baseDelayCs: baseDelayCs)
}

// =========================================================================
// 5. FOOTER GIF
// =========================================================================
func renderFooterGIF(mode: String, t: ThemePalette, modeOutDir: URL) {
    let footerCfg = config["footer"] as? [String: Any] ?? [:]
    let footerText = footerCfg["text"] as? String ?? "Keep building. Stay curious."

    let W = 1200, H = 104
    let totalFrames = 48
    let baseDelayCs = 7
    var frames: [RenderedFrame] = []

    for f in 0..<totalFrames {
        let phase = (Double(f) / Double(totalFrames)) * 2.0 * Double.pi
        let ctx = makeContext(width: W, height: H)
        let cardRect = CGRect(x: 2, y: 2, width: CGFloat(W - 4), height: CGFloat(H - 4))

        ctx.saveGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.clip()

        ctx.setFillColor(color(t.bg))
        ctx.fill(cardRect)

        let drawWave: (Double, Double, Double, UInt32, CGFloat) -> Void = { freq, amp, offset, hex, alpha in
            ctx.saveGState()
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: CGFloat(H)))
            for x in stride(from: 0, through: W, by: 16) {
                let norm = Double(x) / Double(W)
                let y = 70.0 + sin(norm * 2.0 * Double.pi * freq + phase + offset) * amp
                ctx.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y)))
            }
            ctx.addLine(to: CGPoint(x: CGFloat(W), y: CGFloat(H)))
            ctx.closePath()
            ctx.setFillColor(color(hex, alpha: alpha))
            ctx.fillPath()

            ctx.beginPath()
            for x in stride(from: 0, through: W, by: 16) {
                let norm = Double(x) / Double(W)
                let y = 70.0 + sin(norm * 2.0 * Double.pi * freq + phase + offset) * amp
                if x == 0 { ctx.move(to: CGPoint(x: CGFloat(x), y: CGFloat(y))) }
                else { ctx.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y))) }
            }
            ctx.setStrokeColor(color(hex, alpha: min(1.0, alpha * 3.0)))
            ctx.setLineWidth(2.0)
            ctx.strokePath()
            ctx.restoreGState()
        }

        drawWave(2.0, 12.0, 0.0, t.blue, t.isDark ? 0.16 : 0.12)
        drawWave(3.0, 9.0, 1.9, t.green, t.isDark ? 0.14 : 0.10)
        drawWave(2.0, 10.0, 3.8, t.purple, t.isDark ? 0.14 : 0.10)

        drawText(ctx, footerText, x: 600, y: 44, size: 17.5, mono: true, color: color(t.textPrimary), align: "center", bold: true)

        ctx.restoreGState()
        addRoundedPath(ctx, rect: cardRect, radius: 18)
        ctx.setStrokeColor(color(t.border))
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        frames.append(makeRenderedFrame(ctx: ctx))
    }

    saveOptimizedGIF(frames: frames, width: W, height: H, url: modeOutDir.appendingPathComponent("footer.gif"), baseDelayCs: baseDelayCs)
}

for mode in ["dark", "light"] {
    let modeOutDir = outDir.appendingPathComponent(mode)
    try? FileManager.default.createDirectory(at: modeOutDir, withIntermediateDirectories: true)
    let t = loadTheme(mode: mode)
    if onlyTarget == "all" || onlyTarget == "hero" { renderHeroGIF(mode: mode, t: t, modeOutDir: modeOutDir) }
    if onlyTarget == "all" || onlyTarget == "radar" { renderAgentRadarGIF(mode: mode, t: t, modeOutDir: modeOutDir) }
    if onlyTarget == "all" || onlyTarget == "desk" { renderCoderDeskGIF(mode: mode, t: t, modeOutDir: modeOutDir) }
    if onlyTarget == "all" || onlyTarget == "notes" { renderEngineeringNotesGIF(mode: mode, t: t, modeOutDir: modeOutDir) }
    if onlyTarget == "all" || onlyTarget == "footer" { renderFooterGIF(mode: mode, t: t, modeOutDir: modeOutDir) }
}
