import AppKit
import Carbon.HIToolbox

@main
enum Workflow {
    static func snapshot(_ view:NSView,_ name:String) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name).png"))
    }
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let c = AppController()
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        c.board = pb
        c.prepare()
        c.registerShortcut()
        print(c.editor.hotkeyOK ? "全局快捷键 ⌃⌥G 注册成功" : "全局快捷键已被占用")
        c.shortcuts.unregister()
        let editor = c.editor
        let canvas = editor.canvas
        let window = c.window
        window.appearance = NSAppearance(named:.aqua)
        window.setFrameOrigin(CGPoint(x:-4000,y:-4000))
        window.orderBack(nil)
        try snapshot(window.contentView!.superview!, "welcome")
        func key(_ code:Int, _ flags:NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",
                isARepeat:false,keyCode:UInt16(code))!
            precondition(c.handle(event))
        }
        func drag(_ rect:CGRect) {
            let r = canvas.imageRect
            let start = CGPoint(x:r.minX+rect.minX*canvas.scale*2,y:r.minY+rect.minY*canvas.scale*2)
            let end = CGPoint(x:r.minX+rect.maxX*canvas.scale*2,y:r.minY+rect.maxY*canvas.scale*2)
            for (type,pt) in [(NSEvent.EventType.leftMouseDown,start),(.leftMouseDragged,end),(.leftMouseUp,end)] {
                let e = NSEvent.mouseEvent(with:type,location:canvas.convert(pt,to:nil),modifierFlags:[],timestamp:0,
                    windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(e)
            }
        }
        var intervals = [Double]()
        for sample in Sample.allCases {
            var last:Data?
            for number in ["138 0000 1234","139 9876 5678","137 8888 7777"] {
                let source = sample.png(number)
                try Clipboard.write(source,to:pb)
                let start = Date()
                window.orderBack(nil)
                canvas.replace(try Clipboard.read(pb))
                editor.layoutSubtreeIfNeeded()
                if sample == .admin { canvas.magnify(1.5) }
                drag(sample.target)
                precondition(canvas.masks.count == 1)
                key(kVK_ANSI_Z,.command)
                precondition(canvas.masks.isEmpty)
                key(kVK_ANSI_Z,[.command,.shift])
                precondition(canvas.masks.count == 1)
                key(kVK_Return)
                let limit = Date(timeIntervalSinceNow:5)
                while editor.busy && Date() < limit {
                    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.005))
                }
                precondition(canvas.raster == nil && !editor.busy)
                let pasted = try Clipboard.read(pb)
                intervals.append(Date().timeIntervalSince(start))
                precondition(pasted.size == CGSize(width:1600,height:920))
                let types = pb.pasteboardItems!.first!.types
                precondition(types == [.png], "剪贴板格式异常 \(types)")
                let output = pb.data(forType:.png)!
                precondition(output != source)
                if let last { precondition(output == last,"更换号码后导出不一致") }
                last = output
                if number == "137 8888 7777" {
                    window.orderBack(nil)
                    canvas.replace(try Raster(source))
                    editor.layoutSubtreeIfNeeded()
                    drag(sample.target)
                    try snapshot(window.contentView!.superview!,"sample-\(sample.rawValue)")
                    for case let b as ActionButton in editor.subviews where !b.isHidden {
                        let p = editor.convert(CGPoint(x:b.frame.midX,y:b.frame.midY),to:nil)
                        precondition(window.contentView!.superview!.hitTest(p) === b,"按钮被遮挡")
                    }
                    if sample == .chat {
                        window.appearance = NSAppearance(named:.darkAqua)
                        try snapshot(editor,"dark")
                        window.appearance = NSAppearance(named:.aqua)
                    }
                }
            }
            print("通过：\(sample.name)三组号码替换、缩放与事件、剪贴板回读")
        }
        print("9 次自动处理耗时中位数 \(Int(intervals.sorted()[4]*1000)) 毫秒（不含人工操作）")
        try FeatureChecks.run(c)
        try Advanced.run(c)
        if #available(macOS 15.0,*) { try ScreenCheck.verify() }
    }
}
