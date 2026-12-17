import SwiftUI
import AppKit

final class PinView:NSImageView {
    weak var store:PinStore?
    var data = Data()
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2 && !UserDefaults.standard.bool(forKey:"noDoubleClose") { window?.close() }
        else { window?.performDrag(with:event) }
    }
    override func scrollWheel(with event:NSEvent) {
        if event.modifierFlags.contains(.option) {
            window?.alphaValue = min(1,max(0.15,(window?.alphaValue ?? 1)+event.scrollingDeltaY/100))
        } else { resize(exp(min(0.2,max(-0.2,event.scrollingDeltaY/120)))) }
    }
    override func magnify(with event:NSEvent) { resize(1+event.magnification) }
    func resize(_ factor:CGFloat) {
        guard let window else { return }
        let f = window.frame
        let scale = min(5000/max(f.width,f.height),max(45/max(f.width,f.height),factor))
        let w = f.width*scale, h = f.height*scale
        window.setFrame(CGRect(x:f.midX-w/2,y:f.midY-h/2,width:w,height:h),display:true)
    }
    override func menu(for event:NSEvent)->NSMenu? {
        let menu = NSMenu()
        for (index,name) in ["复制 PNG","打开标注","另存为…","放大","缩小","切换透明度","切换置顶","水平翻转","垂直翻转","向右旋转","识别文字","翻译","关闭贴图"].enumerated() {
            let item = menu.addItem(withTitle:name,action:#selector(act(_:)),keyEquivalent:"")
            item.target = self
            item.tag = index
        }
        return menu
    }
    @objc func act(_ sender:NSMenuItem) {
        guard let app = store?.app else { return }
        switch sender.tag {
        case 0: store?.copy(data)
        case 1: app.load { try Raster(data) }
        case 2:
            let save = NSSavePanel()
            save.allowedContentTypes = [.png]
            save.nameFieldStringValue = "贴图.png"
            if save.runModal() == .OK, let url = save.url {
                do { try data.write(to:url,options:.atomic); app.remember(url) }
                catch { app.notice(error.localizedDescription) }
            }
        case 3: resize(1.2)
        case 4: resize(1/1.2)
        case 5: window?.alphaValue = (window?.alphaValue ?? 1) > 0.8 ? 0.55 : 1
        case 6: window?.level = window?.level == .floating ? .normal : .floating
        case 7...9:
            do {
                let source = try Raster(data).image
                let rotate = sender.tag == 9
                let w = rotate ? source.height:source.width, h = rotate ? source.width:source.height
                let result = try Raster.paint(w,h) {
                    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
                    ctx.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2)
                    if rotate { ctx.rotate(by:.pi/2) }
                    else { ctx.scaleBy(x:sender.tag == 7 ? -1:1,y:sender.tag == 8 ? -1:1) }
                    let r = CGRect(x:-CGFloat(source.width)/2,y:-CGFloat(source.height)/2,width:CGFloat(source.width),height:CGFloat(source.height))
                    NSImage(cgImage:source,size:.zero).draw(in:r,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
                }
                data = try Raster.png(result)
                image = NSImage(data:data)
                if rotate,let window {
                    let f = window.frame
                    window.setFrame(CGRect(x:f.midX-f.height/2,y:f.midY-f.width/2,width:f.height,height:f.width),display:true)
                }
            } catch { app.notice(error.localizedDescription) }
        case 10,11:
            do { app.recognize(try Raster(data).image,translate:sender.tag == 11) }
            catch { app.notice(error.localizedDescription) }
        default: window?.close()
        }
    }
}

struct StoredImage:Identifiable {
    let id = UUID()
    let data:Data
    let preview:NSImage
    let date = Date()
    init?(_ data:Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let img = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceThumbnailMaxPixelSize:340,
                kCGImageSourceCreateThumbnailFromImageAlways:true] as CFDictionary) else { return nil }
        self.data = data
        preview = NSImage(cgImage:img,size:.zero)
    }
}

