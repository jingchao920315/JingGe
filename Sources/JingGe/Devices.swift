import AppKit
import SwiftUI

struct Device:Identifiable,Equatable {
    enum Kind { case laptop, desktop, phone, tablet }
    let name:String
    let kind:Kind
    let width:Int
    let height:Int
    let metal:UInt32
    var id:String { name }
    init(_ name:String,_ kind:Kind,_ w:Int,_ h:Int,_ color:UInt32) {
        self.name = name; self.kind = kind; width = w; height = h; metal = color
    }
    static let all:[Device] = [
        Device("MacBook Air 13″",.laptop,1440,900,0xBBC1C9),
        Device("MacBook Air 13″ 2022",.laptop,1680,1092,0x565F70),
        Device("MacBook Pro 13″",.laptop,1440,900,0xA7A9AC),
        Device("MacBook Pro 14″",.laptop,1512,982,0xD2D5DC),
        Device("MacBook Pro 15″",.laptop,1680,1050,0x767B82),
        Device("MacBook Pro 16″",.laptop,1728,1117,0x626971),
        Device("MacBook Pro 16″ Intel",.laptop,1792,1120,0xBEC3CA),
        Device("iMac 24″",.desktop,2240,1260,0xADCBDF),
        Device("iMac 27″",.desktop,2560,1440,0xBDC0C7),
        Device("XDR",.desktop,2560,1440,0xD9D9DB),
        Device("iPhone Air",.phone,380,820,0xD1E3F1),
        Device("iPhone 17 Pro Max",.phone,380,820,0xE2E0DB),
        Device("iPhone 16 Pro Max",.phone,380,820,0xBFA995),
        Device("iPhone 15 Pro Max",.phone,372,808,0x6B7281),
        Device("iPhone 13 Pro Max",.phone,380,820,0x99B4C6),
        Device("iPad Pro M1",.tablet,745,560,0x858994)
    ]
    static func match(_ size:CGSize)->Device {
        all.min { a,b in
            func score(_ d:Device)->Double {
                let ratio = Double(d.width)/Double(d.height)
                return abs(ratio-size.width/size.height)*1000 + abs(log(size.width/Double(d.width)))*0.01
            }
            return score(a)<score(b)
        }!
    }
    var viewport:CGRect {
        switch kind {
        case .phone: return CGRect(x:21,y:18,width:width,height:height)
        case .tablet: return CGRect(x:28,y:28,width:width,height:height)
        case .laptop: return CGRect(x:width/7,y:width/48,width:width,height:height)
        case .desktop: return CGRect(x:width/39,y:width/39,width:width,height:height)
        }
    }
    var size:CGSize {
        let s = viewport
        let bottom:CGFloat
        switch kind {
        case .laptop: bottom = s.width*0.061
        case .desktop: bottom = s.width*(name=="XDR" ? 0.18:0.27)
        default: bottom = s.minY
        }
        return CGSize(width:s.maxX+s.minX,height:ceil(s.maxY+bottom))
    }
    var radius:CGFloat {
        switch kind {
        case .phone:return name.contains("13") ? 44:57
        case .tablet:return 16
        case .laptop:return 9
        case .desktop:return 1
        }
    }
    private func shine(_ r:CGRect,_ radius:CGFloat,_ colors:[NSColor],_ angle:CGFloat = 0) {
        NSGradient(colors:colors)?.draw(in:NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius),angle:angle)
    }
    func draw(_ source:CGImage?,fill:Bool,preview:Bool = false) {
        let r = viewport, w = r.width, x = r.midX
        let tint = NSColor(hex:metal)
        let dark = tint.blended(withFraction:0.72,of:.black)!
        let shineColors:[NSColor] = [dark,tint,.white,tint,dark,tint,.white,tint,dark]
        let black = NSColor(hex:0x09090B)
        if kind == .phone || kind == .tablet {
            let border:CGFloat = kind == .phone ? 14:25
            let outer = r.insetBy(dx:-border,dy:-border)
            if kind == .phone {
                for (side,y,h) in [(false,155,35),(false,218,64),(false,300,64),(true,250,98),(true,595,51)] {
                    let edge = CGRect(x:side ? outer.maxX-2:outer.minX-3,y:CGFloat(y),width:5,height:CGFloat(h))
                    shine(edge,2,shineColors,90)
                }
            }
            for n in 0...5 {
                let d = CGFloat(n)*0.9
                let edge = outer.insetBy(dx:d,dy:d)
                shine(edge,radius+border-d,n%2 == 0 ? shineColors : [dark,tint,dark,.white,dark,tint,dark],n%2 == 0 ? 2:90)
            }
            box(outer.insetBy(dx:5,dy:5),black,radius+border-5)
            if kind == .phone {
                for y in [outer.minY+86,outer.maxY-86] {
                    for x in [outer.minX,outer.maxX-5] { box(CGRect(x:x,y:y,width:5,height:5),dark.withAlphaComponent(0.72)) }
                }
                box(CGRect(x:x-39,y:outer.minY+5,width:78,height:3),.darkGray,1.5)
            }
        } else if kind == .laptop {
            let lid = r.insetBy(dx:-w*0.016,dy:-w*0.016)
            box(lid,tint,30)
            box(lid.insetBy(dx:3,dy:3),black,28)
            box(CGRect(x:lid.minX+2,y:r.maxY-10,width:lid.width-4,height:w*0.041),black)
            let base = CGRect(x:5,y:r.maxY+w*0.028,width:size.width-10,height:w*0.025)
            shine(base,w*0.009,[dark,tint,.white,tint,tint,tint,.white,tint,dark])
            shine(base,9,[.white.withAlphaComponent(0.3),.clear,dark],90)
            box(CGRect(x:x-w*0.09,y:base.minY,width:w*0.18,height:w*0.008),dark.withAlphaComponent(0.6),6)
        } else {
            let chin:CGFloat = name=="XDR" ? w*0.024:w*0.111
            let rim = w*0.023
            let stand = CGRect(x:x-w*0.084,y:r.maxY+chin-4,width:w*0.168,height:size.height-r.maxY-chin-11)
            shine(stand,6,[dark,tint,tint,.white,dark],90)
            shine(CGRect(x:x-w*0.108,y:stand.maxY-7,width:w*0.216,height:16),7,[tint,.white,dark],90)
            let body = CGRect(x:r.minX-rim,y:r.minY-rim,width:w+2*rim,height:r.height+chin+rim)
            box(body,tint,28)
            box(CGRect(x:body.minX,y:body.minY,width:body.width,height:r.height+rim*2),name.contains("24") ? .white:black,24)
            box(CGRect(x:x-6,y:body.minY+rim/2-6,width:12,height:12),.darkGray,6)
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).addClip()
        if let source {
            let sx = r.width/CGFloat(source.width),sy = r.height/CGFloat(source.height)
            let scale = fill ? max(sx,sy):min(sx,sy)
            let sw = CGFloat(source.width)*scale,sh = CGFloat(source.height)*scale
            let dest = CGRect(x:r.midX-sw/2,y:r.midY-sh/2,width:sw,height:sh)
            NSImage(cgImage:source,size:.zero).draw(in:dest,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high])
        } else if preview {
            let i = Self.all.firstIndex(of:self) ?? 0
            let palettes:[[UInt32]] = [[0x09B9F7,0x86B5FF,0xFFA6CD],[0x48DBD0,0x3C76BA,0x19154B],[0xFFDB14,0xFF8140,0xFB73AB],[0x1FA1FF,0x9752EB,0x322780]]
            let colors = palettes[i%4].map { NSColor(hex:$0) }
            shine(r,0,colors,54)
            for n in 0..<4 {
                let d = CGFloat(n)
                let path = NSBezierPath()
                path.move(to:CGPoint(x:r.minX,y:r.maxY-r.height*(0.08+d*0.1)))
                path.curve(to:CGPoint(x:r.maxX,y:r.minY+r.height*0.14),controlPoint1:CGPoint(x:r.midX,y:r.maxY+r.height*0.5),controlPoint2:CGPoint(x:r.midX,y:r.minY-d*r.height*0.12))
                path.lineWidth = w*0.19
                colors[(i+n)%3].withAlphaComponent(0.45).setStroke()
                path.stroke()
            }
        } else {
            NSGraphicsContext.current?.cgContext.clear(r)
            NSColor.white.withAlphaComponent(0.008).setFill()
            r.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        if kind == .phone {
            let notch = name.contains("13")
            let bar = CGRect(x:x-(notch ? 84:57),y:r.minY+(notch ? -12:12),width:notch ? 168:114,height:notch ? 42:33)
            box(bar,NSColor(hex:0x050507),17)
            if !notch { box(bar.insetBy(dx:5,dy:5).offsetBy(dx:12,dy:0).intersection(bar.insetBy(dx:6,dy:5)),.black,12) }
            let lens = CGRect(x:bar.minX+9,y:bar.midY-9,width:18,height:18)
            box(lens,.black,9)
            shine(lens.insetBy(dx:4,dy:4),5,[.black,NSColor(hex:0x222254),.black],65)
            box(CGRect(x:lens.midX-2,y:lens.midY-2,width:2,height:2),NSColor(hex:0x406BAD),1)
        } else if kind == .laptop && height%10 != 0 {
            box(CGRect(x:x-w*0.052,y:r.minY-9,width:w*0.104,height:w*0.022+9),black,8)
        }
    }
    func render(_ source:CGImage?,scale:CGFloat,fill:Bool,watermark:String="") throws -> CGImage {
        let factor = min(scale,sqrt(39_900_000/(size.width*size.height)))
        return try Raster.paint(Int(ceil(size.width*factor)),Int(ceil(size.height*factor))) {
            NSGraphicsContext.current?.cgContext.scaleBy(x:factor,y:factor)
            draw(source,fill:fill,preview:source == nil)
            if !watermark.isEmpty {
                let pos = CGPoint(x:viewport.midX,y:viewport.maxY-viewport.width*0.085)
                drawShadow(4,opacity:0.88) { label(String(watermark.prefix(80)),pos,viewport.width*0.036,.white,.semibold,center:true) }
            }
        }
    }
}
