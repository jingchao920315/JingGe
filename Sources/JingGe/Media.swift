import AVFoundation
import ScreenCaptureKit
import UniformTypeIdentifiers
import AppKit

enum Media {
    static func animation(_ source:URL,to url:URL,fps:Int,percent:Double) async throws {
        let asset = AVURLAsset(url:source)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite,seconds > 0 else { throw ShotError.message("没有可用的视频帧") }
        let rate = max(1,min(30,fps)), n = Int(ceil(seconds*Double(rate)))
        guard let video = try await asset.loadTracks(withMediaType:.video).first,
              let output = CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,n,nil)
        else { throw ImageFailure.encode }
        let original = try await video.load(.naturalSize)
        let generator = AVAssetImageGenerator(asset:asset)
        generator.maximumSize = CGSize(width:original.width*percent,height:original.height*percent)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds:1.0/Double(rate),preferredTimescale:600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        CGImageDestinationSetProperties(output,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        for i in 0..<n {
            let t = CMTime(value:Int64(i),timescale:Int32(rate))
            let frame = try await generator.image(at:t).image
            CGImageDestinationAddImage(output,frame,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:1/Double(rate)]] as CFDictionary)
        }
        guard CGImageDestinationFinalize(output) else { throw ImageFailure.encode }
    }

    static func audio(_ input:URL,to url:URL) throws {
        let ext = url.pathExtension.lowercased()
        let src = try AVAudioFile(forReading:input)
        let format = src.processingFormat
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer { try? FileManager.default.removeItem(at:temp) }
        var settings:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:format.sampleRate,
            AVNumberOfChannelsKey:format.channelCount,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,
            AVLinearPCMIsBigEndianKey:ext == "aif" || ext == "aiff"]
        if ext == "m4a" {
            settings = [AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:format.sampleRate,
                        AVNumberOfChannelsKey:format.channelCount,AVEncoderBitRateKey:160000]
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8192) else { throw ImageFailure.encode }
        try autoreleasepool {
            let file = try AVAudioFile(forWriting:ext == "mp3" ? temp:url,settings:settings)
            while src.framePosition < src.length {
                try src.read(into:buffer)
                if buffer.frameLength == 0 { break }
                try file.write(from:buffer)
            }
        }
        if ext == "mp3" {
            let task = Process()
            task.executableURL = Bundle.main.url(forResource:"lame",withExtension:nil,subdirectory:"MP3") ??
                URL(fileURLWithPath:".build/MP3/lame")
            task.arguments = ["--silent","-V","2",temp.path,url.path]
            try task.run()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { throw ShotError.message("MP3 编码失败") }
        }
    }
}

// 系统录音只订阅音频，不写入屏幕视频。
final class SoundTap:NSObject,SCStreamOutput,SCStreamDelegate {
    private let queue = DispatchQueue(label:"local.jingge.sound")
    private var stream:SCStream?
    private var file:AVAudioFile?
    private var paused = false
    private var failed:Error?
    private var path:URL!
    var onFailure:((Error)->Void)?
    func start(_ url:URL) async throws {
        path = url
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        guard let display = content.displays.first else { throw ShotError.message("无法访问系统声音") }
        let filter = SCContentFilter(display:display,excludingWindows:[])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        config.width = 4
        config.height = 4
        config.minimumFrameInterval = CMTime(value:1,timescale:1)
        let s = SCStream(filter:filter,configuration:config,delegate:self)
        try s.addStreamOutput(self,type:.audio,sampleHandlerQueue:queue)
        stream = s
        try await s.startCapture()
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { self.onFailure?(error) }
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .audio,!paused,failed == nil,let desc = sample.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc),
              let format = AVAudioFormat(streamDescription:asbd),sample.numSamples > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(sample.numSamples)) else { return }
        buffer.frameLength = buffer.frameCapacity
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample,at:0,frameCount:Int32(sample.numSamples),into:buffer.mutableAudioBufferList)
        guard status == noErr else { failed = ShotError.message("系统音频采样失败"); return }
        do {
            if file == nil { file = try AVAudioFile(forWriting:path,settings:format.settings) }
            try file?.write(from:buffer)
        } catch { failed = error }
    }
    func pause(_ value:Bool) { queue.sync { paused = value } }
    func stop() async throws {
        try await stream?.stopCapture()
        stream = nil
        try queue.sync {
            defer { file = nil }
            if let failed { throw failed }
            if file == nil { throw ShotError.message("未收到系统声音，请检查权限和音频播放状态") }
        }
    }
}

