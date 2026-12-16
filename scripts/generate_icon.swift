import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private enum IconError: Error, CustomStringConvertible {
    case usage
    case missingSymbol(String)
    case render(Int)
    case write(URL)

    var description: String {
        switch self {
        case .usage: "Usage: swift scripts/generate_icon.swift <out-dir>"
        case .missingSymbol(let name): "Could not load SF Symbol \(name)"
        case .render(let pixels): "Could not render the \(pixels)×\(pixels) icon"
        case .write(let url): "Could not write \(url.path)"
        }
    }
}

private struct IconRendition: Encodable {
    let idiom = "mac"
    let size: String
    let scale: String
    let filename: String

    init(points: Int, scale: Int) {
        size = "\(points)x\(points)"
        self.scale = "\(scale)x"
        filename = "icon_\(size)@\(self.scale).png"
    }
}

private struct IconSet: Encodable {
    struct Info: Encodable {
        let author = "xcode"
        let version = 1
    }

    let images: [IconRendition]
    let info = Info()
}

@MainActor
private func symbol(_ name: String, pointSize: CGFloat) throws -> NSImage {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(configuration) else {
        throw IconError.missingSymbol(name)
    }
    return image
}

@MainActor
private func renderIcon(pixels: Int, wifi: NSImage, arrows: NSImage) throws -> CGImage {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let canvas = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ),
          let gradient = CGGradient(
            colorSpace: colorSpace,
            colorComponents: [0.10, 0.54, 0.94, 1, 0.06, 0.19, 0.44, 1],
            locations: [0, 1], count: 2
          ) else {
        throw IconError.render(pixels)
    }
    let scale = CGFloat(pixels) / 1024
    canvas.scaleBy(x: scale, y: scale)

    let face = CGRect(x: 74, y: 84, width: 876, height: 876)
    let outline = CGPath(roundedRect: face, cornerWidth: 192, cornerHeight: 192, transform: nil)
    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 30 * scale,
                     color: CGColor(gray: 0, alpha: 0.36))
    canvas.addPath(outline)
    canvas.setFillColor(CGColor(gray: 0, alpha: 1))
    canvas.fillPath()
    canvas.restoreGState()

    canvas.saveGState()
    canvas.addPath(outline)
    canvas.clip()
    canvas.drawLinearGradient(gradient, start: CGPoint(x: 190, y: 960),
                              end: CGPoint(x: 850, y: 84),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.restoreGState()

    let badge = CGRect(x: 638, y: 162, width: 246, height: 246)
    canvas.setFillColor(red: 0.28, green: 0.88, blue: 0.84, alpha: 1)
    canvas.fillEllipse(in: badge)
    canvas.setFillColor(red: 0.06, green: 0.25, blue: 0.42, alpha: 1)
    canvas.fillEllipse(in: badge.insetBy(dx: 12, dy: 12))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    defer { NSGraphicsContext.restoreGraphicsState() }
    draw(wifi, width: 570, centeredAt: CGPoint(x: 494, y: 561))
    draw(arrows, width: 142, centeredAt: CGPoint(x: badge.midX, y: badge.midY))

    guard let image = canvas.makeImage() else { throw IconError.render(pixels) }
    return image
}

@MainActor
private func draw(_ image: NSImage, width: CGFloat, centeredAt center: CGPoint) {
    let height = width * image.size.height / image.size.width
    image.draw(in: CGRect(x: center.x - width / 2, y: center.y - height / 2,
                          width: width, height: height))
}

private func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw IconError.write(url)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw IconError.write(url) }
}

@MainActor
private func generateIcons(in directory: URL) throws {
    let wifi = try symbol("wifi", pointSize: 500)
    let arrows = try symbol("arrow.triangle.2.circlepath", pointSize: 150)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    var renditions: [IconRendition] = []
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let rendition = IconRendition(points: points, scale: scale)
            let image = try renderIcon(pixels: points * scale, wifi: wifi, arrows: arrows)
            try writePNG(image, to: directory.appendingPathComponent(rendition.filename))
            renditions.append(rendition)
        }
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    var contents = try encoder.encode(IconSet(images: renditions))
    contents.append(0x0A)
    try contents.write(to: directory.appendingPathComponent("Contents.json"))
}

do {
    guard CommandLine.arguments.count == 2 else { throw IconError.usage }
    try MainActor.assumeIsolated {
        try generateIcons(in: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(EXIT_FAILURE)
}
