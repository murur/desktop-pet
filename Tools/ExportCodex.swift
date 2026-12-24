import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
private enum ExportCodex {
    private static let rows = 17
    private static let columns = 8
    private static let cellWidth = 192
    private static let cellHeight = 208

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 3 else {
            fail("Usage: ExportCodex <source.png> <output.png>")
        }
        do {
            let art = try PetArt(imageAt: URL(fileURLWithPath: arguments[1]))
            try render(art, to: URL(fileURLWithPath: arguments[2]))
        } catch {
            fail("Could not export Codex pet atlas: \(error.localizedDescription)")
        }
    }

    private static func render(_ art: PetArt, to output: URL) throws {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let atlas = CGContext(
                  data: nil, width: columns * cellWidth, height: rows * cellHeight,
                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            throw CocoaError(.featureUnsupported)
        }

        atlas.clear(CGRect(x: 0, y: 0, width: atlas.width, height: atlas.height))
        let canvas = CGRect(x: 0, y: 0, width: cellWidth, height: cellHeight)
        for row in 0..<rows {
            let usedColumns = row == 9 || row == 10 ? Array(0..<columns) : Array(0..<4)
            for column in row == 0 ? usedColumns + [6] : usedColumns {
                atlas.saveGState()
                atlas.translateBy(x: CGFloat(column * cellWidth), y: CGFloat((rows - row - 1) * cellHeight))
                atlas.clip(to: canvas)
                art.drawCodexFrame(in: atlas, canvas: canvas, row: row, column: column)
                atlas.restoreGState()
            }
        }

        guard let image = atlas.makeImage(),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
}
