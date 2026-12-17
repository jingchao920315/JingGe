import AppKit
import Carbon.HIToolbox
import SwiftUI

enum Command:String,CaseIterable,Identifiable {
    case capture, paste, pin, scroll, fixed, last, window, timed, frame, multi, merge, quick
    case ocr, translate, color, video, audio, pause, drawVideo, library, hidePins, clipboard, folder, settings, hide, guide, quit
    var id:String { rawValue }
    var title:String {
        switch self {
        case .capture:return "选区截图"
        case .paste:return "编辑剪贴板截图"
        case .pin:return "从剪贴板贴图"
        case .scroll:return "滚动长截图"
        case .fixed:return "固定尺寸截图"
        case .last:return "截取上次区域"
        case .window:return "截取光标下的窗口"
        case .timed:return "延时全屏截图"
        case .frame:return "带壳截图"
        case .multi:return "多窗口截图"
        case .merge:return "拼接已有截图…"
        case .quick:return "快速截图到剪贴板"
        case .ocr:return "截图识字 OCR"
        case .translate:return "截图翻译"
        case .color:return "屏幕取色"
        case .video:return "开始 / 停止录屏"
        case .audio:return "开始 / 停止录音"
        case .drawVideo:return "切换录屏标注"
        case .pause:return "暂停 / 继续录制"
        case .library:return "贴图库"
        case .hidePins:return "隐藏 / 显示全部贴图"
        case .clipboard:return "剪贴板管理"
        case .folder:return "打开上次保存目录"
        case .settings:return "偏好设置…"
        case .hide:return "隐藏菜单栏图标"
        case .guide:return "使用指南"
        case .quit:return "退出净格"
        }
    }
    static let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
    static let codes = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6]
    var initial:String {
        let defaults:[Command:String] = [.capture:"A",.paste:"G",.pin:"S",.scroll:"L",.fixed:"B",.last:"X",.window:"Z",.timed:"D",.frame:"R",.ocr:"O",.translate:"T",.video:"W",.audio:"E",.pause:"P",.library:"F",.color:"C",.quick:"Q",.hidePins:"H"]
        return defaults[self] ?? ""
    }
    var key:String { UserDefaults.standard.string(forKey:"key."+rawValue) ?? initial }
    var shortcut:String { key.isEmpty ? "" : (UserDefaults.standard.bool(forKey:"optionOnly") ? "⌥":"⌃⌥")+key }
}

final class ShortcutStore:ObservableObject {
    @Published var conflicts = Set<Command>()
    private var refs = [EventHotKeyRef]()
    private var handler:EventHandlerRef?
    var fire:(Command)->Void = {_ in}
    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
    deinit { unregister() }
    func register() {
        unregister()
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let installed = InstallEventHandler(target,{ _,event,ptr in
            guard let ptr,let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,
                MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr, id.signature == 0x4a474d4b,Int(id.id)<Command.allCases.count else { return OSStatus(eventNotHandledErr) }
            let store = Unmanaged<ShortcutStore>.fromOpaque(ptr).takeUnretainedValue()
            let cmd = Command.allCases[Int(id.id)]
            DispatchQueue.main.async { store.fire(cmd) }
            return noErr
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),&handler)
        var failed = Set<Command>()
        let flags = UserDefaults.standard.bool(forKey:"optionOnly") ? optionKey : optionKey | controlKey
        for (i,cmd) in Command.allCases.enumerated() {
            guard let index = Command.keys.firstIndex(of:cmd.key) else { continue }
            var ref:EventHotKeyRef?
            let id = EventHotKeyID(signature:0x4a474d4b,id:UInt32(i))
            if installed == noErr, RegisterEventHotKey(UInt32(Command.codes[index]),UInt32(flags),id,target,0,&ref) == noErr,let ref {
                refs.append(ref)
            } else { failed.insert(cmd) }
        }
        conflicts = failed
    }
}

