import AppKit
import CoreText
import Foundation

// Generic exporter for all non-empty glyphs exposed by macOS's installed
// AppleColorEmoji font. Contains no puzzle/challenge data.

let fileManager = FileManager.default
let outputDirectory = URL(fileURLWithPath: "output", isDirectory: true)
let glyphsDirectory = outputDirectory.appendingPathComponent("glyphs", isDirectory: true)
try fileManager.createDirectory(at: glyphsDirectory, withIntermediateDirectories: true)

let summaryURL = outputDirectory.appendingPathComponent("export-summary.txt")
let indexURL = outputDirectory.appendingPathComponent("glyph-index.tsv")
var summaryLines: [String] = []

func log(_ line: String) {
    print(line)
    summaryLines.append(line)
}

func fail(_ message: String) -> Never {
    log("ERROR: \(message)")
    try? summaryLines.joined(separator: "\n").write(to: summaryURL, atomically: true, encoding: .utf8)
    exit(1)
}

func sanitizeFilename(_ name: String) -> String {
    let disallowed = CharacterSet(charactersIn: "/:\\?%*|\"<>")
    let cleaned = name.unicodeScalars.map { scalar -> String in
        if disallowed.contains(scalar) || scalar.value < 32 {
            return "_"
        }
        return String(scalar)
    }.joined()
    return cleaned.isEmpty ? "unnamed" : cleaned
}

func makeBitmapContext(width: Int, height: Int) -> CGContext? {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    return CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
}

log("APPLE COLOR EMOJI FULL GLYPH EXPORTER")
log("=====================================")
log("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")

let fontSize: CGFloat = 160.0
let availableNames = (CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? []
let font: CTFont
if let matchedName = availableNames.first(where: {
    $0.caseInsensitiveCompare("AppleColorEmoji") == .orderedSame
}) {
    font = CTFontCreateWithName(matchedName as CFString, fontSize, nil)
} else {
    let directFont = CTFontCreateWithName("AppleColorEmoji" as CFString, fontSize, nil)
    let directPS = CTFontCopyPostScriptName(directFont) as String
    if directPS.caseInsensitiveCompare("AppleColorEmoji") == .orderedSame {
        log("Note: AppleColorEmoji was missing from CTFontManagerCopyAvailablePostScriptNames(), resolved directly.")
        font = directFont
    } else {
        let ttcURL = URL(fileURLWithPath: "/System/Library/Fonts/Apple Color Emoji.ttc")
        if let descs = CTFontManagerCreateFontDescriptorsFromURL(ttcURL as CFURL) as? [CTFontDescriptor],
           let firstDesc = descs.first {
            log("Note: Resolved font from /System/Library/Fonts/Apple Color Emoji.ttc.")
            font = CTFontCreateWithFontDescriptor(firstDesc, fontSize, nil)
        } else {
            fail("AppleColorEmoji font could not be resolved via Core Text.")
        }
    }
}

let cgFont = CTFontCopyGraphicsFont(font, nil)
let glyphCount = CTFontGetGlyphCount(font)
let ascent = CTFontGetAscent(font)
let descent = CTFontGetDescent(font)
let versionName = (CTFontCopyName(font, kCTFontVersionNameKey) as String?) ?? "unknown"
let coreTextVersion = String(format: "0x%08X", CTGetCoreTextVersion())

log("PostScript name: \(CTFontCopyPostScriptName(font) as String)")
log("Version name: \(versionName)")
log("CoreText framework version: \(coreTextVersion)")
log("Font size: \(fontSize) pt | ascent: \(ascent) | descent: \(descent)")
log("Total glyph slots in font: \(glyphCount)")

let defaultSize = 208
guard let defaultContext = makeBitmapContext(width: defaultSize, height: defaultSize) else {
    fail("Could not create default bitmap context.")
}

var indexLines: [String] = [
    "gid\traw_name\tfilename\tcanvas_px\torigin_x\torigin_y\tbbox_x\tbbox_y\tbbox_w\tbbox_h\tadvance"
]
var usedFilenames = Set<String>()
var exportedCount = 0
var skippedEmptyBbox = 0
var skippedBlankAlpha = 0
var sampleEntries: [(String, CGImage)] = []

for gid in 0..<glyphCount {
    autoreleasepool {
        var glyph = CGGlyph(gid)
        var bbox = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, &bbox, 1)

        if bbox.isNull || bbox.isEmpty
            || !bbox.width.isFinite || !bbox.height.isFinite
            || !bbox.minX.isFinite || !bbox.minY.isFinite
            || bbox.width <= 0.5 || bbox.height <= 0.5
            || bbox.width > 4096 || bbox.height > 4096 {
            skippedEmptyBbox += 1
            return
        }

        var advance = CGSize.zero
        let totalAdvance = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)

        let needed = Int(ceil(max(bbox.width, bbox.height))) + 24
        let canvasSize = max(defaultSize, needed)
        let context: CGContext
        if canvasSize == defaultSize {
            context = defaultContext
        } else {
            guard let largeCtx = makeBitmapContext(width: canvasSize, height: canvasSize) else {
                fail("Could not allocate \(canvasSize)x\(canvasSize) context for gid \(gid).")
            }
            context = largeCtx
        }

        context.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))
        var origin = CGPoint(
            x: (CGFloat(canvasSize) - bbox.width) / 2.0 - bbox.minX,
            y: (CGFloat(canvasSize) - bbox.height) / 2.0 - bbox.minY
        )
        CTFontDrawGlyphs(font, &glyph, &origin, 1, context)

        // Verify at least one non-transparent pixel was drawn
        var hasInk = false
        if let dataPtr = context.data {
            let byteCount = canvasSize * canvasSize * 4
            let buffer = dataPtr.bindMemory(to: UInt8.self, capacity: byteCount)
            var idx = 3
            while idx < byteCount {
                if buffer[idx] > 0 {
                    hasInk = true
                    break
                }
                idx += 4
            }
        }
        if !hasInk {
            skippedBlankAlpha += 1
            return
        }

        guard let cgImage = context.makeImage() else {
            fail("Failed to create CGImage for gid \(gid).")
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            fail("Failed to encode PNG for gid \(gid).")
        }

        let rawName = (cgFont.name(for: glyph) as String?) ?? String(format: "gid_%05ld", gid)
        var baseName = sanitizeFilename(rawName)
        if usedFilenames.contains(baseName) {
            baseName = "\(baseName)__gid\(gid)"
        }
        usedFilenames.insert(baseName)
        let filename = "\(baseName).png"

        let outURL = glyphsDirectory.appendingPathComponent(filename)
        do {
            try pngData.write(to: outURL)
        } catch {
            fail("Failed writing \(filename): \(error.localizedDescription)")
        }
        exportedCount += 1

        if sampleEntries.count < 25 {
            sampleEntries.append((baseName, cgImage))
        }

        let metrics = String(
            format: "%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f",
            Double(origin.x), Double(origin.y),
            Double(bbox.minX), Double(bbox.minY), Double(bbox.width), Double(bbox.height), totalAdvance
        )
        let line = "\(gid)\t\(rawName)\t\(filename)\t\(canvasSize)\t\(metrics)"
        indexLines.append(line)
    }
}

