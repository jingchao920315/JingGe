import AppKit
import SwiftUI
import AVFoundation
import CoreImage

enum Advanced {
    static func run(_ c:AppController) throws {
        var pair = ModifierPair()
        func tap(_ t:TimeInterval,_ flags:NSEvent.ModifierFlags)->Bool {
            let e = NSEvent.keyEvent(with:.flagsChanged,location:.zero,modifierFlags:flags,timestamp:t,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:58)!
            return pair.accept(e,choice:1)
        }
        precondition(!tap(1,.option) && !tap(1.08,[]) && !tap(1.16,.option) && tap(1.24,[]))
        precondition(!tap(2,.option) && !tap(3,[]) && !tap(3.1,.option) && !tap(3.2,[]))
        print("通过：双击修饰键与长按排除")
        let admin = try Raster(Sample.admin.png())
        let area = CGRect(x:-200,y:210,width:520,height:340)
        for mirrored in [true,false] {
            for corner in 0...3 {
                for percent in [12,26,48] {
                    let box = InsetLayout(area:area).rect(corner:corner,percent:percent,wide:mirrored)
                    precondition(area.contains(box))
                }
            }
        }
        let noisy = ScrollStack()
        func page(_ offset:Int,_ delta:Int) throws -> CGImage {
            try Raster.paint(460,420) {
                for y in 0..<420 {
                    let c = UInt32((y+offset)*89%240+delta)
                    NSColor(hex:c*0x010101).setFill()
                    CGRect(x:0,y:y,width:460,height:1).fill()
                    if (y+offset)%23 == 0 {
                        NSColor.black.setFill()
                        CGRect(x:4,y:y,width:82,height:1).fill()
                    }
                }
            }
        }
        try noisy.add(page(0,0))
        let moved = try noisy.add(page(115,2))
        let idle = try noisy.add(page(115,1))
        precondition(moved == 115 && idle == 0 && noisy.height == 535)
        print("通过：不同角落、大小及宽高比的画中画边界，滚动时色阶扰动与静止去重")
        let testDir = URL(fileURLWithPath:".build")
        for type in Still.formats {
            let result = try Still.encode(admin.image,as:type)
            let check = try Raster(result)
            precondition(check.size == admin.size)
        }
        let qr = CIFilter(name:"CIQRCodeGenerator",parameters:["inputMessage":Data("JingGe-QR-268".utf8)])!.outputImage!
        let code = qr.transformed(by:CGAffineTransform(scaleX:12,y:12))
        let white = CIImage(color:.white).cropped(to:code.extent.insetBy(dx:-60,dy:-60))
        let picture = CIContext().createCGImage(code.composited(over:white),from:white.extent)!
        let payload = try Reader.lines(picture)
        precondition(payload == "JingGe-QR-268")
        let sampleText = "Good morning"
        let actual = try WebTranslator.link(sampleText,service:0,language:"zh-Hans")
        let youdao = try WebTranslator.link(sampleText,service:2,language:"zh-Hans")
        let deepl = try WebTranslator.link(sampleText,service:3,language:"zh-Hans")
        precondition(youdao.absoluteString == "https://www.youdao.com/result?word=Good%20morning&lang=en")
        precondition(deepl.absoluteString == "https://www.deepl.com/zh/translator#en/zh-hans/Good%20morning")
        precondition(actual.absoluteString.hasSuffix("query=Good%20morning&lang=en2zh"))
        print("百度网址",actual.absoluteString)
        try actual.absoluteString.write(to:testDir.appendingPathComponent("baidu-url.txt"),atomically:true,encoding:.utf8)
        for service in [0,1,2,3,5] {
            let url = try WebTranslator.link("a & b + # 中文",service:service,language:"zh-Hans",custom:"https://example.org/?q={text}&to={target}")
            precondition(url.absoluteString.contains("%26") && url.absoluteString.contains("%2B") && url.absoluteString.contains("%23"))
        }
        for i in 0...4 {
            let colors = ColorCode.components(NSColor(hex:0xAA170F),space:i)
            precondition(colors.count == 3)
        }
        precondition(ColorCode.string([19,28,188],mode:2,template:"_R + _G + _B") == "19 + 28 + 188")
        print("通过：PNG、JPEG、TIFF 读回，二维码，5 个网页翻译地址编码，五种取色色域")
        let input = testDir.appendingPathComponent("合成音.caf")
        defer { try? FileManager.default.removeItem(at:input) }
        try autoreleasepool {
            let format = AVAudioFormat(standardFormatWithSampleRate:48000,channels:1)!
            let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:48000)!
            buffer.frameLength = buffer.frameCapacity
            for i in 0..<48000 { buffer.floatChannelData![0][i] = 0.2*sin(Float(i)*440*2*Float.pi/48000) }
            try AVAudioFile(forWriting:input,settings:format.settings).write(from:buffer)
        }
        for ext in ["aiff","m4a","mp3"] {
            let output = testDir.appendingPathComponent("合成音."+ext)
            defer { try? FileManager.default.removeItem(at:output) }
            try Media.audio(input,to:output)
            let check = try AVAudioFile(forReading:output)
            precondition(check.length >= 45000 && check.length < 54000)
            let buffer = AVAudioPCMBuffer(pcmFormat:check.processingFormat,frameCapacity:4096)!
            try check.read(into:buffer)
            precondition((0..<4096).contains { abs(buffer.floatChannelData![0][$0]) > 0.1 })
            print("通过：合成音频编码解码",ext)
        }
        let tall = try ScrollStack.stack([admin.image,try Raster(Sample.chat.png()).image,admin.image])
        var hashes = Set<Data>()
        for (index,model) in Device.all.enumerated() {
            let img = try model.render(model.kind == .phone ? tall:admin.image,scale:1,fill:true)
            let image = try Raster.png(img)
            precondition(img.width == Int(model.size.width) && img.height == Int(model.size.height))
            hashes.insert(image)
            if index == 11 || index == 3 { try image.write(to:URL(fileURLWithPath:".build/device-\(index).png")) }
        }
        precondition(hashes.count == 16)
        let poster = try Raster.paint(760,1640) {
            sky(CGRect(x:0,y:0,width:760,height:1640))
            cloud(CGPoint(x:120,y:285),300,.white)
            cloud(CGPoint(x:732,y:450),250,.white)
            cloud(CGPoint(x:24,y:1060),340,.white)
            cloud(CGPoint(x:710,y:1470),400,.white)
            croc.draw(in:CGRect(x:29,y:355,width:702,height:702),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            label("净格",CGPoint(x:380,y:1150),94,NSColor(hex:0x122435),.heavy,center:true)
            label("截图  ·  标注  ·  遮挡",CGPoint(x:380,y:1260),38,NSColor(hex:0x122435),.semibold,center:true)
        }
        let phone = try Device.all[11].render(poster,scale:2,fill:true)
        try Raster.png(phone).write(to:testDir.appendingPathComponent("phone.png"))
        let canvas = c.editor.canvas
        var last:Data?
        for number in ["123 0000 0000","456 7890 1234"] {
            let frame = Sample.admin.target
            let base = try Raster(Sample.admin.png(number))
            let mask = Mask(CGPoint(x:frame.minX*2,y:frame.minY*2),CGPoint(x:frame.maxX*2,y:frame.maxY*2),size:base.size,style:.jade,step:12)!
            let image = try base.apply([.cover(mask),.device(Device.all[3],true,"")])
            let png = try Raster.png(image)
            if let last { precondition(last == png) }
            last = png
        }
        canvas.replace(admin)
        canvas.addDevice(Device.all[11])
        precondition(canvas.output!.height > canvas.output!.width)
        canvas.undo()
        precondition(canvas.output?.width == 1600)
        let w = NSWindow(contentRect:CGRect(x:-4000,y:-4000,width:810,height:610),styleMask:[.titled],backing:.buffered,defer:false)
        w.appearance = NSAppearance(named:.aqua)
        w.contentView = NSHostingView(rootView:DeviceGallery(current:nil) { _ in })
        w.orderBack(nil)
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.3))
        try Workflow.snapshot(w.contentView!,"devices")
        w.orderOut(nil)
        for index in 0...9 {
            w.contentView = NSHostingView(rootView:Preferences(app:c,selection:index))
            w.setContentSize(CGSize(width:850,height:620))
            w.orderBack(nil)
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.08))
            try Workflow.snapshot(w.contentView!,"prefs-\(index)")
            w.orderOut(nil)
        }
        print("通过：10 个偏好页面渲染")
        let f = DeviceFinder(Device.all[11])
        w.contentView = f
        w.setContentSize(f.model.size)
        w.orderBack(nil)
        let probe = NSPanel(contentRect:Region.current.visibleFrame,styleMask:.borderless,backing:.buffered,defer:false)
        let finder = DeviceFinder(Device.all[11])
        probe.contentView = finder
        finder.fit(on:Region.current,scale:0.6)
        var selected:Region?
        finder.finish = { selected = $0 }
        finder.take()
        precondition(selected != nil)
        print("通过：手机透明取景框缩放与确认选区")
        var picked = false
        f.finish = {_ in picked = true}
        f.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,
                  context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!)
        precondition(picked)
        w.orderOut(nil)
        print("通过：16 种独立设备渲染、模型选择页、取景取消、套壳撤销、打码后套壳的字节一致性")
    }
}
