import AppKit

final class Canvas: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var changed: ()->Void = {}
    var dropped: (NSPasteboard)->Void = { _ in }
    var style = Mask.Style.jade
    var step = 12
    var locked = false
    private(set) var raster: Raster?
    var tool = Tool.mask
    var ink: UInt32 = 0xF04D42
    var weight: CGFloat = 6
    var askText: () -> String? = { nil }
    private var points = [CGPoint]()
    private var draft: Mark?
    private(set) var edits = [Edit]()
    var masks: [Mask] { edits.compactMap { if case .cover(let m) = $0 { return m }; return nil } }
    private(set) var output: CGImage?
    var pictureSize: CGSize? { cached?.size ?? raster?.size }
    private var undoStack = [[Edit]]()
    private(set) var undone = [[Edit]]()
    private var moving:Int?
    private var lastAdjustment:TimeInterval = 0
    private var lastIndex:Int?
    private var selected:Int?
    private var original:Mark?
    private func checkpoint() {
        lastIndex = nil
        undoStack.append(edits)
        if undoStack.count > 150 { undoStack.removeFirst() }
        undone.removeAll()
    }
    var canUndo:Bool { !undoStack.isEmpty }
    private func hit(_ p:CGPoint) -> Int? {
        for i in edits.indices.reversed() {
            if case .device = edits[i] { break }
            guard case .mark(let mark) = edits[i] else { continue }
            if mark.tool == .crop { break }
            let tolerance = max(5/max(scale,0.01),mark.width*2)
            let box:CGRect
            if mark.tool == .text {
                let size = (mark.text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:max(16,mark.width*5))])
                box = CGRect(x:mark.points[0].x,y:mark.points[0].y-size.height/2,width:size.width,height:size.height)
            } else {
                let xs = mark.points.map(\.x), ys = mark.points.map(\.y)
                let pad = mark.tool == .step ? max(13,mark.width*4) : 0
                box = CGRect(x:xs.min()!-pad,y:ys.min()!-pad,width:xs.max()!-xs.min()!+pad*2,height:ys.max()!-ys.min()!+pad*2)
            }
            if box.insetBy(dx:-tolerance,dy:-tolerance).contains(p) { return i }
        }
        return nil
    }
    override func menu(for event:NSEvent)->NSMenu? {
        guard !locked, !dragging, let i = hit(pixel(convert(event.locationInWindow,from:nil))) else { return nil }
        selected = i
        let menu = NSMenu()
        for (tag,name) in ["改用当前颜色和线宽","删除这条标注"].enumerated() {
            let item = menu.addItem(withTitle:name,action:#selector(changeMark(_:)),keyEquivalent:"")
            item.tag = tag
            item.target = self
        }
        return menu
    }
    @objc private func changeMark(_ sender:NSMenuItem) {
        guard let i = selected, edits.indices.contains(i),case .mark(let m) = edits[i] else { return }
        checkpoint()
        if sender.tag == 1 { edits.remove(at:i) }
        else { edits[i] = .mark(Mark(tool:m.tool,points:m.points,color:ink,width:weight,text:m.text)) }
        refresh()
    }
    private var cached: NSImage?
    private var start: CGPoint?
    private var pending: Mask?
    private var hovering = false
    private var pan = CGPoint.zero
    private(set) var zoom: CGFloat = 1
    var dragging: Bool { start != nil }
    var scale: CGFloat {
        guard let size = pictureSize else { return 1 }
        return min((bounds.width-68)/size.width,(bounds.height-64)/size.height,2) * zoom
    }
    var imageRect: CGRect {
        guard let size = pictureSize else { return .zero }
        let w = size.width*scale, h = size.height*scale
        let x = max(0,(w-bounds.width)/2+24), y = max(0,(h-bounds.height)/2+24)
        return CGRect(x:bounds.midX-w/2+min(x,max(-x,pan.x)), y:bounds.midY-h/2+min(y,max(-y,pan.y)),
                      width:w,height:h)
    }
    func replace(_ value: Raster?) {
        raster = value
        edits = []
        tool = .mask
        draft = nil
        undoStack = []
        undone = []
        moving = nil
        original = nil
        start = nil
        pending = nil
        zoom = 1
        pan = .zero
        style = .jade
        step = UserDefaults.standard.integer(forKey:"cellSize")
        if step == 0 { step = 12 }
        weight = CGFloat(UserDefaults.standard.integer(forKey:"fontWeight"))
        refresh()
    }
    func addDevice(_ device:Device) {
        guard !locked, !dragging,output != nil else { return }
        checkpoint()
        let prefs = UserDefaults.standard
        edits.append(.device(device,prefs.object(forKey:"deviceFill") as? Bool ?? true,prefs.string(forKey:"watermark") ?? ""))
        zoom = 1
        pan = .zero
        refresh()
    }
    func undo() {
        guard !dragging, let item = undoStack.popLast() else { return }
        undone.append(edits)
        edits = item
        refresh()
    }
    func redo() {
        guard !dragging, let item = undone.popLast() else { return }
        lastIndex = nil
        undoStack.append(edits)
        edits = item
        refresh()
    }
    func cancelDrag() {
        moving = nil
        original = nil
        start = nil
        pending = nil
        draft = nil
        needsDisplay = true
        changed()
    }
    private func refresh() {
        cached = nil
        output = nil
        if let raster {
            output = try? raster.apply(edits)
            if let image = output { cached = NSImage(cgImage:image,size:CGSize(width:image.width,height:image.height)) }
        }
        needsDisplay = true
        window?.invalidateCursorRects(for:self)
        changed()
    }
    override func resetCursorRects() {
        if raster != nil { addCursorRect(imageRect.intersection(bounds),cursor:.crosshair) }
    }
    func magnify(_ factor: CGFloat) {
        guard !dragging else { return }
        let old = zoom
        zoom = min(64,max(1,zoom*factor))
        pan = zoom == 1 ? .zero : CGPoint(x:pan.x*zoom/old,y:pan.y*zoom/old)
        window?.invalidateCursorRects(for:self)
        needsDisplay = true
        changed()
    }
    override func magnify(with event: NSEvent) { magnify(1+event.magnification) }
    override func scrollWheel(with event: NSEvent) {
        guard !dragging,!locked else { return }
        if event.modifierFlags.contains(.option),let i = hit(pixel(convert(event.locationInWindow,from:nil))),case .mark(var m) = edits[i] {
            let value = min(1,max(0.1,m.opacity+event.scrollingDeltaY/100))
            guard value != m.opacity else { return }
            if event.timestamp-lastAdjustment > 0.4 || i != lastIndex { checkpoint() }
            lastAdjustment = event.timestamp
            lastIndex = i
            m.opacity = value
            edits[i] = .mark(m)
            refresh()
            return
        }
        guard zoom > 1 else { return }
        let factor: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        let r = imageRect
        pan.x = r.midX - bounds.midX + event.scrollingDeltaX*factor
        pan.y = r.midY - bounds.midY + event.scrollingDeltaY*factor
        window?.invalidateCursorRects(for:self)
        needsDisplay = true
    }
    private func pixel(_ p: CGPoint) -> CGPoint {
        CGPoint(x:(p.x-imageRect.minX)/scale, y:(p.y-imageRect.minY)/scale)
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow,from:nil)
        guard !locked, raster != nil, imageRect.contains(point) else { return }
        if event.clickCount == 2 && UserDefaults.standard.bool(forKey:"doubleCopy") {
            (superview as? Editor)?.onCopy()
            return
        }
        window?.makeFirstResponder(self)
        start = pixel(point)
        points = [pixel(point)]
        if event.modifierFlags.contains(.option),let i = hit(pixel(point)),case .mark(let mark) = edits[i] {
            moving = i
            original = mark
        }
        changed()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let size = pictureSize, let start else { return }
        let end = pixel(convert(event.locationInWindow,from:nil))
        if let original {
            let moved = original.points.map { CGPoint(x:$0.x+end.x-start.x,y:$0.y+end.y-start.y) }
            var updated = original
            updated.points = moved
            draft = updated
        } else if tool == .mask {
            pending = Mask(start,end,size:size,style:style,step:step)
        } else {
            var finish = CGPoint(x:min(size.width,max(0,end.x)),y:min(size.height,max(0,end.y)))
            if event.modifierFlags.contains(.shift), [.arrow,.line,.box,.oval].contains(tool) {
                let x = finish.x-start.x, y = finish.y-start.y
                if tool == .arrow || tool == .line {
                    let snap = CGFloat.pi/4
                    let angle = (atan2(y,x)/snap).rounded()*snap
                    finish = CGPoint(x:start.x+hypot(x,y)*cos(angle),y:start.y+hypot(x,y)*sin(angle))
                } else {
                    let side = min(abs(x),abs(y))
                    finish = CGPoint(x:start.x+(x<0 ? -side:side),y:start.y+(y<0 ? -side:side))
                }
            }
            if tool == .pen { points.append(finish) } else { points = [start,finish] }
            let n = edits.filter { if case .mark(let m) = $0 { return m.tool == .step }; return false }.count
            draft = Mark(tool:tool,points:points,color:ink,width:weight,text:tool == .step ? String(n+1) : "")
        }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        mouseDragged(with:event)
        if let moving,let draft {
            checkpoint()
            edits[moving] = .mark(draft)
            self.moving = nil
            original = nil
        } else if let pending {
            checkpoint()
            edits.append(.cover(pending))
        } else if var draft {
            if tool == .text {
                guard let text = askText(), !text.isEmpty else { cancelDrag(); return }
                draft.text = text
            }
            if tool == .crop {
                guard draft.rect.width >= 2, draft.rect.height >= 2 else { cancelDrag(); return }
                zoom = 1
                pan = .zero
                tool = .mask
            } else if tool != .text && tool != .step && draft.points.allSatisfy({$0 == draft.points[0]}) {
                cancelDrag()
                return
            }
            checkpoint()
            edits.append(.mark(draft))
        }
        pending = nil
        draft = nil
        start = nil
        refresh()
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hovering = true
        needsDisplay = true
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { hovering = false; needsDisplay = true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hovering = false
        needsDisplay = true
        dropped(sender.draggingPasteboard)
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        bounds.clip()
        if raster == nil {
            sky(bounds)
            let mid = bounds.midX, y = bounds.midY
            for (x,h,w) in [(0.09,0.19,175.0),(0.92,0.34,207),(0.22,0.46,75),(0.82,0.08,72)] {
                cloud(CGPoint(x:x*bounds.width,y:h*bounds.height),w,.white)
            }
            for n in 1...44 {
                let d = CGFloat(2+n%5)
                box(CGRect(x:CGFloat((n*571)%997)*bounds.width/997,y:CGFloat((n*191)%557)*bounds.height/557,width:d,height:d),NSColor.white.withAlphaComponent(0.9),d/2)
            }
            for i in -1...9 {
                cloud(CGPoint(x:CGFloat(i)*bounds.width/8,y:bounds.height+12),CGFloat(140+abs(i*83)%120),.white)
            }
            let panel = CGRect(x:mid-222,y:y-19,width:444,height:211)
            let border = NSColor(hex:0x162338)
            box(panel.offsetBy(dx:4,dy:5),border,26)
            box(panel,.surface,26,border:border)
            croc.draw(in:CGRect(x:mid-94,y:y-188,width:188,height:188),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            label("把截图拖到这里",CGPoint(x:mid,y:y+24),25,.ink,.bold,center:true)
            label("标注重点、遮挡隐私，或贴到屏幕上",CGPoint(x:mid,y:y+58),14,.muted,center:true)
            if hovering { box(bounds.insetBy(dx:8,dy:8),NSColor.accent.withAlphaComponent(0.12),12,border:.accent) }
            return
        }
        box(bounds,.paper)
        NSColor.hairline.setFill()
        for x in stride(from: 10, to:Int(bounds.width), by:20) {
            for y in stride(from: 10, to:Int(bounds.height), by:20) {
                NSBezierPath(ovalIn:CGRect(x:CGFloat(x),y:CGFloat(y),width:1.4,height:1.4)).fill()
            }
        }
        if let cached {
            let r = imageRect
            drawShadow(15) { box(r,.white) }
            cached.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            if let draft {
                NSGraphicsContext.saveGraphicsState()
                r.clip()
                let transform = NSAffineTransform()
                transform.translateX(by:r.minX,yBy:r.minY)
                transform.scale(by:scale)
                transform.concat()
                draft.draw()
                NSGraphicsContext.restoreGraphicsState()
            }
            if let pending {
                func viewRect(_ rect:CGRect) -> CGRect {
                    CGRect(x:r.minX+rect.minX*scale,y:r.minY+rect.minY*scale,width:rect.width*scale,height:rect.height*scale)
                }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.shouldAntialias = false
                pending.cells { cell, color in
                    NSColor(hex:color).setFill()
                    viewRect(cell).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
                box(viewRect(pending.rect).insetBy(dx:-1,dy:-1),.clear,1,border:.accent)
            }
        } else {
            label("无法生成预览，请重新导入",CGPoint(x:bounds.midX,y:bounds.midY),16,.ink,center:true)
        }
        if hovering { box(bounds.insetBy(dx:8,dy:8),NSColor.accent.withAlphaComponent(0.1),12,border:.accent) }
    }
}
