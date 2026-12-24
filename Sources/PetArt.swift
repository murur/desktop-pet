import CoreGraphics
import Foundation
import ImageIO

enum PetMotion: Int, CaseIterable {
    case idle, walk, run, cute, jump, doze, look

    var title: String {
        switch self {
        case .idle: return "쉬기"
        case .walk: return "천천히 이동"
        case .run: return "빠르게 이동"
        case .cute: return "귀여운 포즈"
        case .jump: return "기뻐서 뛰기"
        case .doze: return "졸기"
        case .look: return "두리번거리기"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .idle: return 4.7
        case .walk: return 1.15
        case .run: return 0.62
        case .cute: return 2.75
        case .jump: return 1.5
        case .doze: return 3.9
        case .look: return 4.1
        }
    }
}

private struct Pixels {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    static let bitmapInfo = CGBitmapInfo(rawValue:
        CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)

    let width: Int
    let height: Int
    var rgba: [UInt8]

    init(image: CGImage) throws {
        width = image.width
        height = image.height
        rgba = [UInt8](repeating: 0, count: width * height * 4)
        let w = width
        let h = height
        let drewImage = rgba.withUnsafeMutableBytes { data in
            guard let context = CGContext(data: data.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: Self.colorSpace, bitmapInfo: Self.bitmapInfo.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drewImage else { throw PetArtError.unreadableImage }
    }

    func image() throws -> CGImage {
        guard let data = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8,
                                  bitsPerPixel: 32, bytesPerRow: width * 4, space: Self.colorSpace,
                                  bitmapInfo: Self.bitmapInfo, provider: data, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent)
        else { throw PetArtError.unreadableImage }
        return image
    }

    mutating func isolateSticker() throws -> CGRect {
        // Flood only the connected paper around the sticker, keeping its light-colored rim.
        let count = width * height
        var paper = [Bool](repeating: false, count: count)
        var queue: [Int] = []
        queue.reserveCapacity(count)

        func isPaper(_ index: Int) -> Bool {
            let i = 4 * index
            let low = min(rgba[i], rgba[i + 1], rgba[i + 2])
            let high = max(rgba[i], rgba[i + 1], rgba[i + 2])
            return rgba[i + 3] < 8 || (low >= 240 && high - low <= 15)
        }

        func addPaper(_ index: Int) {
            if !paper[index] && isPaper(index) {
                paper[index] = true
                queue.append(index)
            }
        }

        for x in 0..<width {
            addPaper(x)
            addPaper((height - 1) * width + x)
        }
        for y in 0..<height {
            addPaper(y * width)
            addPaper(y * width + width - 1)
        }
        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            if index % width > 0 { addPaper(index - 1) }
            if index % width < width - 1 { addPaper(index + 1) }
            if index >= width { addPaper(index - width) }
            if index < count - width { addPaper(index + width) }
        }

        // Keep the main connected foreground. This discards stray compression pixels on the paper.
        var visited = paper
        var mainComponent: [Int] = []
        for origin in 0..<count where !visited[origin] {
            visited[origin] = true
            queue.removeAll(keepingCapacity: true)
            queue.append(origin)
            head = 0
            while head < queue.count {
                let index = queue[head]
                head += 1
                let x = index % width
                let y = index / width
                for dy in max(-1, -y)...min(1, height - 1 - y) {
                    for dx in max(-1, -x)...min(1, width - 1 - x) {
                        let neighbor = index + dy * width + dx
                        if !visited[neighbor] {
                            visited[neighbor] = true
                            queue.append(neighbor)
                        }
                    }
                }
            }
            if queue.count > mainComponent.count { mainComponent = queue }
        }
        guard !mainComponent.isEmpty else { throw PetArtError.emptyImage }

        var sprite = [UInt8](repeating: 0, count: rgba.count)
        var left = width
        var right = 0
        var top = height
        var bottom = 0
        for index in mainComponent {
            let x = index % width
            let y = index / width
            let i = index * 4
            let outerEdge = x == 0 || x == width - 1 || y == 0 || y == height - 1
                || paper[index - 1] || paper[index + 1]
                || paper[index - width] || paper[index + width]
            var opacity = Int(rgba[i + 3])
            if outerEdge && opacity == 255 {
                let low = Int(min(rgba[i], rgba[i + 1], rgba[i + 2]))
                opacity = min(255, (255 - low) * 255 / 24)
            }
            guard opacity > 8 else { continue }
            for channel in 0..<3 {
                let color = Int(rgba[i + channel])
                sprite[i + channel] = UInt8(max(0, color - (Int(rgba[i + 3]) - opacity)))
            }
            sprite[i + 3] = UInt8(opacity)
            left = min(left, x)
            right = max(right, x)
            top = min(top, y)
            bottom = max(bottom, y)
        }
        guard left < right, top < bottom else { throw PetArtError.emptyImage }
        rgba = sprite
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    func groundContour(in crop: CGRect, pivotX: CGFloat) -> [CGPoint] {
        var result: [CGPoint] = []
        for x in Int(crop.minX)..<Int(crop.maxX) {
            for y in stride(from: Int(crop.maxY) - 1, through: Int(crop.minY), by: -1) {
                if rgba[(y * width + x) * 4 + 3] > 32 {
                    result.append(CGPoint(x: CGFloat(x) + 0.5 - pivotX, y: crop.maxY - CGFloat(y + 1)))
                    break
                }
            }
        }
        return result
    }

    func pose(eyeClosure: Double = 0, headShift: Double = 0, headPitch: Double = 0,
              tail: Double = 0, leftPaw: Double = 0, rightPaw: Double = 0) -> Pixels {
        var result = self
        let eyeCenters: [(x: Double, y: Double)] = [(153.5, 227), (251.5, 226)]
        let tailAngle = tail * .pi / 21
        let tailCos = cos(tailAngle)
        let tailSin = sin(tailAngle)
        let changesBody = tail != 0 || leftPaw != 0 || rightPaw != 0
        for y in 12..<min(height - 1, changesBody ? 426 : 285) {
            let row = Double(y)
            // Shift the head as one surface, tapering the shift before the paws and chest.
            let headWeight = 1 - smoothstep(193, 284, row)
            let faceWeight = smoothstep(119, 190, row) * (1 - smoothstep(231, 284, row))
            let earWeight = 1 - smoothstep(90, 169, row)
            let shiftX = headShift * (12 * headWeight + 13 * faceWeight)
            let shiftY = 1.6 * abs(headShift) * headWeight + headPitch * (17 * faceWeight + 4 * earWeight)
            let pawBand = smoothstep(245, 266, row) * (1 - smoothstep(302, 333, row))
            if !changesBody && shiftX == 0 && shiftY == 0
                && (eyeClosure == 0 || y < 200 || y > 253) { continue }
            for x in 31..<min(width - 1, 430) {
                let column = Double(x)
                var sourceX = column - shiftX
                var sourceY = row + shiftY
                if pawBand > 0 && (leftPaw != 0 || rightPaw != 0) {
                    let left = smoothstep(126, 150, column) * (1 - smoothstep(184, 213, column)) * leftPaw
                    let right = smoothstep(190, 215, column) * (1 - smoothstep(246, 272, column)) * rightPaw
                    sourceY += pawBand * 15 * (left + right)
                    sourceX += pawBand * 4 * (left - right)
                }
                if tail != 0 && y > 250 && x > 275 {
                    // Move the bolt around its base and taper the motion at the attached root.
                    let tailTop = 275 - 24 * smoothstep(301, 351, column)
                    let weight = smoothstep(tailTop, tailTop + 15, row) * smoothstep(275, 313, column)
                    let dx = column - 270
                    let dy = row - 374
                    sourceX += weight * (dx * (tailCos - 1) + dy * tailSin)
                    sourceY += weight * (dy * (tailCos - 1) - dx * tailSin)
                }
                if eyeClosure > 0 {
                    for eye in eyeCenters where abs(sourceX - eye.x) < 20 {
                        let dx = abs(sourceX - eye.x)
                        let dy = sourceY - eye.y
                        let distance = abs(dy)
                        let edge = (dy < 0 ? 24.0 : 18.0) * sqrt(1 - pow(dx / 20, 2))
                        if edge > 1 && distance < edge {
                            let radius = min(edge - 0.75, 14.2 * sqrt(max(0.02, 1 - pow(dx / 15.8, 2))))
                            let closure = eyeClosure * (1 - smoothstep(13.5, 20, dx))
                            let opening = radius * (1 - 0.91 * closure)
                            let mapped = distance < opening
                                ? distance * radius / opening
                                : radius + (distance - opening) * (edge - radius) / (edge - opening)
                            sourceY = eye.y + (dy < 0 ? -mapped : mapped)
                        }
                        break
                    }
                }
                guard sourceX != column || sourceY != row else { continue }
                guard sourceX >= 0, sourceX < Double(width - 1),
                      sourceY >= 0, sourceY < Double(height - 1) else { continue }
                let lx = Int(sourceX)
                let ty = Int(sourceY)
                let fx = sourceX - Double(lx)
                let fy = sourceY - Double(ty)
                let tl = (ty * width + lx) * 4
                let bl = tl + width * 4
                let out = (y * width + x) * 4
                for channel in 0..<4 {
                    let top = Double(rgba[tl + channel]) * (1 - fx) + Double(rgba[tl + channel + 4]) * fx
                    let bottom = Double(rgba[bl + channel]) * (1 - fx) + Double(rgba[bl + channel + 4]) * fx
                    result.rgba[out + channel] = UInt8(clamping: Int((top * (1 - fy) + bottom * fy).rounded()))
                }
            }
        }
        return result
    }
}

private enum PetArtError: LocalizedError {
    case unreadableImage, emptyImage

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "캐릭터 이미지를 열 수 없어요."
        case .emptyImage: return "캐릭터 이미지에서 표시할 부분을 찾지 못했어요."
        }
    }
}

