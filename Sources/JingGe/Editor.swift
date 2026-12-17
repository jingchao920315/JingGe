import AppKit

final class Editor: NSView {
    override var isFlipped: Bool { true }
    let canvas = Canvas()
    var onCommand:(Command)->Void = {_ in}
    var onMenu:()->NSMenu = { NSMenu() }
    var onDevice:()->Void = {}
    var onPin:()->Void = {}
    var onOCR:(Bool)->Void = {_ in}
    var onCopy: ()->Void = {}
    var onPaste: ()->Void = {}
    var onOpen: ()->Void = {}
    var onSave: ()->Void = {}
    var onClose: ()->Void = {}
    var onSample: (Sample)->Void = { _ in }
    var hotkeyOK = true { didSet { needsDisplay = true } }
    var busy = false { didSet { canvas.locked = busy; update() } }
    private var message = ""
    private var expiry: Timer?
    private var controls = [ActionButton]()
    private func button(_ title: String,_ icon: String,_ kind: ActionButton.Kind,_ tip: String,
                        _ action: @escaping (Editor)->Void) -> ActionButton {
        let b = ActionButton(title,icon,kind,tip) { [weak self] in
            if let self, !self.busy { action(self) }
        }
        addSubview(b)
        controls.append(b)
        return b
    }
    private lazy var capture = button("截图","viewfinder",.normal,"选区截图") { $0.onCommand(.capture) }
    private lazy var long = button("长截图","arrow.down.to.line",.normal,"滚动长截图") { $0.onCommand(.scroll) }
    private lazy var settings = button("","gearshape",.bare,"偏好设置") { $0.onCommand(.settings) }
    private lazy var more:ActionButton = button("","ellipsis.circle",.bare,"所有工具") { view in
        view.onMenu().popUp(positioning:nil,at:CGPoint(x:view.more.frame.minX,y:50),in:view)
    }
    private lazy var frameShot = button("带壳截图","iphone",.normal,"选择设备模型取景") { $0.onCommand(.frame) }
    private lazy var frameImage = button("","iphone",.bare,"给当前图片套壳") { $0.onDevice() }
    private lazy var pin = button("","pin",.bare,"将当前结果置顶贴图  ⌘P") { $0.onPin() }
    private lazy var ocr = button("","text.viewfinder",.bare,"识别当前图中文字") { $0.onOCR(false) }
    private lazy var translate = button("","character.bubble",.bare,"翻译当前图中文字") { $0.onOCR(true) }
    private lazy var tools:[ActionButton] = Tool.allCases.map { tool in
        button("",tool.icon,.bare,tool.title+"   "+tool.key.uppercased()) { view in
            view.canvas.tool = tool
            view.update()
        }
    }
    private lazy var color:ActionButton = button("颜色","paintpalette",.normal,"标注颜色") { view in
        let menu = NSMenu()
        for (i,name) in ["珊瑚红","橙黄","翠绿","蓝色","紫色","白色","黑色"].enumerated() {
            let item = menu.addItem(withTitle:name,action:#selector(Editor.chooseInk(_:)),keyEquivalent:"")
            item.target = view
            item.tag = i
            item.state = view.colors[i] == view.canvas.ink ? .on : .off
        }
        menu.popUp(positioning:nil,at:view.color.frame.origin,in:view)
    }
    let colors:[UInt32] = [0xF04D42,0xFFA300,0x079777,0x2684FF,0x9043C4,0xFFFFFF,0x181818]
    @objc func chooseInk(_ sender:NSMenuItem) { canvas.ink = colors[sender.tag]; needsDisplay = true }
    private lazy var weight = button("","",.normal,"切换线宽或字号") { view in
        view.canvas.weight = view.canvas.weight >= 12 ? 3 : view.canvas.weight+3
        view.update()
    }
    private lazy var paste = button("粘贴截图   ⌘V","doc.on.clipboard",.primary,"从剪贴板粘贴截图") { $0.onPaste() }
    private lazy var open = button("打开图片","folder",.normal,"打开本地图片  ⌘O") { $0.onOpen() }
    private lazy var samples = button("试用示例  ﹀","",.link,"选择示例图片") { $0.showSamples() }
    private lazy var newPaste = button("","doc.on.clipboard",.bare,"粘贴新截图  ⌘V") { $0.onPaste() }
    private lazy var newFile = button("","folder",.bare,"打开图片  ⌘O") { $0.onOpen() }
    private lazy var clear = button("","trash",.bare,"清空当前图片") { $0.onClose() }
    private lazy var undo = button("","arrow.uturn.backward",.bare,"撤销  ⌘Z") { $0.canvas.undo() }
    private lazy var redo = button("","arrow.uturn.forward",.bare,"重做  ⇧⌘Z") { $0.canvas.redo() }
    private lazy var copyPNG = button("复制 PNG  ↩","doc.on.doc",.primary,"复制并返回上一个应用  ⌘C 或回车") { $0.onCopy() }
    private lazy var save = button("","square.and.arrow.down",.normal,"保存图片  ⌘S") { $0.onSave() }
    private lazy var jade = button("翠绿","square.grid.3x3.fill",.chip,"合成马赛克 · 翠绿") { $0.choose(.jade) }
    private lazy var slate = button("灰阶","square.grid.3x3.fill",.chip,"合成马赛克 · 灰阶") { $0.choose(.slate) }
    private lazy var solid = button("实色","square.fill",.chip,"实色覆盖") { $0.choose(.solid) }
    private lazy var grid = button("","",.normal,"切换下一处的格子大小") { view in
        view.canvas.step = [6:12,12:20,20:6][view.canvas.step] ?? 12
        view.update()
    }
    private lazy var smaller = button("","minus",.bare,"缩小") { $0.canvas.magnify(1/1.5) }
    private lazy var fit = button("适应","",.bare,"恢复适应窗口，放大后可滚动平移") { $0.canvas.magnify(0) }
    private lazy var larger = button("","plus",.bare,"放大") { $0.canvas.magnify(1.5) }

    override init(frame: NSRect) {
        super.init(frame:frame)
        addSubview(canvas)
        canvas.registerForDraggedTypes([.fileURL,.png,.tiff])
        canvas.changed = { [weak self] in self?.update() }
        update()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func choose(_ style: Mask.Style) { canvas.style = style; update() }
    private func showSamples() {
        let menu = NSMenu()
        for sample in Sample.allCases {
            let item = menu.addItem(withTitle:sample.name,action:#selector(selectSample(_:)),keyEquivalent:"")
            item.tag = sample.rawValue
            item.target = self
        }
        menu.popUp(positioning:nil,at:CGPoint(x:samples.frame.minX,y:samples.frame.maxY),in:self)
    }
    @objc private func selectSample(_ sender: NSMenuItem) {
        if let sample = Sample(rawValue:sender.tag) { onSample(sample) }
    }
    func status(_ value: String) {
        expiry?.invalidate()
        message = value
        needsDisplay = true
        expiry = Timer.scheduledTimer(withTimeInterval:4,repeats:false) { [weak self] _ in
            self?.message = ""
            self?.needsDisplay = true
        }
    }
    func update() {
        let empty = canvas.raster == nil
        let initial = [paste,open,samples,capture,long,settings,frameShot]
        let editing = tools + [frameImage,pin,ocr,translate,newPaste,newFile,clear,undo,redo,save,copyPNG,jade,slate,solid,grid,smaller,fit,larger]
        for b in initial { b.isHidden = !empty }
        for b in editing { b.isHidden = empty }
        _ = more
        let masking = canvas.tool == .mask
        for b in [jade,slate,solid,grid] { b.isHidden = empty || !masking }
        for b in [color,weight] { b.isHidden = empty || masking || canvas.tool == .crop }
        weight.title = "\(Int(canvas.weight)) px"
        for (i,item) in tools.enumerated() { item.chosen = canvas.tool.rawValue == i }
        for b in controls { b.isEnabled = !busy && !canvas.dragging }
        undo.isEnabled = undo.isEnabled && canvas.canUndo
        redo.isEnabled = redo.isEnabled && !canvas.undone.isEmpty
        save.isEnabled = save.isEnabled && canvas.output != nil
        copyPNG.isEnabled = save.isEnabled
        jade.chosen = canvas.style == .jade
        slate.chosen = canvas.style == .slate
        solid.chosen = canvas.style == .solid
        grid.title = "\(canvas.step) px"
        grid.isEnabled = grid.isEnabled && !solid.chosen
        smaller.isEnabled = smaller.isEnabled && canvas.zoom > 1
        larger.isEnabled = larger.isEnabled && canvas.zoom < 64
        fit.title = canvas.zoom == 1 ? "适应" : "\(Int(canvas.zoom*100))%"
        needsLayout = true
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let footer: CGFloat = canvas.raster == nil ? 44 : 105
        canvas.frame = CGRect(x:0,y:58,width:w,height:h-footer-58)
        func place(_ b:ActionButton,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat = 34) {
            b.frame = CGRect(x:x,y:y,width:width,height:height)
        }
        let y = canvas.frame.midY+85
        place(paste,w/2-146,y,160,42)
        place(open,w/2+26,y,120,42)
        place(samples,w/2-60,y+55,120)
        place(capture,182,12,84)
        place(long,274,12,98)
        place(settings,w-100,12,36)
        place(more,canvas.raster == nil ? w-54 : 291,12,36)
        place(frameShot,382,12,108)
        place(frameImage,w-468,12,34)
        place(pin,w-346,12,34)
        place(ocr,w-388,12,34)
        place(translate,w-430,12,34)
        for (i,b) in tools.enumerated() { place(b,15+CGFloat(i)*42,h-95,38,36) }
        place(color,17,h-47,86)
        place(weight,137,h-46,64,32)
        place(newFile,179,12,34)
        place(newPaste,217,12,34)
        place(clear,255,12,34)
        place(undo,w-298,12,34)
        place(redo,w-261,12,34)
        place(save,w-204,12,40)
        place(copyPNG,w-154,11,136,36)
        for (i,b) in [jade,slate,solid].enumerated() {
            place(b,16+CGFloat(i)*72,h-47,68)
        }
        place(grid,240,h-46,64,32)
        place(smaller,w-144,h-47,32)
        place(fit,w-111,h-47,58)
        place(larger,w-52,h-47,32)
    }
    override func draw(_ dirtyRect:NSRect) {
        let w = bounds.width, h = bounds.height
        box(bounds,.surface)
        let editing = canvas.raster != nil
        let x: CGFloat = 97
        logo(CGRect(x:x-5,y:13,width:32,height:32))
        label("净格",CGPoint(x:x+32,y:29),16,.ink,.semibold)
        box(CGRect(x:0,y:57,width:w,height:1),.hairline)
        box(CGRect(x:0,y:canvas.frame.maxY,width:w,height:1),.hairline)
        if editing {
            for line in [166,w-217] { box(CGRect(x:line,y:19,width:1,height:20),.hairline) }
            if let image = canvas.output, w >= 1020 {
                label("\(image.width) × \(image.height) px",CGPoint(x:w/2-70,y:29),12,.muted,.medium,center:true)
            }
            let count = canvas.masks.count
            let tool = canvas.tool
            let hint = tool == .mask ? (count == 0 ? "拖动框选要遮挡的内容" : "已遮挡 \(count) 处 · 可继续框选") :
                (tool == .text || tool == .step ? "点击图片添加" : "拖动绘制") + tool.title
            if w >= 920 { label("⌥ 拖动标注可移动",CGPoint(x:w-277,y:h-77),12,.muted) }
            label(tool.title,CGPoint(x:500,y:h-77),13,.accent,.semibold)
            label("\(canvas.edits.count) 次编辑",CGPoint(x:w-92,y:h-77),12,.muted)
            if !color.isHidden { box(CGRect(x:110,y:h-38,width:16,height:16),NSColor(hex:canvas.ink),8,border:.hairline) }
            label(busy ? "正在生成图片…" : message.isEmpty ? hint : message,
                  CGPoint(x:w/2+74,y:h-30),13,.muted,center:true)
        } else {
            symbol("lock.fill",at:CGPoint(x:w-226,y:29),size:12,color:.muted)
            label("本机图片处理",CGPoint(x:w-211,y:29),13,.muted)
            symbol("keyboard",at:CGPoint(x:28,y:h-22),size:14,color:.muted)
            label(message.isEmpty ? "选区截图    "+Command.capture.shortcut+"       长截图    "+Command.scroll.shortcut : message,CGPoint(x:46,y:h-22),12,.muted)
            label(hotkeyOK ? "编辑剪贴板    "+Command.paste.shortcut : "快捷键被占用，请用菜单栏打开",CGPoint(x:w-212,y:h-22),12,.muted)
        }
    }
}
