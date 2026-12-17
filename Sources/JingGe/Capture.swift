import AppKit
import ScreenCaptureKit
import SwiftUI

struct Region {
    let id: CGDirectDisplayID
    let rect: CGRect
    let scale: CGFloat
    let screen: CGRect
    var ownWindow:CGWindowID?

    init(_ display:NSScreen,_ area:CGRect? = nil) {
        id = (display.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        screen = display.frame
        scale = display.backingScaleFactor
        rect = (area ?? CGRect(origin:.zero,size:screen.size)).integral
    }
    static var current:NSScreen {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
    }

    func source(including windows:[CGWindowID] = []) async throws -> (SCContentFilter,SCStreamConfiguration) {
        func available(_ visible:Bool) async throws -> SCShareableContent {
            if ownWindow != nil {
                if #available(macOS 14.4,*) { return try await SCShareableContent.currentProcess }
                throw ShotError.message("当前系统无法单独采集净格窗口")
            }
            return try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:visible)
        }
        var content = try await available(true)
        let required = Set(windows)
        for _ in 0..<10 {
            if required.isSubset(of:content.windows.map(\.windowID)) { break }
            try await Task.sleep(nanoseconds:60_000_000)
            content = try await available(false)
        }
        guard required.isSubset(of:content.windows.map(\.windowID)) else {
            throw ShotError.message("录屏浮层未就绪，请重新开始录制")
        }
        guard let display = content.displays.first(where:{$0.displayID==id}) else {
            throw ShotError.message("显示器已断开，请重新选区")
        }
        let excluded = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let layers = content.windows.filter{required.contains($0.windowID)}
        let filter:SCContentFilter
        if let ownWindow {
            guard let base = content.windows.first(where:{$0.windowID == ownWindow && $0.owningApplication?.processID == getpid()}) else {
                throw ShotError.message("待采集的净格窗口已关闭")
            }
            filter = SCContentFilter(display:display,including:[base]+layers)
        } else {
            filter = SCContentFilter(display:display,excludingApplications:excluded,exceptingWindows:layers)
        }
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int(rect.width*scale)
        config.height = Int(rect.height*scale)
        config.showsCursor = UserDefaults.standard.bool(forKey:"cursor")
        return (filter,config)
    }
}

private final class SelectWindow: NSPanel {
    override var canBecomeKey:Bool { true }
    override func cancelOperation(_ sender:Any?) { (contentView as? SelectorView)?.done(nil) }
}