private func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
    let t = min(1, max(0, (value - lower) / (upper - lower)))
    return t * t * (3 - 2 * t)
}

private func pulse(_ phase: Double, at center: Double, width: Double) -> Double {
    1 - smoothstep(0, width, abs(phase - center))
}

private struct PetPose {
    var angle = 0.0
    var heightScale = 1.0
    var lift = 0.0
    var leanX = 0.0
    var eyeClosure = 0.0
    var headShift = 0.0

    init(motion: PetMotion, phase: Double, direction: CGFloat) {
        let cycle = phase * 2 * .pi
        let breath = (1 - cos(cycle)) / 2
        switch motion {
        case .idle:
            heightScale = 1 + 0.012 * breath
            angle = 0.85 * sin(cycle)
            eyeClosure = pulse(phase, at: 0.66, width: 0.035)
        case .walk:
            heightScale = 1 - 0.015 * abs(sin(cycle))
            angle = Double(direction) * -3.0 + 3.0 * sin(cycle)
            leanX = 1.8 * sin(cycle)
        case .run:
            heightScale = 1 - 0.028 * abs(sin(cycle))
            angle = Double(direction) * -6.2 + 4.5 * sin(cycle)
            leanX = 2.7 * sin(cycle)
        case .cute:
            let cuddle = pulse(phase, at: 0.46, width: 0.38)
            angle = 8.5 * cuddle
            heightScale = 1 - 0.018 * cuddle
            eyeClosure = max(0.51 * cuddle, pulse(phase, at: 0.45, width: 0.075))
        case .jump:
            let t = min(1, max(0, (phase - 0.12) / 0.72))
            lift = 29 * pow(sin(.pi * t), 1.25)
        case .doze:
            angle = -5.4 + 1.6 * cos(cycle)
            heightScale = 0.977 + 0.014 * breath
            eyeClosure = 1 - 0.27 * pulse(phase, at: 0.82, width: 0.13)
        case .look:
            let right = pulse(phase, at: 0.24, width: 0.23)
            let left = pulse(phase, at: 0.73, width: 0.24)
            headShift = right - left
            angle = -4.5 * headShift
        }
        angle *= .pi / 180
    }
}

