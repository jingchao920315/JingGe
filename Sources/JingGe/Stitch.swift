import AppKit

enum ShotError: LocalizedError {
    case message(String)
    var errorDescription:String? { if case .message(let text) = self { return text }; return nil }
}

final class ScrollStack {
    private var pieces: [CGImage] = []
    // 屏幕颜色转换会让同一像素上下波动几个色阶。先比较稀疏采样，
    // 再逐行确认重叠区。只把位移用于裁剪，原图不经历量化或混合。
    private struct Scan {
        let h:Int
        let samples:[UInt8]
        static let columns = 56
        init(_ frame:CGImage) throws {
            h = frame.height
            let w = 64
            guard h >= 40,frame.width >= 32,h <= 40_000_000/frame.width,
                  let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                    space:Raster.space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = ctx.data else { throw ShotError.message("长截图区域尺寸不合适") }
            ctx.interpolationQuality = .none
            ctx.draw(frame,in:CGRect(x:0,y:0,width:w,height:h))
            let p = data.assumingMemoryBound(to:UInt8.self)
            var bytes = [UInt8]()
            bytes.reserveCapacity(Self.columns*h)
            for y in 0..<h {
                for x in 4..<60 {
                    let i = (y*w+x)*4
                    bytes.append(UInt8((Int(p[i])+2*Int(p[i+1])+Int(p[i+2]))/4))
                }
            }
            samples = bytes
        }

        func offset(to next:Scan) throws -> Int {
            let margin = h/12
            let width = Self.columns
            let range = margin..<(h-margin)
            func error(_ y:Int,_ d:Int) -> Int {
                let l = y*width, r = (y+d)*width
                var sum = 0
                for x in 0..<width {
                    let delta = abs(Int(samples[r+x])-Int(next.samples[l+x]))
                    sum += min(48,max(0,delta-3))
                }
                return sum
            }
            var changed = 0
            for y in range where error(y,0) > 5 {
                changed += 1
                if changed > max(1,range.count/100) { break }
            }
            if changed <= max(1,range.count/100) { return 0 }
            var ranked = [(distance:Int,score:Double)]()
            for d in 0...min(h*3/4,8192) {
                let length = range.count-d
                let stride = max(1,length/96)
                var loss = 0, n = 0
                for y in Swift.stride(from:margin,to:h-margin-d,by:stride) {
                    loss += error(y,d)
                    n += 1
                    if loss > 6000 { break }
                }
                if loss <= 6000 {
                    ranked.append((d,Double(loss)/Double(n)))
                }
            }
            // 复核候选位移，防止采样间隔恰好跳过重复表格里的文字。
            var scores = [(distance:Int,score:Double)]()
            for candidate in ranked.sorted(by:{$0.score < $1.score}).prefix(12) {
                let d = candidate.distance
                let valid = margin..<(h-margin-d)
                var good = 0, loss = 0
                for y in valid {
                    let diff = error(y,d)
                    if diff <= 12 { good += 1 }
                    loss += min(diff,240)
                }
                if good*10 >= valid.count*8 {
                    scores.append((d,Double(loss)/Double(valid.count)))
                }
            }
            scores.sort { $0.score < $1.score }
            guard let best = scores.first else { throw ShotError.message("重叠不足，请稍微向上回滚或缩短步长") }
            if best.distance == 0 { return 0 }
            guard scores.count < 2 || scores[1].score > best.score*1.3+0.1 else {
                throw ShotError.message("多处重复内容无法定位，请扩大选区或手动回滚")
            }
            return best.distance
        }
    }
    private var previous:Scan?
    private(set) var height = 0
    private(set) var width = 0
    private(set) var count = 0

