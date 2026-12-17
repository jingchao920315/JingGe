import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat(hex >> 8 & 255)/255,
                  blue: CGFloat(hex & 255)/255, alpha: alpha)
    }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { NSColor(hex: $0.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua ? dark : light) }
    }
    static let ink = adaptive(0x122435, 0xEFF7F4)
    static let muted = adaptive(0x455572, 0xB6C3C1)
    static let surface = adaptive(0xFFFFFF, 0x1C263C)
    static let paper = adaptive(0xEAF6FD, 0x121B30)
    static let hairline = adaptive(0xC9DFED, 0x33455F)
    static let accent = adaptive(0x00694C, 0x6EF2B7)
    static let selectedFill = adaptive(0xFFE465, 0x0D504A)
}

func box(_ rect: CGRect, _ color: NSColor, _ radius: CGFloat = 0, border: NSColor? = nil) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    color.setFill()
    path.fill()
    if let border {
        border.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

func label(_ text: String, _ point: CGPoint, _ size: CGFloat, _ color: NSColor = .ink,
           _ weight: NSFont.Weight = .regular, center: Bool = false) {
    let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size, weight:weight),.foregroundColor:color]
    let bounds = (text as NSString).size(withAttributes:attrs)
    (text as NSString).draw(at:CGPoint(x:point.x - (center ? bounds.width/2 : 0),y:point.y-bounds.height/2),withAttributes:attrs)
}

func symbol(_ name: String, at p: CGPoint, size: CGFloat, color: NSColor) {
    guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size, weight: .medium))?
        .withSymbolConfiguration(.init(paletteColors: [color])) else { return }
    icon.draw(in: CGRect(x:p.x-icon.size.width/2,y:p.y-icon.size.height/2,width:icon.size.width,height:icon.size.height),
              from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}

func drawShadow(_ radius: CGFloat, opacity: CGFloat = 0.12, color:NSColor = NSColor(hex:0x05241D), _ body: ()->Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color.withAlphaComponent(opacity)
    shadow.shadowBlurRadius = radius
    shadow.shadowOffset = CGSize(width:0,height: -radius/3)
    shadow.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

let croc: NSImage = {
    #if SWIFT_PACKAGE
    let source = Bundle.module.url(forResource:"Croc",withExtension:"png")
    #else
    let source = Bundle.main.url(forResource:"Croc",withExtension:"png")
    #endif
    return NSImage(contentsOf:source ?? URL(fileURLWithPath:"Sources/JingGe/Assets/Croc.png"))!
}()

func sky(_ r:CGRect) {
    let colors:[UInt32] = [0x0DBCF6,0x7ABAF8,0xF99DCC,0xFFBC71]
    NSGradient(colors:colors.map{NSColor(hex:$0)})?.draw(in:r,angle:90)
}
func cloud(_ center:CGPoint,_ size:CGFloat,_ color:NSColor) {
    color.setFill()
    for (dx,rad) in [(-0.32,0.13),(-0.1,0.21),(0.13,0.175),(0.31,0.12)] {
        let d = rad*size
        NSBezierPath(ovalIn:CGRect(x:center.x+dx*size-d,y:center.y-1.65*d,width:d*2,height:d*2)).fill()
    }
    box(CGRect(x:center.x-0.5*size,y:center.y-0.075*size,width:size,height:0.15*size),color,0.075*size)
}

func logo(_ frame: CGRect) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let s = frame.width
    NSBezierPath(roundedRect:frame,xRadius:s*0.22,yRadius:s*0.22).addClip()
    sky(frame)
    cloud(CGPoint(x:frame.minX+s*0.85,y:frame.minY+s*0.27),s*0.42,.white)
    cloud(CGPoint(x:frame.minX+s*0.08,y:frame.minY+s*0.81),s*0.42,.white)
    croc.draw(in:CGRect(x:frame.minX,y:frame.minY,width:s,height:s),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}

final class ActionButton: NSButton {
    enum Kind { case primary, normal, bare, link, chip }
    let kind: Kind
    var chosen = false { didSet { needsDisplay = true } }
    var icon: String
    var onPress: ()->Void
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isEnabled }
    init(_ text: String, _ icon: String, _ kind: Kind, _ tip: String, _ action: @escaping ()->Void) {
        self.kind = kind
        self.icon = icon
        self.onPress = action
        super.init(frame:.zero)
        title = text
        isBordered = false
        toolTip = tip
        setAccessibilityLabel(tip)
        target = self
        self.action = #selector(performAction)
        focusRingType = .exterior
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func performAction() { onPress() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }
    override func drawFocusRingMask() { box(bounds,.black,8) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func draw(_ dirtyRect: NSRect) {
        let active = (hover || isHighlighted) && isEnabled
        let fill: NSColor = kind == .primary ? NSColor(hex:active ? 0x005941 : 0x007553) :
            chosen ? .selectedFill : active ? .hairline : kind == .normal ? .surface : .clear
        var color: NSColor = kind == .primary ? .white : chosen ? .ink : kind == .link ? .accent : .ink
        if !isEnabled { color = .tertiaryLabelColor }
        let r = bounds.insetBy(dx:0.5,dy:0.5)
        box(r, isEnabled ? fill : kind == .primary ? .hairline : .clear, 9,
            border: kind == .normal ? .hairline : nil)
        let font = NSFont.systemFont(ofSize:kind == .chip ? 12 : 13,weight:.medium)
        let attrs: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color]
        let sz = (title as NSString).size(withAttributes:attrs)
        let gap: CGFloat = icon.isEmpty || title.isEmpty ? 0 : 23
        let x = (bounds.width - sz.width - gap)/2
        if !icon.isEmpty {
            symbol(icon,at:CGPoint(x:title.isEmpty ? bounds.midX : x+8, y:bounds.midY),size:14,color:color)
        }
        (title as NSString).draw(at:CGPoint(x:x+gap,y:bounds.midY-sz.height/2),withAttributes:attrs)
    }
}
