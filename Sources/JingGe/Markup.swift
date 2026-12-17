import AppKit

enum Tool: Int, CaseIterable {
    case mask, box, oval, arrow, pen, highlight, text, step, crop, line, curve
    var defaultKey:String { ["6","1","2","4","5","9","7","8","c","3","0"][rawValue] }
    var key:String { UserDefaults.standard.string(forKey:"tool.\(rawValue)") ?? defaultKey }
    var title: String { ["马赛克","矩形","椭圆","箭头","画笔","高亮","文字","序号","裁剪","直线","曲线箭头"][rawValue] }
    var icon: String {
        ["square.grid.3x3.fill","rectangle","oval","arrow.up.right","pencil.tip","highlighter","textformat","1.circle","crop","line.diagonal","arrow.turn.up.right"][rawValue]
    }
}

struct Mark: Equatable {
    let tool: Tool
    var points: [CGPoint]
    let color: UInt32
    let width: CGFloat
    var text = ""
    var filled = UserDefaults.standard.bool(forKey:"filled")
    var opacity = UserDefaults.standard.object(forKey:"opacity") as? Double ?? 1
    var textStyle = UserDefaults.standard.integer(forKey:"textStyle")
    var font = UserDefaults.standard.string(forKey:"textFont") ?? ""
    var rect: CGRect {
        let a = points[0], b = points.last!
        return CGRect(x:a.x,y:a.y,width:b.x-a.x,height:b.y-a.y).standardized
    }
    func draw() {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let start = points[0], end = points.last!
        NSGraphicsContext.current?.cgContext.setAlpha(opacity)
        let ink = NSColor(hex:color)
        ink.set()
        let path = NSBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        switch tool {
        case .crop:
            path.lineWidth = 2
            path.setLineDash([7,4],count:2,phase:0)
            path.appendRect(rect)
        case .box: path.appendRoundedRect(rect,xRadius:width,yRadius:width)
        case .oval: path.appendOval(in:rect)
        case .highlight: ink.withAlphaComponent(0.33).setFill(); rect.fill()
        case .arrow,.curve,.line:
            path.move(to:start)
            var pivot = start
            if tool == .curve {
                pivot = CGPoint(x:start.x,y:end.y)
                path.curve(to:end,controlPoint1:pivot,controlPoint2:pivot)
            } else { path.line(to:end) }
            if tool != .line {
                let angle = atan2(end.y-pivot.y,end.x-pivot.x)
                let length = min(width*5,hypot(end.y-start.y,end.x-start.x)*0.5)
                for offset in [-0.52,0.52] {
                    path.move(to:end)
                    path.line(to:CGPoint(x:end.x-length*cos(angle+offset),y:end.y-length*sin(angle+offset)))
                }
            }
        case .pen:
            path.move(to:start)
            for p in points.dropFirst() { path.line(to:p) }
        case .text:
            let size = max(16,width*5)
            let face = NSFont(name:font,size:size) ?? NSFont.systemFont(ofSize:size,weight:.semibold)
            var attr:[NSAttributedString.Key:Any] = [.font:face,.foregroundColor:ink]
            if textStyle == 1 { attr[.strokeColor] = NSColor.white; attr[.strokeWidth] = -3.0 }
            let s = (text as NSString).size(withAttributes:attr)
            let r = CGRect(x:start.x,y:start.y-s.height/2,width:s.width,height:s.height)
            if textStyle == 2 {
                box(r.insetBy(dx:-8,dy:-4),ink,6)
                attr[.foregroundColor] = NSColor.white
            }
            (text as NSString).draw(at:r.origin,withAttributes:attr)
        case .step:
            let radius = max(13,width*4)
            NSBezierPath(ovalIn:CGRect(x:start.x-radius,y:start.y-radius,width:radius*2,height:radius*2)).fill()
            label(text,start,radius,.white,.bold,center:true)
        case .mask: break
        }
        if filled && (tool == .box || tool == .oval) { path.fill() } else { path.stroke() }
    }
}

enum Edit: Equatable {
    case cover(Mask), mark(Mark), device(Device,Bool,String)
}

extension Raster {
    func apply(_ edits:[Edit]) throws -> CGImage {
        if edits.isEmpty { return try rendered([]) }
        var base = self
        var masks = [Mask](), marks = [Mark]()
        func flatten() throws -> CGImage {
            let safe = try base.rendered(masks)
            guard !marks.isEmpty else { return safe }
            return try Raster.paint(safe.width,safe.height) {
                NSImage(cgImage:safe,size:base.size).draw(in:CGRect(origin:.zero,size:base.size),from:.zero,
                    operation:.copy,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.none])
                for item in marks { item.draw() }
            }
        }
        for edit in edits {
            switch edit {
            case .cover(let mask): masks.append(mask)
            case .device(let device,let fill,let watermark):
                let safe = try flatten()
                let scale = min(3,max(1,CGFloat(safe.width)/device.viewport.width))
                base = try Raster(pixels:device.render(safe,scale:scale,fill:fill,watermark:watermark))
                masks.removeAll()
                marks.removeAll()
            case .mark(let mark) where mark.tool == .crop:
                guard let image = try flatten().cropping(to:mark.rect.integral) else { throw ImageFailure.invalid }
                base = try Raster(pixels:image)
                masks.removeAll()
                marks.removeAll()
            case .mark(let mark): marks.append(mark)
            }
        }
        return try flatten()
    }

    static func paint(_ w:Int,_ h:Int,_ draw:()->Void) throws -> CGImage {
        guard h > 0, w > 0, w <= 40_000_000/h else { throw ImageFailure.large }
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ImageFailure.encode }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        ctx.translateBy(x:0,y:CGFloat(h))
        ctx.scaleBy(x:1,y:-1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        draw()
        guard let image = ctx.makeImage() else { throw ImageFailure.encode }
        return image
    }
}
