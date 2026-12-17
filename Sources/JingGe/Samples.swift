import AppKit

// 内置示例只使用虚构数据，同时供端到端测试使用。
enum Sample: Int, CaseIterable {
    case chat, admin, design
    var name: String { ["聊天记录","订单后台","名片设计稿"][rawValue] }
    var target: CGRect {
        switch self {
        case .chat: return CGRect(x:186,y:249,width:178,height:35)
        case .admin: return CGRect(x:507,y:208,width:180,height:31)
        case .design: return CGRect(x:291,y:302,width:185,height:36)
        }
    }

    func png(_ number: String = "138 0000 1234") -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1600,pixelsHigh:920,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context.cgContext,flipped:true)
        context.cgContext.translateBy(x:0,y:920)
        context.cgContext.scaleBy(x:2,y:-2)
        let dark = NSColor(hex:0x243332), gray = NSColor(hex:0x62736D)
        let bg = NSColor(hex:0xF3F5F7)
        box(CGRect(x:0,y:0,width:800,height:460),bg)
        switch self {
        case .chat:
            box(CGRect(x:0,y:0,width:800,height:66),.white)
            label("‹",CGPoint(x:26,y:31),29,dark)
            label("林小满",CGPoint(x:400,y:33),18,dark,.medium,center:true)
            label("•••",CGPoint(x:740,y:33),16,dark)
            label("今天  14:26",CGPoint(x:400,y:99),13,gray,center:true)
            for (i,text) in ["你好，方便留个联系方式吗？","可以，收件人的电话是","谢谢，明天寄出。"].enumerated() {
                let mine = i != 1
                let y = [130,206,327][i]
                let w = [262,294,190][i]
                let x = mine ? 705-w : 95
                box(CGRect(x:mine ? 718:36,y:y,width:46,height:46),NSColor(hex:mine ? 0xB4D7F7:0xF6D3B7),15)
                label(mine ? "周":"林",CGPoint(x:mine ? 741:59,y:y+23),17,dark,.medium,center:true)
                box(CGRect(x:x,y:y,width:w,height:mine ? 48 : 88),mine ? NSColor(hex:0xB5EDD0):.white,14)
                label(text,CGPoint(x:x+17,y:y+24),18,dark)
            }
            label("手机号码",CGPoint(x:112,y:266),16,gray)
        case .admin:
            box(CGRect(x:0,y:0,width:800,height:64),dark)
            label("云间商店    /    订单管理",CGPoint(x:32,y:32),18,.white,.medium)
            box(CGRect(x:24,y:88,width:752,height:346),.white,14)
            label("待发货订单",CGPoint(x:48,y:121),21,dark,.semibold)
            for (idx,txt) in ["订单编号","商品名称","联系人","电话"].enumerated() {
                label(txt,CGPoint(x:[48,210,388,513][idx],y:170),14,gray)
            }
            for i in 0...3 {
                let y = 223+54*i
                box(CGRect(x:44,y:y-27,width:710,height:1),bg)
                label("JG-20260\(98-i)",CGPoint(x:48,y:y),15,dark)
                label(["陶瓷杯","咖啡豆","果酱","橙汁"][i],CGPoint(x:210,y:y),16,dark)
                label(["林小满","周一","夏禾","陈先生"][i],CGPoint(x:388,y:y),16,dark)
                if i != 0 { label("已隐藏",CGPoint(x:515,y:y),15,gray) }
            }
        case .design:
            box(CGRect(x:0,y:0,width:800,height:460),NSColor(hex:0xDFE5EB))
            label("名片正面   /   01",CGPoint(x:110,y:43),14,gray)
            let frame = CGRect(x:110,y:66,width:580,height:335)
            drawShadow(16) { box(frame,NSColor(hex:0xF9F7EC),4) }
            box(CGRect(x:150,y:111,width:66,height:66),NSColor(hex:0xFF763E),33)
            box(CGRect(x:185,y:111,width:44,height:66),dark,3)
            label("山野设计",CGPoint(x:150,y:208),23,dark,.semibold)
            label("林小满     品牌设计师",CGPoint(x:296,y:270),21,dark,.medium)
            label("SHANYE   /   STUDIO",CGPoint(x:478,y:137),15,dark,.semibold)
        }
        label(number,CGPoint(x:target.minX+6,y:target.midY),20,dark,.medium)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using:.png,properties:[:])!
    }
}