extension AppController {
    func registerShortcut() {
        shortcuts.fire = { [weak self] in self?.performCommand($0) }
        shortcuts.register()
        editor.hotkeyOK = !shortcuts.conflicts.contains(.paste)
    }
    @objc func statusAction() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp { performCommand(.paste); return }
        let menu = commandsMenu()
        status?.menu = menu
        status?.button?.performClick(nil)
        status?.menu = nil
    }
    func commandsMenu() -> NSMenu {
        let menu = NSMenu()
        let groups:[[Command]] = [[.settings],[.capture,.paste,.pin,.scroll,.timed,.frame],[.ocr,.translate,.color],
            [.video,.audio,.pause,.drawVideo],[.library,.hidePins,.clipboard,.folder],[.guide,.hide,.quit]]
        func add(_ command:Command,to menu:NSMenu) {
            let item = NSMenuItem(title:command.title,action:#selector(commandClicked(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = command.rawValue
            if !command.key.isEmpty && !shortcuts.conflicts.contains(command) {
                item.keyEquivalent = command.key.lowercased()
                item.keyEquivalentModifierMask = UserDefaults.standard.bool(forKey:"optionOnly") ? [.option]:[.control,.option]
            }
            if command == .video && recorder.videoActive { item.title = "停止录屏" }
            if command == .audio && recorder.audioActive { item.title = "停止录音" }
            if command == .drawVideo && recorder.overlay.ink == nil { return }
            if command == .pause && !recorder.active { return }
            if command == .scroll && longSession != nil { item.title = "完成长截图" }
            menu.addItem(item)
        }
        for (i,group) in groups.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            group.forEach { add($0,to:menu) }
            if i == 0 {
                menu.addItem(withTitle:"打开编辑器",action:#selector(show),keyEquivalent:"").target = self
            } else if i == 1 {
                let more = NSMenu()
                for cmd:Command in [.quick,.fixed,.last,.window,.multi,.merge] { add(cmd,to:more) }
                menu.addItem(withTitle:"更多截图方式",action:nil,keyEquivalent:"").submenu = more
            }
        }
        return menu
    }
    @objc func commandClicked(_ sender:NSMenuItem) {
        if let name = sender.representedObject as? String,let cmd = Command(rawValue:name) {
            DispatchQueue.main.async { self.performCommand(cmd) }
        }
    }
    func performCommand(_ cmd:Command) {
        guard NSApp.modalWindow == nil, window.attachedSheet == nil, !editor.busy, !editor.canvas.dragging else { return }
        if cmd == .scroll, let session = longSession { session.finish = true; return }
        if picking { return }
        switch cmd {
        case .frame: gallery(current:false)
        case .paste: pasteImage()
        case .pin: pinClipboard()
        case .library,.clipboard: showLibrary(cmd == .clipboard)
        case .hidePins: pins.toggle()
        case .folder: NSWorkspace.shared.open(saveFolder)
        case .color: sampleColor()
        case .settings,.guide: preferences(guide:cmd == .guide)
        case .merge: mergeFiles()
        case .video where recorder.videoActive: recorder.stop()
        case .audio: recorder.toggleAudio()
        case .pause: recorder.pause()
        case .drawVideo: recorder.toggleInk()
        case .hide:
            if !recorder.active {
                status?.isVisible = false
                show()
                editor.status("重新打开净格或点设置可恢复菜单栏图标")
            }
        case .quit: quit()
        default: beginCapture(cmd)
        }
    }
}

// 双击只看修饰键的按下与松开，默认关闭。
struct ModifierPair {
    private var down:TimeInterval?
    private var up:TimeInterval?
    mutating func accept(_ event:NSEvent,choice:Int) -> Bool {
        let keys:[NSEvent.ModifierFlags] = [.option,.control,.shift,.command]
        guard keys.indices.contains(choice-1) else { return false }
        let flags = event.modifierFlags.intersection([.option,.control,.shift,.command])
        if flags == keys[choice-1] {
            down = event.timestamp
        } else if flags.isEmpty,let pressed = down,event.timestamp-pressed <= 0.22 {
            down = nil
            if let last = up,pressed-last < 0.30 {
                up = nil
                return true
            }
            up = event.timestamp
        } else { down = nil; up = nil }
        return false
    }
}

extension AppController {
    func configureDoublePress() {
        for monitor in modifierMonitors { NSEvent.removeMonitor(monitor) }
        modifierMonitors = []
        let choice = UserDefaults.standard.integer(forKey:"doubleModifier")
        guard (1...4).contains(choice) else { return }
        var pair = ModifierPair()
        let fire:(NSEvent)->Void = { [weak self] e in
            if pair.accept(e,choice:choice) {
                let cmd = Command(rawValue:UserDefaults.standard.string(forKey:"doubleAction") ?? "capture") ?? .capture
                if [Command.capture,.pin,.paste,.scroll,.ocr,.color].contains(cmd) { self?.performCommand(cmd) }
            }
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching:.flagsChanged,handler:{ fire($0); return $0 }) { modifierMonitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching:.flagsChanged,handler:fire) { modifierMonitors.append(global) }
    }
}