private final class SelectorView:NSView {
    override var isFlipped:Bool { true }
    var done:(Region?)->Void = { _ in }
    var screen:NSScreen!
    var fixed:CGSize?
    var anchor:CGPoint?
    var cursor = CGPoint.zero
    var instruction = ""
    var ratio:CGFloat?
    override var acceptsFirstResponder:Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    var selection:CGRect {
        if let fixed {
            let w = min(bounds.width,fixed.width), h = min(bounds.height,fixed.height)
            return CGRect(x:max(0,min(bounds.width-w,cursor.x-w/2)),y:max(0,min(bounds.height-h,cursor.y-h/2)),width:w,height:h)
        }
        guard let a = anchor else { return .zero }
        var dx = cursor.x-a.x,dy = cursor.y-a.y
        if let ratio {
            let availableX = dx >= 0 ? bounds.maxX-a.x:a.x
            let availableY = dy >= 0 ? bounds.maxY-a.y:a.y
            let h = min(availableX/ratio,availableY,max(abs(dx)/ratio,abs(dy)))
            dy = dy < 0 ? -h:h
            dx = (dx < 0 ? -1:1)*h*ratio
        }
        return CGRect(x:a.x,y:a.y,width:dx,height:dy).standardized.intersection(bounds)
    }
    override func draw(_ dirtyRect:NSRect) {
        let r = selection
        let path = NSBezierPath(rect:bounds)
        path.appendRect(r)
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.32).setFill()
        path.fill()
        if !r.isEmpty { box(r,NSColor.white.withAlphaComponent(0.01),0,border:.systemMint) }
        if UserDefaults.standard.bool(forKey:"crosshair") {
            NSColor.white.withAlphaComponent(0.45).setFill()
            CGRect(x:0,y:cursor.y,width:bounds.width,height:1).fill()
            CGRect(x:cursor.x,y:0,width:1,height:bounds.height).fill()
        }
        let info = r.isEmpty ? instruction : "\(Int(r.width*screen.backingScaleFactor)) × \(Int(r.height*screen.backingScaleFactor)) px"
        let y:CGFloat = cursor.y < 85 ? bounds.height-70 : 32
        box(CGRect(x:bounds.midX-190,y:y,width:380,height:40),NSColor.black.withAlphaComponent(0.8),12)
        label(info+"     ·     Esc 取消",CGPoint(x:bounds.midX,y:y+20),14,.white,.medium,center:true)
    }
    override func mouseMoved(with event:NSEvent) {
        cursor = convert(event.locationInWindow,from:nil)
        needsDisplay = true
        if window?.isKeyWindow == false { window?.makeKey() }
    }
    override func mouseDown(with event:NSEvent) { mouseMoved(with:event); anchor = cursor }
    override func mouseDragged(with event:NSEvent) { mouseMoved(with:event) }
    override func mouseUp(with event:NSEvent) {
        mouseMoved(with:event)
        if selection.width >= 3 && selection.height >= 3 { done(Region(screen,selection)) }
        else { anchor = nil }
    }
    override func rightMouseDown(with event:NSEvent) { if UserDefaults.standard.bool(forKey:"rightCancel") { done(nil) } }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 { done(nil); return }
        guard fixed == nil,let key = event.charactersIgnoringModifiers,let n = Int(key),(0...5).contains(n) else { return }
        let ratios:[CGFloat?] = [nil,1,4/3,16/9,3/4,9/16]
        ratio = ratios[n]
        needsDisplay = true
    }
}

final class RegionPicker {
    private var windows = [SelectWindow]()
    @MainActor func select(_ prompt:String, fixed:CGSize? = nil) async -> Region? {
        await withCheckedContinuation { continuation in
            NSApp.activate(ignoringOtherApps:true)
            for screen in NSScreen.screens {
                let w = SelectWindow(contentRect:screen.frame,styleMask:[.borderless],backing:.buffered,defer:false)
                w.level = .screenSaver
                w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
                w.backgroundColor = .clear
                w.isOpaque = false
                w.hasShadow = false
                w.hidesOnDeactivate = false
                w.acceptsMouseMovedEvents = true
                let v = SelectorView(frame:CGRect(origin:.zero,size:screen.frame.size))
                v.screen = screen
                v.instruction = prompt
                v.fixed = fixed
                v.done = { [self] value in
                    guard !windows.isEmpty else { return }
                    for win in windows { win.orderOut(nil); win.contentView = nil }
                    windows.removeAll()
                    continuation.resume(returning:value)
                }
                w.contentView = v
                windows.append(w)
                w.orderFrontRegardless()
                w.makeFirstResponder(v)
                if screen == Region.current { w.makeKey() }
            }
        }
    }
}

struct ScrollTarget:Equatable {
    let pid:pid_t
    let id:CGWindowID
    let point:CGPoint

