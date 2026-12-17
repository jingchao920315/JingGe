import AppKit

private final class Rows:NSView {
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        for y in 0..<Int(bounds.height) {
            let c = UInt32((y*7919+21323)%0xFFFFFF)
            NSColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:1).setFill()
            CGRect(x:0,y:y,width:520,height:1).fill()
        }
        NSColor.white.setFill()
        CGRect(x:86,y:0,width:348,height:1080).fill()
        for n in 0..<18 {
            let str = "净格 · 滚动测试    第 \(n+1) 行"
            (str as NSString).draw(at:CGPoint(x:126,y:60*n+15),withAttributes:[.font:NSFont.boldSystemFont(ofSize:20),.foregroundColor:NSColor.systemTeal])
        }
    }
}

enum Fixture {
    static func make(_ rect:CGRect) -> NSWindow {
        let win = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        win.title = "净格滚动测试"
        win.level = .floating
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        let scroller = NSScrollView(frame:CGRect(origin:.zero,size:rect.size))
        scroller.hasVerticalScroller = false
        scroller.verticalScrollElasticity = .none
        scroller.documentView = Rows(frame:CGRect(x:0,y:0,width:520,height:1080))
        win.contentView = scroller
        win.orderFrontRegardless()
        return win
    }
}
#if FIXTURE
@main enum FixtureApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let f = NSScreen.screens[0].frame
        let w = Fixture.make(CGRect(x:f.minX+92,y:f.maxY-520,width:520,height:360))
        if CommandLine.arguments.contains("--green") {
            w.contentView = GreenView(frame:w.contentView!.bounds)
            w.displayIfNeeded()
        }
        print(w.windowNumber)
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline:.now()+22) { app.terminate(nil) }
        app.run()
    }
}
#endif

final class GreenView:NSView {
    override var isOpaque:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(srgbRed:0,green:1,blue:0,alpha:1).setFill()
        bounds.fill()
    }
}
