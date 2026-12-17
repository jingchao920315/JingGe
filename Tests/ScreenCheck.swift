import AppKit
import AVFoundation
import ScreenCaptureKit

@available(macOS 15.0,*)
final class ScreenCheck:NSObject,SCRecordingOutputDelegate {
    private var done = false
    private var failure:Error?
    func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {
        DispatchQueue.main.async { self.done = true }
    }
    func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error) {
        DispatchQueue.main.async { self.failure = error; self.done = true }
    }

    // 只允许捕获当前测试进程创建的窗口。此测试不采集系统声音、麦克风或其他窗口。
    @MainActor func check() async throws {
        let w = NSWindow(contentRect:CGRect(x:80,y:80,width:500,height:300),styleMask:.borderless,backing:.buffered,defer:false)
        w.backgroundColor = .systemTeal
        let v = NSImageView()
        v.image = NSImage(data:Sample.admin.png())
        v.imageScaling = .scaleProportionallyUpOrDown
        w.contentView = v
        w.orderBack(nil)
        defer { w.orderOut(nil) }
        try await Task.sleep(nanoseconds:300_000_000)
        let content = try await SCShareableContent.currentProcess
        guard let win = content.windows.first(where:{Int($0.windowID) == w.windowNumber && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier})
            else { throw ShotError.message("测试进程窗口不可用") }
        let filter = SCContentFilter(desktopIndependentWindow:win)
        let config = SCStreamConfiguration()
        config.width = 1000
        config.height = 600
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.capturesAudio = false
        config.captureMicrophone = false
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        precondition(image.width == 1000 && image.height == 600)
        let url = URL(fileURLWithPath:".build/测试单窗口.png")
        try Raster.png(image).write(to:url)
        print("通过：ScreenCaptureKit 截取测试窗口")
        let document = try ScrollStack.stack([Sample.admin,Sample.chat].map { try Raster($0.png()).image })
        let scroll = ScrollStack()
        for y in [0,160,340,520] {
            let part = document.cropping(to:CGRect(x:180,y:y,width:1000,height:600))!
            v.image = NSImage(cgImage:part,size:w.frame.size)
            w.displayIfNeeded()
            try await Task.sleep(nanoseconds:200_000_000)
            let actual = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
            try scroll.add(actual)
        }
        precondition(scroll.height == 1120)
        print("通过：对测试窗口进行 4 次真实取帧并去重拼接")
        let options = SCRecordingOutputConfiguration()
        options.outputURL = URL(fileURLWithPath:".build/测试录屏-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at:options.outputURL) }
        let output = SCRecordingOutput(configuration:options,delegate:self)
        let stream = SCStream(filter:filter,configuration:config,delegate:nil)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        for sample in Sample.allCases {
            v.image = NSImage(data:sample.png())
            try await Task.sleep(nanoseconds:400_000_000)
        }
        try await stream.stopCapture()
        for _ in 0..<50 where !done { try await Task.sleep(nanoseconds:100_000_000) }
        if let failure { throw failure }
        let asset = AVURLAsset(url:options.outputURL)
        let seconds = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType:.video)
        precondition(done && seconds > 0.5 && tracks.count == 1)
        let joined = options.outputURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".mp4")
        defer { try? FileManager.default.removeItem(at:joined) }
        try await Recorder.join([options.outputURL,options.outputURL],to:joined)
        let total = try await AVURLAsset(url:joined).load(.duration).seconds
        precondition(abs(total-seconds*2) < 0.1)
        let movie = joined.deletingPathExtension().appendingPathExtension("mov")
        let gif = joined.deletingPathExtension().appendingPathExtension("gif")
        defer { try? FileManager.default.removeItem(at:movie); try? FileManager.default.removeItem(at:gif) }
        try await Recorder.join([options.outputURL],to:movie)
        try await Media.animation(movie,to:gif,fps:6,percent:0.5)
        let animation = CGImageSourceCreateWithURL(gif as CFURL,nil)!
        precondition(CGImageSourceGetCount(animation) >= 5 && CGImageSourceCreateImageAtIndex(animation,0,nil)?.width == 500)
        print("通过：暂停片段合并、MOV、GIF 实际转码与尺寸检查")
        print("通过：测试窗口静音录屏 MP4，时长 \(seconds) 秒")
    }

    static func verify() throws {
        guard CGPreflightScreenCaptureAccess() else { print("未获得测试进程屏幕权限，跳过单窗口采集"); return }
        var finished = false
        var failure:Error?
        Task { @MainActor in
            do { try await ScreenCheck().check() } catch { failure = error }
            finished = true
        }
        let time = Date(timeIntervalSinceNow:20)
        while !finished && Date() < time { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.04)) }
        if let failure { throw failure }
        precondition(finished)
    }
}