    @discardableResult
    func add(_ frame:CGImage) throws -> Int {
        let next = try Scan(frame)
        let h = next.h
        guard let prior = previous else {
            pieces = [frame]; previous = next; height = h; width = frame.width; count = 1
            return h
        }
        guard prior.h == h, width == frame.width else { throw ShotError.message("画面尺寸变化，请选择同尺寸截图") }
        let shift = try prior.offset(to:next)
        if shift == 0 { return 0 }
        guard (height+shift) <= 40_000_000/width else { throw ImageFailure.large }
        // 在重叠区中部切换帧，保留首帧页眉及末帧页脚。
        let cut = (h-shift)/2
        var remove = h-shift-cut
        while remove > 0, let last = pieces.popLast() {
            if last.height > remove {
                guard let keep = last.cropping(to:CGRect(x:0,y:0,width:width,height:last.height-remove)) else { throw ImageFailure.encode }
                // 解除与整帧的共享，避免小步滚动时占用过多内存。
                pieces.append(try Self.stack([keep]))
            }
            remove -= last.height
        }
        guard let tail = frame.cropping(to:CGRect(x:0,y:cut,width:width,height:h-cut)) else { throw ImageFailure.encode }
        pieces.append(tail)
        height += shift
        previous = next
        count += 1
        return shift
    }
    func result() throws -> CGImage { try Self.stack(pieces) }

    static func stack(_ images:[CGImage]) throws -> CGImage {
        let h = images.reduce(0){$0+$1.height}, w = images.map(\.width).max() ?? 0
        guard h > 0, w > 0, w <= 40_000_000/h else { throw ImageFailure.large }
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
            space:Raster.space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ImageFailure.encode }
        ctx.interpolationQuality = .none
        var y = h
        for piece in images {
            y -= piece.height
            ctx.draw(piece,in:CGRect(x:(w-piece.width)/2,y:y,width:piece.width,height:piece.height))
        }
        guard let output = ctx.makeImage() else { throw ImageFailure.encode }
        return output
    }
}

extension Raster {
    func decorated(frame:Bool) throws -> CGImage {
        let prefs = UserDefaults.standard
        let shadow = prefs.bool(forKey:"shadow")
        let blur = UserDefaults.standard.object(forKey:"blurSize") as? Double ?? 26
        let padding = frame ? 60 : shadow ? Int(blur*1.7) : 0
        let style = prefs.integer(forKey:"shell")
        let header = frame ? (style == 1 ? 72 : style == 2 ? 0 : 54) : 0
        let w = image.width+padding*2, h = image.height+padding*2+header
        let radius = frame ? (style == 1 ? 48.0 : 20.0) : prefs.double(forKey:"radius")
        if padding == 0 && radius == 0 { return image }
        return try Raster.paint(w,h) {
            if frame {
                let gradient = NSGradient(starting:NSColor(hex:0x93D9C5),ending:NSColor(hex:0xBDC9F6))
                gradient?.draw(in:CGRect(x:0,y:0,width:w,height:h),angle:35)
            }
            let r = CGRect(x:padding,y:padding,width:image.width,height:image.height+header)
            let paint = { box(r,frame ? .white : .clear,radius) }
            if shadow || frame { drawShadow(blur,opacity:0.28,color:UserDefaults.standard.bool(forKey:"lightShadow") ? .white:.black) { box(r,.white,radius) } } else { paint() }
            NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).addClip()
            if frame && style == 1 {
                box(CGRect(x:w/2-72,y:padding+20,width:144,height:31),NSColor(hex:0x19201F),16)
            }
            if frame && style == 0 {
                for (i,c) in [UInt32(0xFF615A),0xFFBF34,0x28C940].enumerated() {
                    box(CGRect(x:padding+22+i*26,y:padding+19,width:16,height:16),NSColor(hex:c),8)
                }
            }
            NSImage(cgImage:image,size:size).draw(in:CGRect(x:padding,y:padding+header,width:image.width,height:image.height),
                from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
            if frame,let name = prefs.string(forKey:"watermark"),!name.isEmpty {
                let point = CGPoint(x:CGFloat(w)/2,y:CGFloat(h-padding-34))
                drawShadow(4,opacity:0.85) { label(String(name.prefix(100)),point,24,.white,.semibold,center:true) }
            }
        }
    }
}