final class PinStore:NSObject,ObservableObject,NSWindowDelegate {
    weak var app:AppController?
    @Published var history = [StoredImage]()
    @Published var clips = [StoredImage]()
    var panels = [NSPanel]()
    func remember(_ data:Data,clipboard:Bool) {
        let prefs = UserDefaults.standard
        guard !prefs.bool(forKey:"privateMode"),let record = StoredImage(data) else { return }
        var list = clipboard ? clips : history
        list.removeAll{$0.data == data}
        list.insert(record,at:0)
        while list.count > max(1,prefs.integer(forKey:"pinLimit")) || list.reduce(0,{$0+$1.data.count}) > 128_000_000 {
            list.removeLast()
        }
        if clipboard { clips = list } else { history = list }
    }
    func copy(_ data:Data) {
        guard let app else { return }
        do { try Clipboard.write(data,to:app.board); remember(data,clipboard:true) }
        catch { app.notice(error.localizedDescription) }
    }
    func pin(_ data:Data) {
        guard let img = NSImage(data:data),let screen = NSScreen.main else { return }
        let size = img.size
        let scale = min(1/screen.backingScaleFactor,screen.visibleFrame.width*0.7/size.width,screen.visibleFrame.height*0.7/size.height)
        let w = NSPanel(contentRect:CGRect(x:0,y:0,width:size.width*scale,height:size.height*scale),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.hidesOnDeactivate = false
        w.level = .floating
        w.isOpaque = false
        w.backgroundColor = .clear
        w.collectionBehavior = UserDefaults.standard.bool(forKey:"singleSpace") ? [.fullScreenAuxiliary]:[.canJoinAllSpaces,.fullScreenAuxiliary]
        w.alphaValue = max(0.15,UserDefaults.standard.double(forKey:"pinOpacity"))
        w.delegate = self
        let v = PinView()
        v.store = self
        v.imageScaling = .scaleProportionallyUpOrDown
        v.image = img
        v.wantsLayer = true
        v.layer?.cornerRadius = UserDefaults.standard.double(forKey:"pinRadius")
        v.layer?.masksToBounds = true
        v.data = data
        v.toolTip = "拖动移动 · 滚动缩放 · ⌥ 滚动调透明度 · 右键操作 · 双击关闭"
        w.contentView = v
        if UserDefaults.standard.bool(forKey:"pinButtons") {
            let button = NSButton(image:NSImage(systemSymbolName:"xmark.circle.fill",accessibilityDescription:"关闭贴图")!,target:w,action:#selector(NSWindow.close))
            button.frame = CGRect(x:5,y:v.bounds.height-30,width:26,height:26)
            button.autoresizingMask = [.maxXMargin,.minYMargin]
            v.addSubview(button)
        }
        w.center()
        let offset = CGFloat(panels.count%7)*18
        w.setFrameOrigin(CGPoint(x:w.frame.minX+offset,y:w.frame.minY-offset))
        panels.append(w)
        w.orderFrontRegardless()
        remember(data,clipboard:false)
    }
    func windowWillClose(_ notification:Notification) { panels.removeAll{$0 === notification.object as? NSPanel} }
    func toggle() {
        let hide = panels.contains{$0.isVisible}
        panels.forEach { if hide { $0.orderOut(nil) } else { $0.orderFrontRegardless() } }
    }
}

private struct Shelf:View {
    @ObservedObject var store:PinStore
    let clipboard:Bool
    var body:some View {
        let items = clipboard ? store.clips : store.history
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(clipboard ? "剪贴板管理":"贴图库").font(.title2.bold())
                Spacer()
                if clipboard { Button("收录当前图片") { store.app?.pinClipboard(onlyRemember:true) } }
                else { Button("显示 / 隐藏全部") { store.toggle() } }
                Button("清空记录") { if clipboard { store.clips = [] } else { store.history = [] } }
            }
            Text("仅保留本次运行中的图片，退出即清空。不会在后台读取剪贴板。").foregroundStyle(.secondary)
            if items.isEmpty {
                ContentUnavailableView("暂无图片",systemImage:"photo.on.rectangle.angled")
            } else {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:200))],spacing:16) {
                        ForEach(items) { item in
                            VStack {
                                Image(nsImage:item.preview).resizable().scaledToFit().frame(height:110)
                                HStack {
                                    Button("贴图") { store.pin(item.data) }
                                    Button("复制") { store.copy(item.data) }
                                    Button("编辑") { store.app?.load { try Raster(item.data) } }
                                    Button { if clipboard { store.clips.removeAll{$0.id == item.id} } else { store.history.removeAll{$0.id == item.id} } }
                                        label:{ Image(systemName:"trash") }
                                }.controlSize(.small)
                            }.padding(10).background(.background,in:RoundedRectangle(cornerRadius:12))
                        }
                    }
                }
            }
        }.padding(22).frame(width:750,height:480)
    }
}

extension AppController {
    func pinEditor() {
        guard let image = editor.canvas.output,confirmOutput() else { return }
        do {
            pins.pin(try Raster.png(image))
            window.orderOut(nil)
            previous?.activate(options:[])
        } catch { notice(error.localizedDescription) }
    }
    func pinClipboard(onlyRemember:Bool = false) {
        do {
            let data:Data
            if let image = try? Clipboard.read(board) { data = try Raster.png(image.rendered([])) }
            else if let text = board.string(forType:.string), !text.isEmpty {
                let attributes:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:32),.foregroundColor:NSColor.black]
                let r = (text as NSString).boundingRect(with:CGSize(width:850,height:30000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attributes)
                data = try Raster.png(Raster.paint(Int(ceil(r.width))+60,Int(ceil(r.height))+60) {
                    box(CGRect(x:0,y:0,width:r.width+60,height:r.height+60),NSColor(hex:0xFFF3BF),16)
                    (text as NSString).draw(in:CGRect(x:30,y:30,width:r.width+1,height:r.height+1),withAttributes:attributes)
                })
            } else { throw ShotError.message("剪贴板中没有图片或文字") }
            if onlyRemember { pins.remember(data,clipboard:true) } else { pins.pin(data) }
        } catch { notice(error.localizedDescription) }
    }
    func showLibrary(_ clipboard:Bool) {
        present(clipboard ? "剪贴板管理":"贴图库",Shelf(store:pins,clipboard:clipboard))
    }
}