final class PetArt {
    private let source: Pixels
    private let base: CGImage
    private let eyePoses: [CGImage]
    private let lookPoses: [CGImage]
    private let crop: CGRect
    private let solid: CGRect
    private let pivotX: CGFloat
    private let groundContour: [CGPoint]
    private lazy var directionalPoses: [CGImage] = (0..<16).map { heading in
        let radians = Double(heading) * .pi / 8
        return makeSprite(horizontal: sin(radians), vertical: cos(radians))
    }

    init(imageAt url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw PetArtError.unreadableImage }
        var pixels = try Pixels(image: image)
        let solid = try pixels.isolateSticker()
        let crop = solid.insetBy(dx: -24, dy: -11).intersection(
            CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.solid = solid
        self.crop = crop
        self.source = pixels
        pivotX = 196
        groundContour = pixels.groundContour(in: crop, pivotX: 196)
        let base = try Self.cropped(pixels, to: crop)
        self.base = base
        eyePoses = try [base] + (1...12).map { step in
            try Self.cropped(pixels.pose(eyeClosure: Double(step) / 12), to: crop)
        }
        lookPoses = try (-10...10).map { step in
            if step == 0 { return base }
            return try Self.cropped(pixels.pose(headShift: Double(step) / 10), to: crop)
        }
    }

