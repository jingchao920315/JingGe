import AppKit
import SwiftUI
import ScreenCaptureKit

extension AppController {
    func setupMenus() {
        let main = NSMenu()
        let edit = NSMenu()
        for (title,action,key) in [("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a"),("撤销","undo:","z")] {
            edit.addItem(withTitle:title,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        main.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = main
    }
    func notice(_ message:String) {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = "净格"
        alert.informativeText = message
        alert.runModal()
    }
    func confirmOutput()->Bool {
        guard !editor.canvas.dragging,editor.canvas.output != nil else { return false }
        if !editor.canvas.masks.isEmpty || UserDefaults.standard.bool(forKey:"skipWarning") { return true }
        let alert = NSAlert()
        alert.messageText = "图片未做隐私遮挡"
        alert.informativeText = "普通标注不能替代马赛克。确认没有需要隐藏的信息后再继续。"
        alert.addButton(withTitle:"返回编辑")
        alert.addButton(withTitle:"继续输出")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func textPrompt()->String? {
        let a = NSAlert()
        a.messageText = "文字标注"
        let field = NSTextField(frame:CGRect(x:0,y:0,width:350,height:30))
        field.placeholderString = "输入文字"
        a.accessoryView = field
        a.addButton(withTitle:"添加")
        a.addButton(withTitle:"取消")
        a.window.initialFirstResponder = field
        return a.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }
    @discardableResult
    func present<V:View>(_ title:String,_ view:V) -> NSWindow {
        let w = secondary[title] ?? NSWindow(contentRect:.zero,styleMask:[.titled,.closable,.miniaturizable],
                                            backing:.buffered,defer:false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        let host = NSHostingView(rootView:view)
        w.contentView = host
        w.setContentSize(host.fittingSize)
        w.center()
        secondary[title] = w
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
        return w
    }
    func remember(_ url:URL) { UserDefaults.standard.set(url.deletingLastPathComponent().path,forKey:"lastFolder") }
    var saveFolder:URL {
        if let path = UserDefaults.standard.string(forKey:"lastFolder"),FileManager.default.fileExists(atPath:path) {
            return URL(fileURLWithPath:path)
        }
        return FileManager.default.urls(for:.picturesDirectory,in:.userDomainMask)[0]
    }
    func mergeFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png,.jpeg,.tiff]
        panel.message = "选择两张以上同尺寸截图，按文件名自然顺序去重拼接。相邻画面需部分重叠。"
        guard panel.runModal() == .OK else { return }
        do {
            let stack = ScrollStack()
            for url in panel.urls.sorted(by:{$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}) {
                try stack.add(Raster(Data(contentsOf:url)).image)
            }
            guard stack.count > 1 else { throw ShotError.message("需要至少两张不同的截图") }
            load { try Raster(pixels:stack.result()) }
        } catch { notice(error.localizedDescription) }
    }

    func beginCapture(_ cmd:Command,device:Device? = nil) {
        guard !picking, !editor.canvas.dragging else { return }
        if cmd == .video && recorder.active { notice("请先结束当前录制"); return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            let alert = NSAlert()
            alert.messageText = "需要屏幕录制权限"
            alert.informativeText = "请允许净格读取所选屏幕，再按系统提示重新打开净格。"
            alert.addButton(withTitle:"前往系统设置")
            alert.addButton(withTitle:"取消")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            return
        }
        picking = true
        let wasVisible = window.isVisible
        let active = NSWorkspace.shared.frontmostApplication
        let screen = Region.current
        let mouse = NSEvent.mouseLocation
        if cmd == .frame { secondary["偏好设置"]?.orderOut(nil) }
        window.orderOut(nil)
        Task { @MainActor in
            var restore = wasVisible
            defer {
                picking = false
                longSession = nil
                if restore { show() }
            }
            do {
                let prefs = UserDefaults.standard
                try await Task.sleep(nanoseconds:160_000_000)
                let pixels:CGImage
                if cmd == .multi || cmd == .window {
                    guard let result = try await self.captureWindows(cmd == .multi,mouse) else { return }
                    pixels = result
                } else {
                    let region:Region
                    switch cmd {
                    case .frame:
                        guard let device,let shot = await DeviceFinder.pick(device,screen:screen) else { return }
                        region = shot
                        let delay = max(0,min(20,prefs.integer(forKey:"frameDelay")))
                        try await Task.sleep(nanoseconds:UInt64(delay)*1_000_000_000+140_000_000)
                    case .timed:
                        try await Task.sleep(nanoseconds:UInt64(max(1,prefs.integer(forKey:"delay")))*1_000_000_000)
                        region = Region(screen)
                    case .ocr,.translate:
                        if prefs.bool(forKey:"ocrFixed"),let fixed = savedOCR { region = fixed }
                        else {
                            guard let area = await RegionPicker().select("框选要识别的文字或二维码") else { return }
                            region = area
                            savedOCR = area
                        }
                    case .last:
                        guard let lastRegion else { throw ShotError.message("请先截取一次区域") }
                        region = lastRegion
                    default:
                        let fixed = cmd == .fixed ? CGSize(width:max(10,prefs.integer(forKey:"wide")),height:max(10,prefs.integer(forKey:"tall"))) : nil
                        let prompt = cmd == .scroll ? "框选滚动内容，避开固定栏" : cmd == .fixed ? "单击确定截图位置" : cmd.title+" · 拖动框选"
                        guard let picked = await RegionPicker().select(prompt,fixed:fixed) else { return }
                        region = picked
                    }
                    lastRegion = region
                    if cmd == .scroll {
                        let session = LongSession()
                        longSession = session
                        active?.activate(options:[])
                        guard let result = try await session.run(region) else { return }
                        pixels = result
                    } else {
                        if cmd == .video {
                            try await recorder.video(region)
                            restore = wasVisible && !recorder.videoActive
                            return
                        }
                        let (filter,config) = try await region.source()
                        pixels = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                    }
                }
                if prefs.bool(forKey:cmd == .timed ? "timedSound":"sound") { NSSound(named:"Tink")?.play() }
                if cmd == .ocr || cmd == .translate {
                    restore = false
                    recognize(pixels,translate:cmd == .translate)
                } else if cmd == .quick {
                    try Clipboard.write(Raster.png(Raster(pixels:pixels).rendered([])),to:board)
                    restore = false
                    active?.activate(options:[])
                } else {
                    let result:CGImage
                    if let device {
                        result = try device.render(pixels,scale:max(1,CGFloat(pixels.width)/device.viewport.width),fill:true,watermark:prefs.string(forKey:"watermark") ?? "")
                    } else if prefs.bool(forKey:"onlyModified") && [.window,.multi,.timed].contains(cmd) {
                        result = pixels
                    } else { result = try Raster(pixels:pixels).decorated(frame:false) }
                    restore = false
                    try deliver(result)
                    if active?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previous = active }
                }
            } catch { notice(error.localizedDescription) }
        }
    }

    @MainActor func captureWindows(_ multi:Bool,_ mouse:CGPoint) async throws -> CGImage? {
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let available = content.windows.filter { $0.windowLayer == 0 && $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier && $0.frame.width>30 && $0.frame.height>30 }
        let picked:[SCWindow]
        if multi {
            picked = await withCheckedContinuation { continuation in
                let name = "多窗口截图"
                let view = WindowList(windows:available) { list in
                    self.secondary.removeValue(forKey:name)?.orderOut(nil)
                    continuation.resume(returning:list)
                }
                let panel = present(name,view)
                panel.styleMask = [.titled]
            }
        } else {
            let pt = CGPoint(x:mouse.x,y:(NSScreen.screens.first?.frame.maxY ?? 0)-mouse.y)
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
            let ordered = info.compactMap { item in available.first { $0.windowID == item[kCGWindowNumber as String] as? UInt32 } }
            guard let hit = ordered.first(where:{$0.frame.contains(pt)}) else { throw ShotError.message("鼠标下没有可截取的窗口") }
            picked = [hit]
        }
        if picked.isEmpty { return nil }
        var images = [CGImage]()
        for window in picked {
            let filter = SCContentFilter(desktopIndependentWindow:window)
            let cfg = SCStreamConfiguration()
            cfg.width = Int(window.frame.width*CGFloat(filter.pointPixelScale))
            cfg.height = Int(window.frame.height*CGFloat(filter.pointPixelScale))
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = true
            images.append(try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg))
        }
        return try ScrollStack.stack(images)
    }
}