final class RecordingOverlay {
    private var camera:AVCaptureSession?
    private(set) var inset:CameraInset?
    private(set) var ink:ScreenInk?
    private var panels = [NSPanel]()
    private var monitor:Any?
    private var expiry:Timer?
    private func panel(_ frame:CGRect)->NSPanel {
        let w = NSPanel(contentRect:frame,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hidesOnDeactivate = false
        w.level = .floating
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panels.append(w)
        w.orderFrontRegardless()
        return w
    }
    @MainActor func start(_ region:Region) async throws {
        let prefs = UserDefaults.standard
        let box = CGRect(x:region.screen.minX+region.rect.minX,y:region.screen.maxY-region.rect.maxY,
                         width:region.rect.width,height:region.rect.height)
        if prefs.bool(forKey:"videoInk") {
            let w = panel(box)
            let view = ScreenInk(frame:CGRect(origin:.zero,size:box.size))
            w.contentView = view
            ink = view
        }
        if prefs.bool(forKey:"camera") {
            guard box.width >= 120,box.height >= 96 else { throw ShotError.message("画中画需要更大的录制区域") }
            let id = prefs.string(forKey:"cameraID") ?? ""
            guard await AVCaptureDevice.requestAccess(for:.video),
                  let device = id.isEmpty ? AVCaptureDevice.default(for:.video):AVCaptureDevice(uniqueID:id),
                  device.hasMediaType(.video) else { throw ShotError.message("摄像头不可用，请检查所选设备与系统权限") }
            let s = AVCaptureSession()
            if s.canSetSessionPreset(.medium) { s.sessionPreset = .medium }
            let input = try AVCaptureDeviceInput(device:device)
            let out = AVCaptureVideoDataOutput()
            out.alwaysDiscardsLateVideoFrames = true
            guard s.canAddInput(input) else { throw ShotError.message("无法打开摄像头") }
            s.addInput(input)
            guard s.canAddOutput(out) else { throw ShotError.message("摄像头输出不可用") }
            s.addOutput(out)
            let shape = prefs.integer(forKey:"pipShape")
            let rect = InsetLayout(area:box).rect(corner:prefs.integer(forKey:"pipCorner"),percent:prefs.integer(forKey:"pipSize"),wide:shape == 2)
            let w = panel(rect)
            w.ignoresMouseEvents = prefs.bool(forKey:"pipLocked")
            let view = CameraInset(frame:rect,area:box,shape:shape,mirrored:prefs.bool(forKey:"pipMirror"))
            inset = view
            w.contentView = view
            out.setSampleBufferDelegate(view,queue:DispatchQueue(label:"local.jingge.inset",qos:.userInitiated))
            camera = s
            await Task.detached { s.startRunning() }.value
            for _ in 0..<50 where view.frames == 0 { try await Task.sleep(nanoseconds:60_000_000) }
            guard s.isRunning,view.frames > 0 else { throw ShotError.message("未收到相机画面，请检查设备占用情况") }
        }
        if prefs.bool(forKey:"showKeys") {
            guard AXIsProcessTrusted() else { throw ShotError.message("显示修饰键需要辅助功能权限") }
            let font = min(44,max(14,prefs.double(forKey:"keySize")))
            let right = prefs.integer(forKey:"pipCorner")%2 == 1
            let width = max(1,min(6*font,box.width-24))
            let f = CGRect(x:right ? box.maxX-width-12:box.minX+12,y:box.minY+12,width:width,height:font+20)
            let w = panel(f)
            let field = NSTextField(labelWithString:"")
            field.font = .boldSystemFont(ofSize:font)
            field.textColor = .white
            field.alignment = .center
            field.drawsBackground = true
            field.backgroundColor = NSColor.black.withAlphaComponent(0.72)
            w.contentView = field
            w.alphaValue = 0.01
            // 仅处理修饰键状态，避免收集用户输入的文字。
            monitor = NSEvent.addGlobalMonitorForEvents(matching:.flagsChanged) { [weak self] event in
                let mods = event.modifierFlags
                let text = (mods.contains(.control) ? "⌃":"")+(mods.contains(.option) ? "⌥":"")+(mods.contains(.shift) ? "⇧":"")+(mods.contains(.command) ? "⌘":"")
                if !text.isEmpty {
                    field.stringValue = text
                    w.alphaValue = 1
                    self?.expiry?.invalidate()
                    self?.expiry = Timer.scheduledTimer(withTimeInterval:max(0.3,prefs.double(forKey:"keyDuration")),repeats:false) { _ in field.stringValue = ""; w.alphaValue = 0.01 }
                }
            }
        }
    }
    func windows()->[CGWindowID] { panels.map{CGWindowID($0.windowNumber)} }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        expiry?.invalidate()
        panels.forEach { $0.orderOut(nil) }
        panels = []
        ink = nil
        inset = nil
        if let camera { DispatchQueue.global().async { camera.stopRunning() } }
        camera = nil
    }
}