    private static func cropped(_ pixels: Pixels, to crop: CGRect) throws -> CGImage {
        guard let image = try pixels.image().cropping(to: crop) else {
            throw PetArtError.unreadableImage
        }
        return image
    }

    func draw(in context: CGContext, canvas: CGRect, motion: PetMotion, phase: Double, direction: CGFloat) {
        drawPose(in: context, canvas: canvas, pose: PetPose(motion: motion, phase: phase, direction: direction))
    }

    private func makeSprite(horizontal: Double, vertical: Double, eyes: Double = 0,
                            tail: Double = 0, leftPaw: Double = 0, rightPaw: Double = 0) -> CGImage {
        let pixels = source.pose(eyeClosure: eyes, headShift: horizontal, headPitch: vertical,
                                 tail: tail, leftPaw: leftPaw, rightPaw: rightPaw)
        return (try? Self.cropped(pixels, to: crop)) ?? base
    }

    func drawCodexFrame(in context: CGContext, canvas: CGRect, row: Int, column: Int) {
        let rest = PetPose(motion: .idle, phase: 0, direction: 1)
        if row == 0 && column == 6 {
            drawPose(in: context, canvas: canvas, pose: rest)
            return
        }
        if row == 9 || row == 10 {
            let index = (row - 9) * 8 + column
            drawPose(in: context, canvas: canvas, pose: rest, sprite: directionalPoses[index])
            return
        }

        let phase = Double(column) / 4
        let swing = sin(phase * 2 * .pi)
        var pose: PetPose
        var pitch = 0.0
        var tail = 0.0
        var leftPaw = 0.0
        var rightPaw = 0.0
        switch row {
        case 0:
            pose = PetPose(motion: .idle, phase: [0, 0.26, 0.66, 0.82][column], direction: 1)
            tail = 0.36 * swing
        case 1, 2, 11...16:
            let headings = [1: 4, 2: 12, 11: 0, 12: 8, 13: 2, 14: 14, 15: 6, 16: 10]
            let heading = headings[row]!
            let radians = Double(heading) * .pi / 8
            let horizontal = sin(radians)
            let vertical = cos(radians)
            pose = PetPose(motion: .run, phase: phase, direction: CGFloat(horizontal))
            pose.angle -= vertical * swing * 0.021
            pose.leanX *= abs(horizontal)
            pose.headShift = horizontal
            pitch = vertical
            tail = 0.82 * swing
            leftPaw = 0.42 * swing
            rightPaw = -leftPaw
        case 3:
            pose = PetPose(motion: .cute, phase: [0, 0.28, 0.46, 0.77][column], direction: 1)
            leftPaw = [0, 0.54, 0.98, 0.28][column]
            rightPaw = 0.22 * swing
            tail = 0.52 * swing
        case 4:
            pose = PetPose(motion: .jump, phase: [0, 0.48, 0.69, 0.85][column], direction: 1)
        case 5:
            pose = PetPose(motion: .doze, phase: phase, direction: 1)
            tail = 0.15 * swing
            leftPaw = -0.15 * (1 + swing)
            rightPaw = leftPaw
        case 6:
            pose = PetPose(motion: .idle, phase: phase, direction: 1)
            pose.angle = 0.022 * swing
            pose.headShift = 0.14 * swing
            pitch = 0.36
            leftPaw = 0.24 * (1 + swing)
            rightPaw = leftPaw
            tail = 0.19 * swing
        case 7:
            pose = PetPose(motion: .look, phase: phase, direction: 1)
            pose.angle *= 0.45
            pose.headShift *= 0.62
            leftPaw = [0.6, 0.22, -0.28, 0.1][column]
            rightPaw = [0.05, 0.38, 0.64, 0.22][column]
            tail = 0.28 * swing
        case 8:
            pose = PetPose(motion: .idle, phase: phase, direction: 1)
            pose.angle = -0.035 + 0.018 * swing
            pose.headShift = 0.22 * swing
            pitch = -0.44
            rightPaw = 0.19 * (1 + swing)
            tail = 0.15 * swing
        default:
            return
        }
        let sprite = (pitch != 0 || tail != 0 || leftPaw != 0 || rightPaw != 0 || pose.headShift != 0)
            ? makeSprite(horizontal: pose.headShift, vertical: pitch, eyes: pose.eyeClosure,
                         tail: tail, leftPaw: leftPaw, rightPaw: rightPaw)
            : nil
        drawPose(in: context, canvas: canvas, pose: pose, sprite: sprite)
    }

