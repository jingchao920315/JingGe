import AppKit
import Carbon.HIToolbox

enum Clipboard {
    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static func read(_ board: NSPasteboard) throws -> Raster {
        if let item = board.pasteboardItems?.first {
            if let path = item.string(forType:.fileURL), let url = URL(string:path), url.isFileURL {
                return try Raster(Data(contentsOf:url,options:.mappedIfSafe))
            }
            for type in [NSPasteboard.PasteboardType.png,.tiff,jpeg] {
                if let data = item.data(forType:type) {
                    do { return try Raster(data) } catch ImageFailure.invalid { continue }
                }
            }
        }
        throw ImageFailure.invalid
    }
    static func write(_ data:Data, to board:NSPasteboard) throws {
        let item = NSPasteboardItem()
        guard item.setData(data,forType:.png) else { throw ImageFailure.clipboard }
        board.clearContents()
        guard board.writeObjects([item]) else { throw ImageFailure.clipboard }
    }
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let editor = Editor(frame:CGRect(x:0,y:0,width:960,height:650))
    let window = NSWindow(contentRect:CGRect(x:0,y:0,width:960,height:650),
        styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
        backing:.buffered,defer:false)
    var board: NSPasteboard = .general
    var previous: NSRunningApplication?
    var status: NSStatusItem?
    let shortcuts = ShortcutStore()
    let recorder = Recorder()
    let pins = PinStore()
    var secondary = [String:NSWindow]()
    var picking = false
    var longSession:LongSession?
    var lastRegion:Region?
    var savedOCR:Region?
    let colorSampler = NSColorSampler()
    var keyboard: Any?
    var modifierMonitors = [Any]()
    private var savedEdits: [Edit] = []

