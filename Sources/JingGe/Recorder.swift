import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

final class Recorder:NSObject,ObservableObject,SCStreamDelegate {
    weak var app:AppController?
    private var systemTap:SoundTap?
    private var audioDest:URL?
    private var gifDest:URL?
    private var limit:Timer?
    let overlay = RecordingOverlay()
    @Published var drawing = false
    func toggleInk() {
        guard let ink = overlay.ink,!waiting else { return }
        drawing.toggle()
        ink.drawing = drawing
    }
    private var mic:Microphone?
    private var stream:SCStream?
    private var recording:NSObject?
    private var panel:NSPanel?
    private var target:URL?
    private var segments = [URL]()
    private var started = Date()
    private var elapsed:TimeInterval = 0
    @Published var paused = false
    @Published var waiting = false
    @Published var title = ""
    var videoActive:Bool { stream != nil }
    var audioActive:Bool { mic != nil || systemTap != nil }
    var active:Bool { videoActive || audioActive || waiting }
    var seconds:Int { Int(elapsed+(paused ? 0 : Date().timeIntervalSince(started))) }

    private func choose(_ type:UTType)->URL? {
        NSApp.activate(ignoringOtherApps:true)
        let save = NSSavePanel()
        save.allowedContentTypes = [type]
        save.nameFieldStringValue = "净格-\(Int(Date().timeIntervalSince1970)).\(type.preferredFilenameExtension ?? "mp4")"
        let isAudio = type.conforms(to:.audio)
        save.directoryURL = UserDefaults.standard.string(forKey:isAudio ? "audioFolder":"videoFolder").map{ URL(fileURLWithPath:$0) } ?? app?.saveFolder
        if !isAudio, UserDefaults.standard.bool(forKey:"fastVideo"),
           let path = UserDefaults.standard.string(forKey:"videoFolder"),!path.isEmpty,FileManager.default.isWritableFile(atPath:path) {
            let name = "净格-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6))"
            return URL(fileURLWithPath:path).appendingPathComponent(name).appendingPathExtension(type.preferredFilenameExtension ?? "mp4")
        }
        save.prompt = "开始录制"
        save.message = !isAudio ? "选择视频保存位置。录制选区，暂停后继续将自动合并片段。":"选择录音保存位置。"
        guard save.runModal() == .OK else { return nil }
        return save.url
    }
    private func show(_ text:String) {
        title = text
        let maxSeconds = UserDefaults.standard.integer(forKey:audioActive ? "audioLimit":"videoLimit")
        if maxSeconds > 0 {
            limit = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { [weak self] _ in
                guard let self,!self.waiting,!self.paused,self.seconds >= maxSeconds else { return }
                self.stop()
            }
        }
        elapsed = 0
        started = Date()
        paused = false
        let w = NSPanel(contentRect:CGRect(x:0,y:0,width:474,height:54),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        w.isOpaque = false
        w.hidesOnDeactivate = false
        w.level = .floating
        w.isMovableByWindowBackground = true
        w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        w.backgroundColor = .clear
        w.contentView = NSHostingView(rootView:RecorderHUD(recorder:self))
        let f = Region.current.visibleFrame
        w.setFrameOrigin(CGPoint(x:f.midX-237,y:f.maxY-72))
        w.orderFrontRegardless()
        panel = w
        app?.status?.isVisible = true
        app?.status?.button?.title = " ●"
    }
    @available(macOS 15.0,*)
    static func join(_ parts:[URL],to url:URL) async throws {
        let mix = AVMutableComposition()
        for part in parts {
            let asset = AVURLAsset(url:part)
            let duration = try await asset.load(.duration)
            guard duration.seconds > 0 else { throw ShotError.message("录制片段过短") }
            try await mix.insertTimeRange(CMTimeRange(start:.zero,duration:duration),of:asset,at:mix.duration)
        }
        guard let exporter = AVAssetExportSession(asset:mix,presetName:AVAssetExportPresetPassthrough) else {
            throw ShotError.message("无法初始化视频合并")
        }
        try await exporter.export(to:url,as:url.pathExtension == "mov" ? .mov:.mp4)
    }
    private func finishVideo() {
        guard stream != nil else { return }
        stream = nil
        drawing = false
        overlay.stop()
        guard #available(macOS 15.0,*),segments.count > 1,let url = target else { close(); return }
        waiting = true
        title = "合并中"
        let files = segments
        Task { @MainActor in
            let temp = url.deletingLastPathComponent().appendingPathComponent(".净格-合并-"+UUID().uuidString+"."+url.pathExtension)
            do {
                try await Self.join(files,to:temp)
                _ = try FileManager.default.replaceItemAt(url,withItemAt:temp)
                for part in files.dropFirst() { try? FileManager.default.removeItem(at:part) }
                segments = [url]
                close()
            } catch {
                try? FileManager.default.removeItem(at:temp)
                close(ShotError.message("合并失败，已保留分段文件。"+error.localizedDescription))
                NSWorkspace.shared.activateFileViewerSelecting(files)
            }
        }
    }
    private func close(_ error:Error? = nil) {
        limit?.invalidate()
        drawing = false
        overlay.stop()
        if let dest = gifDest,let input = segments.first,error == nil {
            gifDest = nil
            title = "转码中"
            waiting = true
            let settings = UserDefaults.standard
            Task { @MainActor in
                do {
                    try await Media.animation(input,to:dest,fps:settings.integer(forKey:"gifRate"),percent:settings.double(forKey:"gifScale"))
                    segments = [dest]
                    try? FileManager.default.removeItem(at:input)
                    close()
                } catch { close(ShotError.message("GIF 生成失败，原片保存在 "+input.path)) }
            }
            return
        }
        gifDest = nil
        audioDest = nil
        systemTap = nil
        let files = segments
        stream = nil
        mic = nil
        recording = nil
        segments = []
        target = nil
        paused = false
        waiting = false
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        app?.status?.button?.title = ""
        if let error { app?.notice(error.localizedDescription) }
        else if let url = files.last,app != nil {
            app?.remember(url)
            if UserDefaults.standard.bool(forKey:"playAfter") { NSWorkspace.shared.open(url) }
            else { NSWorkspace.shared.activateFileViewerSelecting(files) }
        }
    }
    func toggleAudio() {
        if audioActive { stop(); return }
        let prefs = UserDefaults.standard
        let format = [UTType.mpeg4Audio,.aiff,.mp3][min(2,max(0,prefs.integer(forKey:"audioFormat")))]
        guard !active,let url = choose(format) else { return }
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".caf")
        audioDest = url
        waiting = true
        Task { @MainActor in
            defer { waiting = false }
            do {
                if prefs.bool(forKey:"recordSystem") {
                    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                        throw ShotError.message("请在系统设置的隐私与安全性中允许净格录制屏幕与系统音频，再重新打开净格。")
                    }
                    let tap = SoundTap()
                    tap.onFailure = { [weak self,weak tap] error in
                        if let self, self.systemTap === tap { self.close(error) }
                    }
                    systemTap = tap
                    try await tap.start(input)
                } else {
                    let output = Microphone()
                    output.finished = { [weak self,weak output] error in
                        guard let self, self.mic === output else { return }
                        if let error { self.close(error) } else { self.finishAudio() }
                    }
                    mic = output
                    try await output.start(input,deviceID:prefs.string(forKey:"audioMic") ?? "")
                    guard mic === output else { return }
                }
                segments = [input]
                show(systemTap == nil ? "录音":"系统音")
            } catch { close(error) }
        }
    }
    private func finishAudio() {
        guard let input = segments.first,let output = audioDest else { return }
        mic = nil
        systemTap = nil
        waiting = true
        title = "保存中"
        Task { @MainActor in
            do {
                try await Task.detached { try Media.audio(input,to:output) }.value
                segments = [output]
                try? FileManager.default.removeItem(at:input)
                close()
            } catch { close(ShotError.message("转码失败，原始录音保存在 "+input.path)) }
        }
    }
    @MainActor func video(_ region:Region,destination:URL? = nil) async throws {
        guard #available(macOS 15.0,*) else { throw ShotError.message("录屏需 macOS 15 或更新版本") }
        let prefs = UserDefaults.standard
        let format = [UTType.mpeg4Movie,.quickTimeMovie,.gif][max(0,min(2,prefs.integer(forKey:"videoFormat")))]
        guard !active,let output = destination ?? choose(format) else { return }
        waiting = true
        defer { if stream == nil { waiting = false } }
        let delay = max(0,min(20,prefs.integer(forKey:"videoDelay")))
        if delay > 0 { try await Task.sleep(nanoseconds:UInt64(delay)*1_000_000_000) }
        var ready = false
        defer { if !ready { overlay.stop() } }
        try await overlay.start(region)
        let (filter,config) = try await region.source(including:overlay.windows())
        let url = format == .gif ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4"):output
        config.capturesAudio = format != .gif && prefs.bool(forKey:"sysAudio")
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = format != .gif && prefs.bool(forKey:"videoMic")
        if config.captureMicrophone {
            guard await AVCaptureDevice.requestAccess(for:.audio) else { throw ShotError.message("请先允许麦克风权限或关闭麦克风录制") }
        }
        config.showsCursor = prefs.bool(forKey:"videoCursor")
        config.showMouseClicks = prefs.bool(forKey:"clicks")
        if let uid = prefs.string(forKey:"micDevice"),!uid.isEmpty { config.microphoneCaptureDeviceID = uid }
        let maxHeight = [2160.0,1080,720][max(0,min(2,prefs.integer(forKey:"videoQuality")))]
        let ratio = min(1,maxHeight*16/9/Double(config.width),maxHeight/Double(config.height))
        config.width = max(16,Int(Double(config.width)*ratio)/2*2)
        config.height = max(16,Int(Double(config.height)*ratio)/2*2)
        config.minimumFrameInterval = CMTime(value:1,timescale:Int32(max(1,min(60,prefs.integer(forKey:"fps")))))
        let s = SCStream(filter:filter,configuration:config,delegate:self)
        stream = s
        gifDest = format == .gif ? output:nil
        target = url
        waiting = true
        do {
            try attach(s,url)
            try await s.startCapture()
            guard self.stream === s else { return }
            ready = true
            show("录屏")
            waiting = false
        } catch { segments = []; close(); throw error }
    }
    @available(macOS 15.0,*)
    private func attach(_ s:SCStream,_ url:URL) throws {
        let cfg = SCRecordingOutputConfiguration()
        cfg.outputURL = url
        cfg.outputFileType = url.pathExtension == "mov" ? .mov:.mp4
        let out = SCRecordingOutput(configuration:cfg,delegate:self)
        try s.addRecordingOutput(out)
        recording = out
        segments.append(url)
    }
    func pause() {
        guard !waiting,active else { return }
        do {
            if let systemTap { systemTap.pause(!paused) }
            else if let mic {
                if paused {
                    mic.resume()
                } else { mic.pause() }
            } else if #available(macOS 15.0,*), let stream,let url = target {
                if paused {
                    let file = url.deletingPathExtension().lastPathComponent+"-分段-"+String(UUID().uuidString.prefix(6))+"."+url.pathExtension
                    try attach(stream,url.deletingLastPathComponent().appendingPathComponent(file))
                } else if let out = recording as? SCRecordingOutput {
                    try stream.removeRecordingOutput(out)
                    waiting = true
                }
            }
            if paused { started = Date() } else { elapsed += Date().timeIntervalSince(started) }
            paused.toggle()
        } catch { app?.notice(error.localizedDescription) }
    }
    func stop() {
        guard !waiting else { return }
        if let systemTap {
            waiting = true
            Task { @MainActor in
                do { try await systemTap.stop(); finishAudio() } catch { close(error) }
            }
        } else if let mic { waiting = true; mic.stop() }
        else if let stream {
            waiting = true
            title = "保存中"
            Task { @MainActor in
                do {
                    try await stream.stopCapture()
                    if self.stream === stream && self.recording == nil { self.finishVideo() }
                } catch { if self.stream === stream { close(error) } }
            }
        }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { if self.stream === stream { self.close(error) } }
    }
}