    private func drawPose(in context: CGContext, canvas: CGRect, pose: PetPose, sprite: CGImage? = nil) {
        guard canvas.width > 28, canvas.height > 48 else { return }
        let fit = min((canvas.height - 45) / solid.height, (canvas.width - 25) / (solid.width + 35))
        let sy = CGFloat(pose.heightScale)
        let angle = CGFloat(pose.angle)
        let sine = sin(angle)
        let cosine = cos(angle)
        let floor = groundContour.map { $0.x * sine + $0.y * sy * cosine }.min() ?? 0
        let pivot = canvas.midX + (pivotX - solid.midX) * fit
        let image: CGImage
        if let sprite {
            image = sprite
        } else if pose.headShift != 0 {
            image = lookPoses[Int((pose.headShift * 10).rounded()) + 10]
        } else if pose.eyeClosure > 0 {
            image = eyePoses[Int((pose.eyeClosure * 12).rounded())]
        } else {
            image = base
        }

        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: pivot + CGFloat(pose.leanX),
                            y: canvas.minY + 8 + CGFloat(pose.lift) - floor * fit)
        context.rotate(by: angle)
        context.scaleBy(x: fit, y: fit * sy)
        context.draw(image, in: CGRect(x: crop.minX - pivotX, y: 0, width: crop.width, height: crop.height))
        context.restoreGState()
    }
}
