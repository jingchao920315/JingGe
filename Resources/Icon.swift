import AppKit

@main
enum Icon {
    static func main() throws {
        for size in [16,32,128,256,512] {
            for scale in 1...2 {
                let pixels = size*scale
                let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
                    samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                let context = NSGraphicsContext(bitmapImageRep:rep)!
                NSGraphicsContext.current = NSGraphicsContext(cgContext:context.cgContext,flipped:true)
                context.cgContext.translateBy(x:0,y:CGFloat(pixels))
                context.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:-CGFloat(pixels)/1024)
                drawShadow(32,opacity:0.32) { logo(CGRect(x:100,y:100,width:824,height:824)) }
                NSGraphicsContext.restoreGraphicsState()
                let file = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
                try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/AppIcon.iconset/"+file))
            }
        }
    }
}