try indexLines.joined(separator: "\n").write(to: indexURL, atomically: true, encoding: .utf8)

// Write a compact 5x5 preview sheet of the first 25 exported glyphs
if !sampleEntries.isEmpty {
    let cols = 5
    let rows = (sampleEntries.count + cols - 1) / cols
    let cell = 128
    if let sheetCtx = makeBitmapContext(width: cols * cell, height: rows * cell) {
        sheetCtx.clear(CGRect(x: 0, y: 0, width: cols * cell, height: rows * cell))
        for (idx, item) in sampleEntries.enumerated() {
            let r = idx / cols
            let c = idx % cols
            let x = CGFloat(c * cell + 8)
            let y = CGFloat((rows - 1 - r) * cell + 8)
            sheetCtx.draw(item.1, in: CGRect(x: x, y: y, width: CGFloat(cell - 16), height: CGFloat(cell - 16)))
        }
        if let sheetImg = sheetCtx.makeImage(),
           let sheetPng = NSBitmapImageRep(cgImage: sheetImg).representation(using: .png, properties: [:]) {
            try sheetPng.write(to: outputDirectory.appendingPathComponent("export-sample-grid.png"))
        }
    }
}

log("Exported non-empty glyphs: \(exportedCount)")
log("Skipped empty bbox: \(skippedEmptyBbox)")
log("Skipped blank alpha: \(skippedBlankAlpha)")
log("Index file: \(indexURL.path)")
log("Glyph directory: \(glyphsDirectory.path)")
try summaryLines.joined(separator: "\n").write(to: summaryURL, atomically: true, encoding: .utf8)