    static func locate(_ region:Region) -> Self? {
        if let id = region.ownWindow {
            guard let w = NSApp.window(withWindowNumber:Int(id)), w.isVisible else { return nil }
            return Self(pid:getpid(),id:id,point:CGPoint(x:w.frame.midX,y:w.frame.midY))
        }
        // 使用系统命中测试排除透明、允许鼠标穿透的全屏浮层。
        let local = CGPoint(x:region.screen.minX+region.rect.midX,y:region.screen.maxY-region.rect.midY)
        let point = CGPoint(x:local.x,y:(NSScreen.screens.first?.frame.maxY ?? 0)-local.y)
        var below = 0
        for _ in 0..<16 {
            let number = NSWindow.windowNumber(at:local,belowWindowWithWindowNumber:below)
            guard number > 0,number != below else { return nil }
            below = number
            let id = CGWindowID(number)
            guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow,id) as? [[String:Any]],
                  let pid = list.first?[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            if pid != getpid() { return Self(pid:pid,id:id,point:point) }
        }
        return nil
    }
    func send(_ points:Int32) throws {
        guard pid == getpid() || CGPreflightPostEventAccess(),let event = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,
            wheelCount:1,wheel1:-points,wheel2:0,wheel3:0) else {
            throw ShotError.message("无法滚动，请检查辅助功能权限")
        }
        event.location = point
        if pid == getpid() {
            guard let w = NSApp.window(withWindowNumber:Int(id)),let view = w.contentView as? NSScrollView,
                  let wheel = NSEvent(cgEvent:event) else { throw ShotError.message("无法滚动当前窗口") }
            view.scrollWheel(with:wheel)
        } else {
            // postToPid 的滚轮事件缺少窗口号，AppKit 不会把它分发给滚动视图。
            let local = CGPoint(x:point.x,y:(NSScreen.screens.first?.frame.maxY ?? 0)-point.y)
            guard NSWindow.windowNumber(at:local,belowWindowWithWindowNumber:0) == Int(id) else {
                throw ShotError.message("选区中心被遮挡，请移开浮窗再继续")
            }
            event.flags = []
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer,value:Int64(id))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,value:Int64(id))
            event.setIntegerValueField(.eventTargetUnixProcessID,value:Int64(pid))
            event.post(tap:.cghidEventTap)
        }
    }
}

final class LongSession:ObservableObject {
    @Published var hint = "请在选区内缓慢向下滚动"
    @Published var size = ""
    var finish = false, cancel = false
    @Published var automatic = false
    @Published var preview:CGImage?
    private var idleFrames = 0
    private let prefs = UserDefaults.standard
    private var target:ScrollTarget?
    private var interval:Int { min(1800,max(300,prefs.integer(forKey:"scrollDelay"))) }
    private var step:Int { min(50,max(10,prefs.integer(forKey:"scrollStep"))) }
    func toggleAuto() {
        if automatic { automatic = false; hint = "已切换为手动滚动"; return }
        guard target?.pid == getpid() || CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            hint = "自动滚动需要辅助功能权限，仍可手动滚动"
            return
        }
        guard target != nil else { hint = "选区中心没有可滚动的窗口"; return }
        automatic = true
        idleFrames = 0
        hint = "正在自动向下滚动"
    }
    private func advance(_ region:Region) -> Bool {
        guard let target, target == ScrollTarget.locate(region) else {
            automatic = false
            hint = "选区中心窗口已切换，自动滚动已停止"
            return false
        }
        if prefs.bool(forKey:"scrollHover") {
            let box = CGRect(x:region.screen.minX+region.rect.minX,y:region.screen.maxY-region.rect.maxY,
                             width:region.rect.width,height:region.rect.height)
            guard box.contains(NSEvent.mouseLocation) else { hint = "移入选区继续自动滚动"; return false }
        }
        do {
            try target.send(Int32(max(4,region.rect.height*CGFloat(step)/100)))
            return true
        } catch { automatic = false; hint = error.localizedDescription; return false }
    }
    private func refresh(_ stack:ScrollStack,_ frame:CGImage) {
        size = "\(stack.width) × \(stack.height) px  ·  \(stack.count) 帧"
        guard prefs.bool(forKey:"scrollPreview") else { return }
        let factor = min(140/CGFloat(frame.width),92/CGFloat(frame.height))
        let w = max(1,Int(CGFloat(frame.width)*factor)),h = max(1,Int(CGFloat(frame.height)*factor))
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:Raster.space,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(frame,in:CGRect(x:0,y:0,width:w,height:h))
        preview = ctx.makeImage()
    }
    var panel:NSPanel?
    @MainActor func run(_ region:Region) async throws -> CGImage? {
        let stack = ScrollStack()
        let w = NSPanel(contentRect:CGRect(x:0,y:0,width:620,height:72),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel = w
        w.level = .floating
        w.hidesOnDeactivate = false
        w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        w.isMovableByWindowBackground = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.contentView = NSHostingView(rootView:ScrollHUD(session:self))
        let f = region.screen
        w.setFrameOrigin(CGPoint(x:f.midX-310,y:region.rect.minY > 108 ? f.maxY-108 : f.minY+28))
        defer { w.orderOut(nil); w.contentView = nil; panel = nil; automatic = false }
        target = ScrollTarget.locate(region)
        let (filter,config) = try await region.source()
        config.showsCursor = false
        func grab() async throws -> CGImage {
            try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        }
        let first = try await grab()
        try stack.add(first)
        refresh(stack,first)
        w.orderFrontRegardless()
        if prefs.bool(forKey:"scrollAuto") { toggleAuto() }
        while !cancel && !finish {
            let stepped = automatic && advance(region)
            try await Task.sleep(nanoseconds:UInt64(stepped ? interval:330)*1_000_000)
            if cancel { break }
            if target != nil && target != ScrollTarget.locate(region) {
                automatic = false
                hint = "窗口发生变化，已暂停采集"
                continue
            }
            var frame = try await grab()
            do {
                let shift:Int
                do { shift = try stack.add(frame) }
                catch ImageFailure.large { throw ImageFailure.large }
                catch {
                    // 等待惯性滚动或延迟加载结束，再对同一位置取帧。
                    try await Task.sleep(nanoseconds:320_000_000)
                    guard !cancel, target == ScrollTarget.locate(region) else { continue }
                    frame = try await grab()
                    shift = try stack.add(frame)
                }
                if shift > 0 {
                    idleFrames = 0
                    hint = automatic ? "正在自动向下滚动":"已拼接，可继续向下滚动"
                    refresh(stack,frame)
                } else if stepped && automatic {
                    idleFrames += 1
                    if idleFrames >= (interval < 550 ? 5:3) {
                        automatic = false
                        hint = stack.count > 1 ? "画面不再变化，请检查后完成":"页面没有滚动，请尝试手动滚动"
                        if stack.count > 1 && prefs.bool(forKey:"scrollFinish") { finish = true }
                    }
                }
            } catch ImageFailure.large { hint = "已达像素上限，请完成拼接"; finish = true }
            catch { automatic = false; hint = error.localizedDescription }
        }
        return cancel ? nil : try stack.result()
    }
}

