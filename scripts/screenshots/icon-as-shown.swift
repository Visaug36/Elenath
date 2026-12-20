// Draws Elenath's icon as macOS shows it in Finder and the Dock: the image the system hands out for the app
// (NSWorkspace, which asks IconServices), not the artwork it was made from. macOS 26 and later can put an icon
// that doesn't follow their shape into a grey square ("boxed"); these images show whether ours is. Each has the
// icon at 256, 64 and 32 points, on the look's window background and on mid grey, where a pale or dark box
// stands out. Used by capture.sh.
//
//   icon-as-shown <Elenath.app> <icon-shown-night.png> <icon-shown-dawn.png>
import AppKit

guard CommandLine.arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: icon-as-shown <app> <night.png> <dawn.png>\n".utf8))
    exit(2)
}
let icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])

func color(_ hex: UInt32) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Writes the icon drawn in `appearance` to a PNG at `path`; false when it can't.
func render(_ appearance: NSAppearance.Name, background: NSColor, to path: String) -> Bool {
    let sizes: [CGFloat] = [256, 64, 32]
    let margin: CGFloat = 24
    let panel = margin + sizes.reduce(0) { $0 + $1 + margin }
    let height = sizes[0] + margin * 2
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(panel * 2), pixelsHigh: Int(height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: rep),
        let look = NSAppearance(named: appearance)
    else { return false }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    look.performAsCurrentDrawingAppearance {
        for (index, fill) in [background, NSColor(white: 0.5, alpha: 1)].enumerated() {
            let left = CGFloat(index) * panel
            fill.setFill()
            NSRect(x: left, y: 0, width: panel, height: height).fill()
            var x = left + margin
            for size in sizes {
                icon.draw(in: NSRect(x: x, y: margin + (sizes[0] - size) / 2, width: size, height: size))
                x += size + margin
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else { return false }
    return FileManager.default.createFile(atPath: path, contents: png)
}

// The window backgrounds of Night and Dawn (BackgroundWindow in docs/DESIGN.md).
let night = render(.darkAqua, background: color(0x141B2E), to: CommandLine.arguments[2])
let dawn = render(.aqua, background: color(0xFBF6EA), to: CommandLine.arguments[3])
exit(night && dawn ? 0 : 1)
