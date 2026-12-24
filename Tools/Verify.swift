import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct VerifyPet {
    static let width = 324
    static let height = 368
    static let canvas = CGRect(x: 0, y: 0, width: 162, height: 184)
    static let color = CGColorSpace(name: CGColorSpace.sRGB)!
    static let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

    static func render(_ art: PetArt, _ motion: PetMotion, _ phase: Double, _ direction: CGFloat) -> CGContext {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: color, bitmapInfo: info)!
        context.scaleBy(x: 2, y: 2)
        art.draw(in: context, canvas: canvas, motion: motion, phase: phase, direction: direction)
        return context
    }

    static func measure(_ context: CGContext) -> (left: Int, right: Int, top: Int, bottom: Int) {
        let p = context.data!.assumingMemoryBound(to: UInt8.self)
        var result = (left: width, right: 0, top: height, bottom: 0)
        for y in 0..<height {
            for x in 0..<width where p[(y * width + x) * 4 + 3] > 32 {
                result = (min(x, result.left), max(x, result.right), min(y, result.top), max(y, result.bottom))
            }
        }
        return result
    }

    static func signature(_ context: CGContext) -> UInt64 {
        let bytes = UnsafeRawBufferPointer(start: context.data!, count: width * height * 4)
        return bytes.reduce(UInt64(1_469_598_103_934_665_603)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    static func main() throws {
        let art = try PetArt(imageAt: URL(fileURLWithPath: CommandLine.arguments[1]))
        let contactSheet = CGContext(data: nil, width: 162 * 6, height: 184 * 7, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: color, bitmapInfo: info)!
        let panels: [[Double]] = [
            [0, 0.25, 0.5, 0.64, 0.66, 0.90], [0, 0.125, 0.25, 0.5, 0.75, 0.88],
            [0, 0.125, 0.25, 0.5, 0.75, 0.88], [0, 0.25, 0.40, 0.45, 0.62, 0.85],
            [0, 0.19, 0.31, 0.48, 0.65, 0.83], [0, 0.21, 0.48, 0.64, 0.82, 0.92],
            [0, 0.12, 0.24, 0.51, 0.73, 0.86],
        ]
        for (index, motion) in PetMotion.allCases.enumerated() {
            var distinct = Set<UInt64>()
            var observedGround = Set<Int>()
            let directions: [CGFloat] = motion == .walk || motion == .run ? [-1, 1] : [1]
            for direction in directions {
                let start = measure(render(art, motion, 0, direction))
                precondition(start == measure(render(art, motion, 1, direction)), "Start/end bounds differ for \(motion)")
                for sample in 0..<60 {
                    let phase = Double(sample) / 60
                    let frame = render(art, motion, phase, direction)
                    let bounds = measure(frame)
                    precondition(bounds.left > 2 && bounds.right < width - 3 && bounds.top > 2 && bounds.bottom < height - 3, "Clipped \(motion) at \(phase): \(bounds)")
                    if motion == .jump {
                        precondition(abs(bounds.bottom - bounds.top - (start.bottom - start.top)) <= 1)
                        precondition(bounds.right - bounds.left == start.right - start.left)
                        precondition(bounds.left == start.left)
                    }
                    observedGround.insert(bounds.bottom)
                    distinct.insert(signature(frame))
                }
            }
            if motion == .jump {
                let base = measure(render(art, .jump, 0, 1))
                let peak = measure(render(art, .jump, 0.48, 1))
                precondition(base.top - peak.top == 58 && base.bottom - peak.bottom == 58)
                let groundFrame = render(art, .jump, 0, 1)
                let peakFrame = render(art, .jump, 0.48, 1)
                let baseline = groundFrame.data!.assumingMemoryBound(to: UInt8.self)
                let elevated = peakFrame.data!.assumingMemoryBound(to: UInt8.self)
                for y in base.top...base.bottom {
                    let row = y * width * 4
                    let raisedRow = (y - 58) * width * 4
                    precondition(memcmp(baseline + row, elevated + raisedRow, width * 4) == 0,
                                 "Jump altered source pixels beyond the exact upward translation")
                }
            } else {
                precondition(observedGround.max()! - observedGround.min()! <= 2, "Bottom alignment shifted: \(motion) \(observedGround)")
            }
            precondition(distinct.count > 10, "No visible motion for \(motion)")
            print("\(motion.title): \(distinct.count) distinct renderings, baseline pixels \(observedGround.min()!)…\(observedGround.max()!)")
            for (column, phase) in panels[index].enumerated() {
                let cell = CGRect(x: column * 162, y: (6 - index) * 184, width: 162, height: 184)
                contactSheet.setFillColor((index + column).isMultiple(of: 2) ? CGColor(gray: 0.18, alpha: 1) : CGColor(gray: 0.93, alpha: 1))
                contactSheet.fill(cell)
                let image = render(art, motion, phase, 1).makeImage()!
                contactSheet.draw(image, in: cell)
            }
        }
        let path = URL(fileURLWithPath: CommandLine.arguments[2])
        let png = CGImageDestinationCreateWithURL(path as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(png, contactSheet.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(png))
    }
}
