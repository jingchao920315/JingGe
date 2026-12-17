import SwiftUI
import AppKit

struct DeviceGallery:View {
    let current:CGImage?
    let choose:(Device)->Void
    @State private var group = 0
    @AppStorage("frameDelay") var delay = 0
    @AppStorage("deviceFill") var fill = true
    @AppStorage("lastModel") var last = "iPhone 17 Pro Max"
    @State private var hover:String?
    private static let covers = Device.all.map { model -> NSImage in
        guard let thumb = try? model.render(nil,scale:min(400/model.size.width,227/model.size.height),fill:true) else { return NSImage() }
        return NSImage(cgImage:thumb,size:.zero)
    }
    var body:some View {
        VStack(spacing:18) {
            HStack(spacing:12) {
                Image(nsImage:croc).resizable().scaledToFit().frame(width:64)
                VStack(alignment:.leading,spacing:4) {
                    Text(current == nil ? "带壳截图":"给当前图片套壳").font(.title2.bold())
                    Text(current == nil ? "选择模型后拖动取景框，滚轮缩放，回车截图":"使用当前编辑结果，可撤销套壳操作").foregroundStyle(.secondary)
                }
                Spacer()
                if current == nil {
                    Picker("延时",selection:$delay) {
                        ForEach(0...20,id:\.self) { Text("\($0) 秒") }
                    }.frame(width:135)
                } else {
                    Toggle("裁切填满",isOn:$fill)
                }
            }
            HStack {
                Picker("设备",selection:$group) {
                    Text("全部").tag(0); Text("手机").tag(1); Text("电脑").tag(2); Text("平板").tag(3)
                }.labelsHidden().pickerStyle(.segmented).frame(width:360)
                Spacer()
                Button("自动匹配") { choose(Device.match(current.map{CGSize(width:$0.width,height:$0.height)} ?? Region.current.frame.size)) }
            }
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:14),count:3),spacing:14) {
                    ForEach(Device.all.indices,id:\.self) { i in
                        let device = Device.all[i]
                        if group == 0 || group == (device.kind == .phone ? 1:device.kind == .tablet ? 3:2) {
                            Button { choose(device) } label:{
                                VStack(spacing:4) {
                                    Image(nsImage:Self.covers[i]).resizable().scaledToFit().frame(width:196,height:104)
                                    Text(device.name).font(.system(size:13,weight:.semibold))
                                }.frame(maxWidth:.infinity).padding(.vertical,10)
                                .background(hover == device.id ? Color(nsColor:.selectedFill):Color(nsColor:.surface),in:RoundedRectangle(cornerRadius:16))
                                .overlay(RoundedRectangle(cornerRadius:16).stroke(device.name == last ? Color(nsColor:.accent):Color(nsColor:.hairline),lineWidth:device.name == last ? 2:1))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).onHover { on in hover = on ? device.name:nil }
                        }
                    }
                }.padding(3)
            }
        }.padding(22).frame(width:810,height:610).background(Color(nsColor:.paper))
    }
}

private final class FinderWindow:NSPanel {
    override var canBecomeKey:Bool { true }
}

final class DeviceFinder:NSView {
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override var mouseDownCanMoveWindow:Bool { true }
    let model:Device
    var finish:((Region?)->Void)?
    var shutter:CGRect { CGRect(x:bounds.midX-47,y:bounds.midY-18,width:94,height:36) }
    init(_ model:Device) {
        self.model = model
        super.init(frame:CGRect(origin:.zero,size:model.size))
    }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let f = bounds.width/model.size.width
        NSGraphicsContext.current?.cgContext.scaleBy(x:f,y:f)
        model.draw(nil,fill:true)
        NSGraphicsContext.restoreGraphicsState()
        box(shutter,NSColor(hex:0x152034,alpha:0.93),13,border:.white)
        label("截图  ↩",CGPoint(x:bounds.midX,y:bounds.midY),14,.white,.semibold,center:true)
    }
    func take() {
        guard let window,let screen = window.screen else { return }
        let f = bounds.width/model.size.width
        let s = model.viewport
        let local = CGRect(x:s.minX*f,y:s.minY*f,width:s.width*f,height:s.height*f)
        let p = window.convertToScreen(convert(local,to:nil))
        guard screen.frame.contains(p) else { NSSound.beep(); fit(on:screen); return }
        let region = CGRect(x:p.minX-screen.frame.minX,y:screen.frame.maxY-p.maxY,width:p.width,height:p.height)
        finish?(Region(screen,region))
    }
    func fit(on screen:NSScreen,scale:CGFloat = 1) {
        let s = screen.visibleFrame
        let limit = min(s.width/model.size.width,s.height/model.size.height)*0.96
        let zoom = min(limit,max(0.14,scale))
        let w = model.size.width*zoom,h = model.size.height*zoom
        let center = window?.frame ?? s
        window?.setFrame(CGRect(x:max(s.minX,min(s.maxX-w,center.midX-w/2)),y:max(s.minY,min(s.maxY-h,center.midY-h/2)),width:w,height:h),display:true)
        needsDisplay = true
    }
    override func mouseDown(with event:NSEvent) {
        if shutter.contains(convert(event.locationInWindow,from:nil)) || event.clickCount == 2 { take() }
        else { window?.performDrag(with:event) }
    }
    override func rightMouseDown(with event:NSEvent) { finish?(nil) }
    override func scrollWheel(with event:NSEvent) {
        if let screen = window?.screen { fit(on:screen,scale:bounds.width/model.size.width*exp(max(-0.2,min(0.2,event.scrollingDeltaY/180)))) }
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 53 { finish?(nil) }
        if event.keyCode == 36 || event.keyCode == 76 { take() }
        if let window,let delta = [123:(-1,0),124:(1,0),125:(0,-1),126:(0,1)][Int(event.keyCode)] {
            window.setFrameOrigin(CGPoint(x:window.frame.minX+CGFloat(delta.0),y:window.frame.minY+CGFloat(delta.1)))
        }
    }
    @MainActor static func pick(_ model:Device,screen:NSScreen) async -> Region? {
        await withCheckedContinuation { continuation in
            let win = FinderWindow(contentRect:screen.visibleFrame,styleMask:.borderless,backing:.buffered,defer:false)
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.level = .floating
            win.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            win.hidesOnDeactivate = false
            let finder = DeviceFinder(model)
            win.contentView = finder
            finder.fit(on:screen)
            finder.finish = { [weak finder] region in
                finder?.finish = nil
                win.orderOut(nil)
                win.contentView = nil
                continuation.resume(returning:region)
            }
            NSApp.activate(ignoringOtherApps:true)
            win.makeKeyAndOrderFront(nil)
            win.makeFirstResponder(finder)
        }
    }
}

extension AppController {
    func gallery(current:Bool) {
        let title = "设备模型"
        let source = current ? editor.canvas.output : nil
        present(title,DeviceGallery(current:source) { [weak self] model in
            guard let self else { return }
            self.secondary.removeValue(forKey:title)?.close()
            UserDefaults.standard.set(model.name,forKey:"lastModel")
            if let source {
                guard self.editor.canvas.output === source else { self.notice("图片已变更，请重新选择模型"); return }
                self.editor.canvas.addDevice(model)
            } else { self.beginCapture(.frame,device:model) }
        })
    }
}
