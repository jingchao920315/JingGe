import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum PixelTests {
    static func fixture(_ size: CGSize, _ mask: Mask, _ secret: UInt8, _ type: UTType = .png) -> Data {
        let w = Int(size.width), h = Int(size.height)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
                            space: Raster.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h {
            for x in 0..<w {
                let p = (y*w+x)*4
                if mask.rect.contains(CGPoint(x: x, y: y)) {
                    bytes[p] = secret
                    bytes[p+3] = secret
                } else {
                    bytes[p] = UInt8(x%100)
                    bytes[p+1] = UInt8(y%100)
                    bytes[p+2] = 73
                    bytes[p+3] = 255
                }
            }
        }
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        let meta: [CFString:Any] = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription:"secret-\(secret)"],
                                   kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144]
        CGImageDestinationAddImage(dest, ctx.makeImage()!, meta as CFDictionary)
        precondition(CGImageDestinationFinalize(dest))
        return data as Data
    }

    static func main() throws {
        let size = CGSize(width: 73, height: 49)
        let frames = [(-2, -2, 6, 8), (72,48,73,49), (73,0,40,10), (10,38,0,52), (30,35,10,12), (0,0,73,49)]
        for style in Mask.Style.allCases {
            for (a,b,c,d) in frames {
                let mask = Mask(CGPoint(x:a,y:b),CGPoint(x:c,y:d),size:size,style:style,step:7)!
                let first = fixture(size,mask,0)
                precondition(first.range(of: Data("secret-0".utf8)) != nil)
                let result = try Raster(first).export([mask])
                let second = try Raster(fixture(size,mask,255)).export([mask])
                precondition(result == second, "框内变化导致输出不同")
                var i = 8, names: [String] = []
                while i < result.count {
                    let n = result[i..<i+4].reduce(0) { $0*256+Int($1) }
                    names.append(String(decoding:result[i+4..<i+8], as:UTF8.self))
                    i += 12+n
                }
                precondition(i == result.count && Set(names) == ["IHDR","IDAT","IEND"])
                let decoded = try Raster(result)
                precondition(decoded.size == size)
                let image = try decoded.rendered([])
                let data = image.dataProvider!.data!
                let bytes = CFDataGetBytePtr(data)!
                for y in 0..<49 {
                    for x in 0..<73 {
                        let p = (y*73+x)*4
                        precondition(bytes[p+3] == 255)
                        if mask.rect.contains(CGPoint(x:x,y:y)) {
                            let color = mask.color(x/7,y/7)
                            precondition(UInt32(bytes[p])<<16 | UInt32(bytes[p+1])<<8 | UInt32(bytes[p+2]) == color)
                        } else {
                            precondition(bytes[p] == x && bytes[p+1] == y && bytes[p+2] == 73)
                        }
                    }
                }
            }
        }
        let mask = Mask(CGPoint(x:10.3,y:8.7),CGPoint(x:13.1,y:9.1),size:size,style:.jade,step:4)!
        precondition(mask.rect == CGRect(x:8,y:6,width:8,height:6))
        precondition(Mask(.zero,.zero,size:size,style:.jade,step:1) == nil)
        for type: UTType in [.jpeg,.png,.tiff] {
            let source = try Raster(fixture(size,mask,123,type))
            do { _ = try source.export([]); fatalError("空选区应拒绝导出") } catch ImageFailure.empty {}
            let single = try source.export([mask])
            let overlap = try source.export([mask, mask])
            precondition(single == overlap)
        }
        print("通过：18 组逐字节与逐像素对照、四角与反向框选、透明覆盖、元数据、空选区、重叠、三种输入格式")
    }
}