@available(macOS 15.0,*)
extension Recorder:SCRecordingOutputDelegate {
    func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error) {
        DispatchQueue.main.async {
            guard self.recording === recordingOutput else { return }
            self.stream?.stopCapture(completionHandler:nil)
            self.close(error)
        }
    }
    func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {
        DispatchQueue.main.async {
            guard self.recording === recordingOutput else { return }
            self.recording = nil
            if self.paused { self.waiting = false } else { self.finishVideo() }
        }
    }
}

private struct RecorderHUD:View {
    @ObservedObject var recorder:Recorder
    var body:some View {
        HStack {
            Circle().fill(recorder.paused ? Color.orange : .red).frame(width:10,height:10)
            Text(recorder.title)
            TimelineView(.periodic(from:.now,by:1)) { _ in
                Text(String(format:"%02d:%02d",recorder.seconds/60,recorder.seconds%60)).monospacedDigit()
            }
            Spacer()
            if let ink = recorder.overlay.ink {
                Button(recorder.drawing ? "穿透":"标注") { recorder.toggleInk() }.help("拖动绘制，右键撤回上一笔，切换穿透后继续操作原窗口")
                Button("清空") { ink.clear() }
            }
            Button(recorder.paused ? "继续":"暂停") { recorder.pause() }
            Button("停止") { recorder.stop() }.buttonStyle(.borderedProminent).tint(.red)
        }.disabled(recorder.waiting).padding(14).frame(width:474,height:54).background(.regularMaterial,in:RoundedRectangle(cornerRadius:15))
    }
}
