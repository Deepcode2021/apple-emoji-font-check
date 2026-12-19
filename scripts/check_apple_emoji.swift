import AppKit
import CoreText
import Foundation

// This diagnostic intentionally checks the runner's installed Apple font.
// It does not download or redistribute the font file.

let fileManager = FileManager.default
let outputDirectory = URL(fileURLWithPath: "output", isDirectory: true)
try fileManager.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
let reportURL = outputDirectory.appendingPathComponent("font-report.txt")
var report: [String] = []

func log(_ line: String) {
    print(line)
    report.append(line)
}

func fail(_ message: String) -> Never {
    log("ERROR: \(message)")
    try? report.joined(separator: "\n").write(to: reportURL, atomically: true, encoding: .utf8)
    exit(1)
}

log("APPLE COLOR EMOJI DIAGNOSTIC")
log("============================")

let processInfo = ProcessInfo.processInfo
log("macOS: \(processInfo.operatingSystemVersionString)")

let availableNames = (CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? []
let targetFontSize: CGFloat = 160
let font: CTFont
if let matchedName = availableNames.first(where: {
    $0.caseInsensitiveCompare("AppleColorEmoji") == .orderedSame
}) {
    font = CTFontCreateWithName(matchedName as CFString, targetFontSize, nil)
} else {
    let directFont = CTFontCreateWithName("AppleColorEmoji" as CFString, targetFontSize, nil)
    let directPS = CTFontCopyPostScriptName(directFont) as String
    if directPS.caseInsensitiveCompare("AppleColorEmoji") == .orderedSame {
        log("Note: AppleColorEmoji was missing from CTFontManagerCopyAvailablePostScriptNames(), resolved directly.")
        font = directFont
    } else {
        let ttcURL = URL(fileURLWithPath: "/System/Library/Fonts/Apple Color Emoji.ttc")
        if let descs = CTFontManagerCreateFontDescriptorsFromURL(ttcURL as CFURL) as? [CTFontDescriptor],
           let firstDesc = descs.first {
            log("Note: Resolved font from /System/Library/Fonts/Apple Color Emoji.ttc.")
            font = CTFontCreateWithFontDescriptor(firstDesc, targetFontSize, nil)
        } else {
            log("AppleColorEmoji PostScript font name was not found in Core Text's available-font list.")
            let candidates = availableNames.filter { $0.localizedCaseInsensitiveContains("emoji") }
            log("Other font names containing 'emoji': \(candidates.isEmpty ? "none" : candidates.joined(separator: ", "))")
            fail("Apple Color Emoji is not available on this runner.")
        }
    }
}

let actualPostScriptName = CTFontCopyPostScriptName(font) as String
let familyName = CTFontCopyFamilyName(font) as String
let fullName = CTFontCopyFullName(font) as String
let versionName = (CTFontCopyName(font, kCTFontVersionNameKey) as String?) ?? "not exposed by Core Text"
let coreTextVersion = String(format: "0x%08X", CTGetCoreTextVersion())
let fontURL = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL

log("PostScript name: \(actualPostScriptName)")
log("Family name: \(familyName)")
log("Full name: \(fullName)")
log("Version name: \(versionName)")
log("CoreText framework version: \(coreTextVersion)")
log("Font file URL: \(fontURL?.path ?? "not exposed by Core Text")")

// Draw several samples with Core Text, macOS's native text-rendering system.
// The complex samples are visual diagnostics, not a claim that every sequence
// is supported. Step 2 will perform a separate coverage and matching audit.
let samples: [(String, String)] = [
    ("Grinning face", "😀"),
    ("Nose", "👃"),
    ("Medium skin tone judge", "👩🏽‍⚖️"),
    ("Mixed-tone handshake", "🫱🏻‍🫲🏿")
]

let canvasWidth = 900
let canvasHeight = 440
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil,
    width: canvasWidth,
    height: canvasHeight,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fail("Could not create a bitmap context for the emoji preview.")
}

context.clear(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
let titleFont = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
let emojiFont = CTFontCreateWithName(actualPostScriptName as CFString, 112, nil)

for (index, sample) in samples.enumerated() {
    let baseline = CGFloat(canvasHeight - 105 - index * 105)
    let titleAttributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): titleFont,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.15, alpha: 1.0)
    ]
    let emojiAttributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): emojiFont
    ]
    let titleLine = CTLineCreateWithAttributedString(
        NSAttributedString(string: sample.0, attributes: titleAttributes)
    )
    let emojiLine = CTLineCreateWithAttributedString(
        NSAttributedString(string: sample.1, attributes: emojiAttributes)
    )
    context.textPosition = CGPoint(x: 24, y: baseline + 18)
    CTLineDraw(titleLine, context)
    context.textPosition = CGPoint(x: 390, y: baseline - 8)
    CTLineDraw(emojiLine, context)
    log("Preview sample \(index + 1): \(sample.0) = \(sample.1)")
}

guard let cgImage = context.makeImage() else {
    fail("Could not create the PNG preview image.")
}
let bitmap = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fail("Could not encode the emoji preview as PNG.")
}
let previewURL = outputDirectory.appendingPathComponent("apple-emoji-smoke-test.png")
try pngData.write(to: previewURL)

log("Preview image: \(previewURL.path)")
log("RESULT: Apple Color Emoji was located and a native-rendering preview was created.")
log("Note: This diagnostic does not establish Unicode Emoji 17.0 coverage. That requires checking the actual reference glyphs/sequences in the next stage.")
try report.joined(separator: "\n").write(to: reportURL, atomically: true, encoding: .utf8)