    func prepare() {
        UserDefaults.standard.register(defaults:["rightCancel":true,"timedSound":true,"scrollStep":28,"scrollDelay":680,"scrollPreview":true,"pipSize":26,"keyDuration":1.2,"keySize":24,"imageQuality":0.92,"preferQR":true,"frameDelay":0,"deviceFill":true,"gifRate":10,"gifScale":0.5,"videoCursor":true,"crosshair":true,"delay":3,"wide":400,"tall":300,"pinOpacity":1.0,"pinLimit":16,"sound":false,"sysAudio":true,"fps":30,"fontWeight":6,"targetLanguage":"zh-Hans"])
        editor.onCommand = { [weak self] in self?.performCommand($0) }
        editor.onMenu = { [weak self] in self?.commandsMenu() ?? NSMenu() }
        editor.onDevice = { [weak self] in self?.gallery(current:true) }
        editor.onPin = { [weak self] in self?.pinEditor() }
        editor.onOCR = { [weak self] in self?.readEditor($0) }
        editor.canvas.askText = { [weak self] in self?.textPrompt() }
        window.title = "净格"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbar = NSToolbar(identifier:"JingGe")
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = CGSize(width:830,height:540)
        window.collectionBehavior = [.moveToActiveSpace,.fullScreenNone]
        window.delegate = self
        window.contentView = editor
        window.center()
        editor.onPaste = { [weak self] in self?.pasteImage() }
        editor.onOpen = { [weak self] in self?.openImage() }
        editor.onClose = { [weak self] in self?.clear() }
        editor.onCopy = { [weak self] in self?.export(save:false) }
        editor.onSave = { [weak self] in self?.export(save:true) }
        editor.onSample = { [weak self] sample in self?.load { try Raster(sample.png()) } }
        editor.canvas.dropped = { [weak self] board in self?.load { try Clipboard.read(board) } }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        prepare()
        recorder.app = self
        pins.app = self
        setupMenus()
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button = status?.button {
            let small = croc.copy() as! NSImage
            small.size = CGSize(width:20,height:20)
            button.image = small
            status?.length = 32
            button.toolTip = "净格 · 点击显示菜单，右键打开剪贴板截图"
            button.target = self
            button.action = #selector(statusAction)
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
        }
        registerShortcut()
        configureDoublePress()
        keyboard = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            guard let self, e.window === self.window, self.window.attachedSheet == nil else { return e }
            return self.handle(e) ? nil : e
        }
        show()
    }
    func handle(_ event:NSEvent) -> Bool {
        guard !editor.busy else { return true }
        let flags = event.modifierFlags.intersection([.command,.shift,.option,.control])
        if flags == [.command,.shift],event.keyCode == kVK_ANSI_Z { editor.canvas.redo(); return true }
        if flags == .command {
            switch Int(event.keyCode) {
            case kVK_ANSI_V: pasteImage()
            case kVK_ANSI_O: openImage()
            case kVK_ANSI_P: pinEditor()
            case kVK_ANSI_C: export(save:false)
            case kVK_ANSI_S: export(save:true)
            case kVK_ANSI_Z: editor.canvas.undo()
            case kVK_ANSI_W: window.performClose(nil)
            case kVK_ANSI_Q: NSApp.terminate(nil)
            case kVK_ANSI_Equal: editor.canvas.magnify(1.5)
            case kVK_ANSI_Minus: editor.canvas.magnify(1/1.5)
            case kVK_ANSI_0: editor.canvas.magnify(0)
            default: return false
            }
            return true
        }
        guard flags.isEmpty else { return false }
        if editor.canvas.raster != nil && !editor.canvas.dragging,let key = event.charactersIgnoringModifiers?.lowercased(),!key.isEmpty,
           let tool = Tool.allCases.first(where:{$0.key == key}) {
            editor.canvas.tool = tool
            editor.update()
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Return,kVK_ANSI_KeypadEnter:
            if editor.canvas.raster == nil { pasteImage() } else { export(save:false) }
        case kVK_Escape:
            if editor.canvas.dragging { editor.canvas.cancelDrag() } else { window.performClose(nil) }
        case kVK_Delete: editor.canvas.undo()
        default: return false
        }
        return true
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func show() {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous = app
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor.canvas)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        status?.isVisible = true
        show()
        return true
    }
    func allowDiscard() -> Bool {
        guard !editor.busy, !editor.canvas.dragging, window.attachedSheet == nil else { return false }
        if editor.canvas.edits.isEmpty || savedEdits == editor.canvas.edits { return true }
        let alert = NSAlert()
        alert.messageText = "放弃当前编辑？"
        alert.informativeText = "净格不会保留这次编辑。"
        alert.addButton(withTitle:"继续编辑")
        alert.addButton(withTitle:"放弃编辑")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func clear() {
        if allowDiscard() { editor.canvas.replace(nil); editor.status("") }
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { allowDiscard() }
    func windowWillClose(_ notification:Notification) { editor.canvas.replace(nil); editor.status("") }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if recorder.active { notice("请先停止录制并等待文件保存"); return .terminateCancel }
        return allowDiscard() ? .terminateNow : .terminateCancel
    }
    func load(_ make: () throws -> Raster) {
        show()
        guard window.attachedSheet == nil, NSApp.modalWindow == nil, !editor.busy else { return }
        do {
            let image = try make()
            guard allowDiscard() else { return }
            editor.status("")
            savedEdits = []
            editor.canvas.replace(image)
        } catch {
            editor.status(error is ImageFailure ? error.localizedDescription : "无法读取此图片")
        }
    }
    @objc func pasteImage() { load { try Clipboard.read(board) } }
    @objc func openImage() {
        show()
        guard window.attachedSheet == nil, !editor.busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png,.jpeg,.tiff]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for:window) { [weak self] response in
            if response == .OK, let url = panel.url {
                DispatchQueue.main.async { self?.load { try Raster(Data(contentsOf:url,options:.mappedIfSafe)) } }
            }
        }
    }
    func export(save:Bool) {
        guard let image = editor.canvas.output, !editor.busy, !editor.canvas.dragging,
              window.attachedSheet == nil else { return }
        let format = save ? Still.selected : .png
        let edits = editor.canvas.edits
        guard confirmOutput() else { return }
        editor.busy = true
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try Still.encode(image,as:format) }
            DispatchQueue.main.async { [self] in
                editor.busy = false
                do {
                    let data = try result.get()
                    if save {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [format]
                        let proposed = Still.path(format)
                        panel.directoryURL = proposed.deletingLastPathComponent()
                        panel.nameFieldStringValue = proposed.lastPathComponent
                        let write:(URL)->Void = { [weak self] url in
                            guard let self else { return }
                            do {
                                try data.write(to:url,options:.atomic)
                                self.savedEdits = edits
                                self.didSave(url)
                                if UserDefaults.standard.bool(forKey:"saveCopy") {
                                    self.pins.copy(try Raster.png(image))
                                    self.editor.status("图片已保存并复制")
                                } else { self.editor.status("图片已保存") }
                            } catch { self.editor.status("保存失败，请检查目录") }
                        }
                        if UserDefaults.standard.bool(forKey:"directSave") { write(proposed) }
                        else { panel.beginSheetModal(for:window) { response in
                            if response == .OK,let url = panel.url { write(url) }
                        } }
                    } else {
                        try Clipboard.write(data,to:board)
                        pins.remember(data,clipboard:true)
                        if UserDefaults.standard.bool(forKey:"keepOpen") { editor.status("PNG 已复制"); return }
                        window.orderOut(nil)
                        editor.canvas.replace(nil)
                        editor.status("")
                        previous?.activate(options:[])
                        previous = nil
                    }
                } catch { editor.status(error.localizedDescription) }
            }
        }
    }
}
