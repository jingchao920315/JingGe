import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImageFailure: LocalizedError {
    case invalid, large, empty, encode, clipboard

    var errorDescription: String? {
        switch self {
        case .invalid: return "请使用可读取的 PNG、JPEG 或 TIFF 图片"
        case .large: return "图片超过 4000 万像素，请先裁剪"
        case .empty: return "请先在图片上拖出遮挡区域"
        case .encode: return "生成 PNG 失败，请重试"
        case .clipboard: return "无法写入剪贴板，请重试或保存到文件"
        }
    }
}

struct Mask: Equatable {
    enum Style: Int, CaseIterable { case jade, slate, solid }
    let rect: CGRect
    let style: Style
    let step: Int

    // 以图像左上角为原点，向外取整并多覆盖两个源像素。
    init?(_ a: CGPoint, _ b: CGPoint, size: CGSize, style: Style, step: Int) {
        let area = CGRect(x: a.x, y: a.y, width: b.x-a.x, height: b.y-a.y).standardized
        let visible = area.intersection(CGRect(origin: .zero, size: size))
        guard !visible.isEmpty else { return nil }
        rect = visible.integral.insetBy(dx: -2, dy: -2).intersection(CGRect(origin: .zero, size: size))
        self.style = style
        self.step = max(1, step)
    }

    // 纹理只取决于格子坐标和样式。重叠框共享同一套网格。
    func color(_ x: Int, _ y: Int) -> UInt32 {
        if style == .solid { return 0x202B35 }
        var n = UInt32(truncatingIfNeeded: x &* 73856093 ^ y &* 19349663 ^ 0x52A9BF)
        n = (n ^ (n >> 16)) &* 0x7feb352d
        n = (n ^ (n >> 15)) &* 0x846ca68b
        let index = Int((n ^ (n >> 16)) % 6)
        return (style == .jade ? Self.jade : Self.slate)[index]
    }
    private static let jade: [UInt32] = [0x145C55,0x22917C,0x70C7A7,0xACDFCB,0x389F8A,0x54B99D]
    private static let slate: [UInt32] = [0x373F4F,0xA5AEBB,0x576071,0xBFC8D3,0x8994A5,0x657389]

    func cells(_ paint: (CGRect, UInt32) -> Void) {
        let s = style == .solid ? Int(max(rect.maxX, rect.maxY)) : step
        for y in Int(rect.minY)/s...((Int(rect.maxY)-1)/s) {
            for x in Int(rect.minX)/s...((Int(rect.maxX)-1)/s) {
                paint(rect.intersection(CGRect(x: x*s, y: y*s, width: s, height: s)), color(x,y))
            }
        }
    }
}

struct Raster {
    let image: CGImage
    var size: CGSize { CGSize(width: image.width, height: image.height) }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init(pixels:CGImage) throws {
        guard pixels.height > 0, pixels.width <= 40_000_000/pixels.height else { throw ImageFailure.large }
        image = pixels
    }

    init(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png, .jpeg, .tiff].contains(where: { $0.identifier == type }),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
        else { throw ImageFailure.invalid }
        guard w <= 40_000_000/h else { throw ImageFailure.large }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w,h),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              pixels.width * pixels.height == w*h else { throw ImageFailure.invalid }
        image = pixels
    }

    func rendered(_ masks: [Mask]) throws -> CGImage {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width*4, space: Self.space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw ImageFailure.encode }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        // 像素直接替换。禁止边界抗锯齿、混合、模糊和原图采样。
        guard let raw = ctx.data else { throw ImageFailure.encode }
        let rows = raw.assumingMemoryBound(to: UInt32.self)
        for mask in masks {
            guard CGRect(origin:.zero,size:size).contains(mask.rect) else { throw ImageFailure.invalid }
            mask.cells { rect, rgb in
                let rgba = ((rgb << 8) | 255).bigEndian
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    rows.advanced(by: y*image.width + Int(rect.minX)).update(repeating: rgba, count: Int(rect.width))
                }
            }
        }
        guard let result = ctx.makeImage() else { throw ImageFailure.encode }
        return result
    }

    func export(_ masks: [Mask]) throws -> Data {
        guard !masks.isEmpty else { throw ImageFailure.empty }
        return try Self.png(rendered(masks))
    }

    static func png(_ pixels:CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw ImageFailure.encode }
        CGImageDestinationAddImage(dest, pixels, nil)
        guard CGImageDestinationFinalize(dest) else { throw ImageFailure.encode }
        return try Self.pixelsOnly(data as Data)
    }

    // 仅接受自身编码器生成的 RGBA 或 RGB。丢弃所有附加块和尾部内容。
    static func pixelsOnly(_ png: Data) throws -> Data {
        guard png.count >= 33, png[25] == 6 || png[25] == 2 else { throw ImageFailure.encode }
        var out = Data(png.prefix(8))
        var i = 8
        while i+12 <= png.count {
            let n = png[i..<i+4].reduce(0) { $0*256 + Int($1) }
            let end = i+12+n
            guard end <= png.count else { throw ImageFailure.encode }
            let name = String(decoding: png[i+4..<i+8], as: UTF8.self)
            if ["IHDR","IDAT","IEND"].contains(name) { out.append(png[i..<end]) }
            if name == "IEND" { return out }
            i = end
        }
        throw ImageFailure.encode
    }
}