private struct ScrollHUD: View {
    @ObservedObject var session:LongSession
    var body:some View {
        HStack(spacing:14) {
            if let frame = session.preview {
                Image(decorative:frame,scale:2).resizable().scaledToFit().frame(width:70,height:46).clipShape(RoundedRectangle(cornerRadius:5))
            } else { Image(systemName:"arrow.down.to.line.compact").font(.title2) }
            VStack(alignment:.leading,spacing:4) {
                Text(session.hint).lineLimit(2)
                Text(session.size).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button(session.automatic ? "手动":"自动滚动") { session.toggleAuto() }
            Button("取消") { session.cancel = true }
            Button("完成") { session.finish = true }.buttonStyle(.borderedProminent)
        }.padding(14).frame(width:620,height:72).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
    }
}

struct WindowList:View {
    let windows:[SCWindow]
    let finish:([SCWindow])->Void
    @State var picked = [CGWindowID]()
    var body:some View {
        VStack(alignment:.leading) {
            Text("选择窗口").font(.title2.bold())
            Text("按勾选顺序从上到下拼接").foregroundStyle(.secondary)
            List(windows,id:\.windowID) { item in
                Button {
                    if picked.contains(item.windowID) { picked.removeAll{$0 == item.windowID} }
                    else { picked.append(item.windowID) }
                } label:{
                    HStack {
                        Image(systemName:picked.firstIndex(of:item.windowID).map {"\($0+1).circle.fill"} ?? "circle")
                        Text(item.owningApplication?.applicationName ?? "").bold()
                        Text(item.title ?? "").lineLimit(1)
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack { Spacer(); Button("取消") { finish([]) }
                Button("截取所选窗口") { finish(picked.compactMap { id in windows.first{$0.windowID == id} }) }
                    .disabled(picked.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:550,height:420)
    }
}
