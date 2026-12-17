import AppKit
import SwiftUI

enum FeatureChecks {
    static func run(_ c:AppController) throws {
        let prefs = UserDefaults.standard
        let samples = try [Sample.chat,Sample.admin,Sample.design].map { try Raster($0.png()).image }
        let all = try ScrollStack.stack(samples)
        let stack = ScrollStack()
        for top in [0,212,504,620,811,992,1220,1521,1760] {
            let frame = all.cropping(to:CGRect(x:0,y:top,width:1600,height:1000))!
            try stack.add(frame)
            let repeated = try stack.add(frame)
            precondition(repeated == 0 && stack.height == top+1000)
        }
        let long = try Raster.png(stack.result())
        let expected = try Raster.png(all)
        precondition(long == expected)
        try long.write(to:URL(fileURLWithPath:".build/long.png"))
        print("通过：长图 9 段不等距滚动去重，成图与整图 PNG 逐字节相同")
        let sample = Sample.chat
        var first:Data?
        for number in ["138 0000 1234","139 8888 8888"] {
            let r = try Raster(sample.png(number))
            let area = sample.target
            let mask = Mask(CGPoint(x:area.minX*2,y:area.minY*2),CGPoint(x:area.maxX*2,y:area.maxY*2),size:r.size,style:.jade,step:12)!
            var actions:[Edit] = [.cover(mask)]
            for tool in Tool.allCases where tool != .mask {
                let p = tool == .crop ? [CGPoint(x:42,y:30),CGPoint(x:1510,y:827)] : [CGPoint(x:915,y:495),CGPoint(x:982,y:530)]
                actions.append(.mark(Mark(tool:tool,points:p,color:0xFF1717,width:6,text:"测试")))
            }
            let result = try r.apply(actions)
            precondition(result.width == 1468 && result.height == 797)
            let data = try Raster.png(result)
            if let first { precondition(first == data) }
            first = data
        }
        print("通过：全套标注与裁剪混用时，替换被遮挡原文后 PNG 仍然相同")
        let image = try Raster(pixels:samples[0]).decorated(frame:true)
        precondition(image.width == 1720 && image.height == 1094)
        let markers = try Reader.lines(samples[0])
        precondition(markers.contains("138") || markers.contains("1234"))
        print("通过：带壳尺寸、Vision 识别模拟截图")
        let canvas = c.editor.canvas
        canvas.replace(try Raster(pixels:samples[0]))
        c.editor.layoutSubtreeIfNeeded()
        func add(_ tool:Tool,_ a:CGPoint,_ b:CGPoint,_ flags:NSEvent.ModifierFlags = []) {
            canvas.tool = tool
            for (type,p) in [(NSEvent.EventType.leftMouseDown,a),(.leftMouseDragged,b),(.leftMouseUp,b)] {
                let r = canvas.imageRect
                let pos = CGPoint(x:r.minX+p.x*canvas.scale,y:r.minY+p.y*canvas.scale)
                let e = NSEvent.mouseEvent(with:type,location:canvas.convert(pos,to:nil),modifierFlags:flags,timestamp:0,
                    windowNumber:c.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                c.window.sendEvent(e)
            }
        }
        add(.mask,CGPoint(x:372,y:498),CGPoint(x:728,y:568))
        add(.arrow,CGPoint(x:988,y:441),CGPoint(x:760,y:530))
        add(.box,CGPoint(x:202,y:488),CGPoint(x:752,y:580))
        add(.step,CGPoint(x:1022,y:433),CGPoint(x:1022,y:433))
        precondition(canvas.edits.count == 4)
        canvas.undo()
        precondition(canvas.edits.count == 3)
        canvas.redo()
        try Workflow.snapshot(c.window.contentView!.superview!,"markup")
        let original = canvas.edits
        add(.step,CGPoint(x:1022,y:433),CGPoint(x:1082,y:493),.option)
        precondition(canvas.edits.count == original.count && canvas.edits != original)
        canvas.undo()
        precondition(canvas.edits == original)
        c.pins.app = c
        let flattened = try Raster.png(canvas.output!)
        c.pins.pin(flattened)
        precondition(c.pins.panels.count == 1 && c.pins.panels.first?.level == .floating)
        c.pins.toggle()
        precondition(!c.pins.panels[0].isVisible)
        c.pins.copy(flattened)
        precondition(c.board.data(forType:.png) == flattened)
        let pin = c.pins.panels[0].contentView as! PinView
        for op in [7,8,9] {
            let item = NSMenuItem()
            item.tag = op
            for _ in 0..<(op == 9 ? 4:2) { pin.act(item) }
            let original = try Raster(flattened), restored = try Raster(pin.data)
            let before = try Raster.png(original.image),after = try Raster.png(restored.image)
            precondition(before == after)
        }
        print("通过：水平、垂直翻转两次及旋转四次还原贴图")
        c.pins.panels[0].close()
        precondition(c.pins.panels.isEmpty)
        if !prefs.bool(forKey:"privateMode") { precondition(c.pins.history.count == 1) }
        add(.crop,CGPoint(x:200,y:200),CGPoint(x:850,y:650))
        let cropped = canvas.pictureSize!
        add(.mask,CGPoint(x:20,y:25),CGPoint(x:1100,y:780))
        precondition(canvas.output != nil && canvas.masks.last!.rect.maxY == cropped.height && canvas.masks.last!.rect.maxX == cropped.width)
        canvas.undo(); canvas.undo()
        precondition(canvas.pictureSize == CGSize(width:1600,height:920))
        print("通过：标注事件、贴图置顶、隐藏、复制、关闭")
        let w = NSWindow(contentRect:CGRect(x:-4000,y:-4000,width:850,height:620),styleMask:[.titled],backing:.buffered,defer:false)
        w.appearance = NSAppearance(named:.darkAqua)
        w.contentView = NSHostingView(rootView:Preferences(app:c,selection:0))
        w.orderBack(nil)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.35))
        try Workflow.snapshot(w.contentView!,"settings")
        w.orderOut(nil)
        precondition(c.commandsMenu().items.count > 15)
        print("通过：偏好设置渲染、菜单构建")
    }
}
