import AppKit
import ScreenCaptureKit
import AVFoundation

// 仅由独立实测脚本编译。测试只保留统计数值，媒体在退出前删除。
@main enum Live {
    static func main() {
        guard CommandLine.arguments.dropFirst().contains(where:{["--mic","--pip","--external-pip","--scroll"].contains($0)}) else {
            print("请通过 live-test.sh 显式选择实测项目")
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await run(); print("实测通过"); exit(0) }
            catch { print("实测失败",error.localizedDescription); exit(1) }
        }
        app.run()
    }
    @MainActor static func run() async throws {
        let prefs = UserDefaults.standard
        prefs.setVolatileDomain(["scrollAuto":true,"scrollDelay":360,"scrollStep":30,"scrollFinish":true,
            "scrollHover":false,"scrollPreview":true,"videoDelay":0,"camera":true,"pipSize":26,"pipShape":0,
            "pipCorner":0,"pipMirror":true,"cameraID":"","showKeys":false,"videoInk":true,"videoMic":true,
            "sysAudio":false,"micDevice":"","videoLimit":0,"videoFormat":0,"videoQuality":0,"fps":25,
            "videoCursor":false,"playAfter":false],forName:UserDefaults.argumentDomain)
        let screen = NSScreen.screens[0]
        var region = Region(screen,CGRect(x:92,y:160,width:520,height:360))
        fflush(stdout)
        let cross = CGPreflightScreenCaptureAccess() && CGPreflightPostEventAccess()
        print("授权检查",CGPreflightScreenCaptureAccess(),CGPreflightPostEventAccess(),AVCaptureDevice.authorizationStatus(for:.video) == .authorized,AVCaptureDevice.authorizationStatus(for:.audio) == .authorized)
        if CommandLine.arguments.contains("--mic") {
            try await microphone()
            return
        }
        let own = Fixture.make(CGRect(x:screen.frame.minX+92,y:screen.frame.maxY-520,width:520,height:360))
        defer { own.orderOut(nil) }
        region.ownWindow = CGWindowID(own.windowNumber)
        try await Task.sleep(nanoseconds:400_000_000)
        if CommandLine.arguments.contains("--scroll") {
            try await scroll(region)
            if cross,let helper = Bundle.main.url(forResource:"Fixture",withExtension:nil) {
                own.orderOut(nil)
                let task = Process()
                task.executableURL = helper
                let pipe = Pipe()
                task.standardOutput = pipe
                try task.run()
                defer { if task.isRunning { task.terminate() } }
                try await Task.sleep(nanoseconds:750_000_000)
                var other = region
                other.ownWindow = nil
                guard ScrollTarget.locate(other)?.pid == task.processIdentifier else { throw ShotError.message("外部测试窗口没有就绪") }
                try await scroll(other)
                own.orderFrontRegardless()
            }
        }
        guard !CommandLine.arguments.contains("--scroll") else { return }
        if CommandLine.arguments.contains("--external-pip") {
            guard CGPreflightScreenCaptureAccess(),let helper = Bundle.main.url(forResource:"Fixture",withExtension:nil) else {
                throw ShotError.message("独立测试窗口没有屏幕权限")
            }
            own.orderOut(nil)
            let task = Process()
            task.executableURL = helper
            task.arguments = ["--green"]
            task.standardOutput = Pipe()
            try task.run()
            defer { if task.isRunning { task.terminate() } }
            try await Task.sleep(nanoseconds:700_000_000)
            region.ownWindow = nil
            guard ScrollTarget.locate(region)?.pid == task.processIdentifier else { throw ShotError.message("测试窗口没有就绪") }
            try await video(region)
            return
        }
        let background = GreenView(frame:own.contentView!.bounds)
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor(srgbRed:0,green:1,blue:0,alpha:1).cgColor
        own.contentView = background
        own.displayIfNeeded()
        try await Task.sleep(nanoseconds:300_000_000)
        try await video(region)
    }
    @MainActor static func scroll(_ region:Region) async throws {
        let session = LongSession()
        let timeout = Task { @MainActor in
            try await Task.sleep(nanoseconds:9_000_000_000)
            session.cancel = true
        }
        defer { timeout.cancel() }
        let watch = Task { @MainActor in
            var previous = ""
            while !Task.isCancelled {
                if let id = region.ownWindow,let w = NSApp.window(withWindowNumber:Int(id)),let v = w.contentView as? NSScrollView {
                    let current = "\(v.documentVisibleRect) \(session.size) \(session.hint)"
                    if current != previous { print(current); previous = current; fflush(stdout) }
                }
                try await Task.sleep(nanoseconds:160_000_000)
            }
        }
        defer { watch.cancel() }
        let image = try await session.run(region)
        print(region.ownWindow == nil ? "跨进程":"本应用","滚动结果",session.size,session.hint)
        guard let image,image.height == Int(1080*region.scale),image.width == Int(520*region.scale) else { throw ShotError.message("自动滚动结果尺寸错误") }
    }
    @MainActor static func microphone() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("JingGe-mic-"+UUID().uuidString+".caf")
        defer {
            try? FileManager.default.removeItem(at:url)
            print("临时麦克风文件已删除",!FileManager.default.fileExists(atPath:url.path))
        }
        guard let id = AVCaptureDevice.default(for:.audio)?.uniqueID else { throw ShotError.message("未找到麦克风") }
        let mic = Microphone()
        var done = false
        var problem:Error?
        mic.finished = { error in done = true; problem = error }
        try await mic.start(url,deviceID:id)
        try await Task.sleep(nanoseconds:550_000_000)
        mic.pause()
        try await Task.sleep(nanoseconds:250_000_000)
        mic.resume()
        try await Task.sleep(nanoseconds:600_000_000)
        mic.stop()
        for _ in 0..<50 where !done { try await Task.sleep(nanoseconds:100_000_000) }
        if let problem { throw problem }
        let output = try AVAudioFile(forReading:url)
        print("选定麦克风，暂停后继续的音频帧数",output.length)
        guard done,output.length > 24000 else { throw ShotError.message("音轨不完整") }
    }
    @MainActor static func video(_ region:Region) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("JingGe-PiP-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {
            try? FileManager.default.removeItem(at:dir)
            print("临时媒体目录已删除",!FileManager.default.fileExists(atPath:dir.path))
        }
        let url = dir.appendingPathComponent("record.mp4")
        let recorder = Recorder()
        defer { recorder.overlay.stop() }
        try await recorder.video(region,destination:url)
        guard recorder.videoActive,let view = recorder.overlay.inset,let ink = recorder.overlay.ink else { throw ShotError.message("浮层未启动") }
        recorder.toggleInk()
        for (type,pos) in [(NSEvent.EventType.leftMouseDown,CGPoint(x:50,y:180)),(.leftMouseDragged,CGPoint(x:320,y:180))] {
            let event = NSEvent.mouseEvent(with:type,location:pos,modifierFlags:[],timestamp:0,windowNumber:ink.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            if type == .leftMouseDown { ink.mouseDown(with:event) } else { ink.mouseDragged(with:event) }
        }
        recorder.toggleInk()
        try await Task.sleep(nanoseconds:1_550_000_000)
        print("收到相机帧",view.frames)
        recorder.stop()
        for _ in 0..<90 where recorder.active { try await Task.sleep(nanoseconds:100_000_000) }
        guard !recorder.active else { throw ShotError.message("录屏结束超时") }
        let asset = AVURLAsset(url:url)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType:.audio)
        let gen = AVAssetImageGenerator(asset:asset)
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = CMTime(value:1,timescale:10)
        var unique = Set<Data>()
        for t in [0.32,0.78,1.16] {
            let frame = try await gen.image(at:CMTime(seconds:t,preferredTimescale:600)).image
            let w = frame.width,h = frame.height
            let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:Raster.space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(frame,in:CGRect(x:0,y:0,width:w,height:h))
            let bytes = ctx.data!.assumingMemoryBound(to:UInt8.self)
            var patch = Data(),green = 0,red = 0,plain = 0
            for y in 0..<h {
                for x in 0..<w {
                    let px = x*520/w, py = y*360/h
                    let i = (y*w+x)*4
                    let isGreen = Int(bytes[i+1]) > max(Int(bytes[i]),Int(bytes[i+2]))+90
                    if (410..<470).contains(px) && (250..<310).contains(py) {
                        patch.append(bytes[i]); if isGreen { green += 1 }
                    }
                    if (60..<300).contains(px) && (178...182).contains(py) && bytes[i] > 160 && bytes[i+1] < 130 { red += 1 }
                    if px < 300 && py < 120 && isGreen { plain += 1 }
                }
            }
            print("回读",t,"画中画色阶",Set(patch).count,"画中画透底像素",green,"红笔像素",red,"背景像素",plain)
            guard plain > 25000,red > 120,green < patch.count/10,Set(patch).count > 6 else { throw ShotError.message("视频图层不完整") }
            unique.insert(patch)
        }
        print("录屏时长",duration,"音轨",audio.count,"不同画面",unique.count)
        guard !audio.isEmpty,unique.count == 3,view.frames > 5 else { throw ShotError.message("录制数据不完整") }
    }
}
