import AppKit
import AVFoundation

// 只有显式启动自检时运行，不将采集内容展示、上传或写入测试报告。
final class HardwareCheck:NSObject,AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label:"local.jingge.check")
    private var frames = 0
    private let label = NSTextField(labelWithString:"")
    private var panel:NSPanel?
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("JingGeCheck-"+UUID().uuidString)
    private func report(_ value:String) {
        print(value)
        fflush(stdout)
        label.stringValue = value
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        if sampleBuffer.isValid && sampleBuffer.imageBuffer != nil { frames += 1 }
    }
    @MainActor func run() async {
        let w = NSPanel(contentRect:CGRect(x:0,y:0,width:470,height:120),styleMask:[.titled],backing:.buffered,defer:false)
        panel = w
        w.title = "净格 · 设备自检"
        w.hidesOnDeactivate = false
        w.level = .floating
        label.frame = CGRect(x:20,y:20,width:430,height:74)
        label.maximumNumberOfLines = 3
        label.alignment = .center
        w.contentView?.addSubview(label)
        w.center()
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
        do { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]) }
        catch { report("无法创建临时目录"); return }
        defer {
            do { try FileManager.default.removeItem(at:directory); report("临时目录已删除") }
            catch { report("临时目录清理失败 "+directory.path) }
            w.orderOut(nil)
        }
        report("麦克风自检 · 授权后录制 1 秒，检查后立即删除")
        if await AVCaptureDevice.requestAccess(for:.audio) {
            do {
                let url = directory.appendingPathComponent("input.caf")
                defer { try? FileManager.default.removeItem(at:url) }
                let mic = try AVAudioRecorder(url:url,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:16,AVSampleRateKey:48000,AVNumberOfChannelsKey:1])
                guard mic.record(forDuration:1.1) else { throw ShotError.message("无法录制") }
                try await Task.sleep(nanoseconds:1_400_000_000)
                mic.stop()
                let file = try AVAudioFile(forReading:url)
                report("麦克风采集帧数 \(file.length)")
            } catch { report("麦克风失败 "+error.localizedDescription) }
        } else { report("麦克风未授权") }
        report("摄像头自检 · 授权后短时取帧，仅在内存计数")
        if await AVCaptureDevice.requestAccess(for:.video) {
            do {
                guard let device = AVCaptureDevice.default(for:.video) else { throw ShotError.message("没有可用摄像头") }
                let s = AVCaptureSession()
                let input = try AVCaptureDeviceInput(device:device)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self,queue:queue)
                guard s.canAddInput(input) else { throw ShotError.message("输入设备不可用") }
                s.addInput(input)
                guard s.canAddOutput(output) else { throw ShotError.message("相机输出不可用") }
                s.addOutput(output)
                await Task.detached { s.startRunning() }.value
                try? await Task.sleep(nanoseconds:1_600_000_000)
                await Task.detached { s.stopRunning() }.value
                report("摄像头有效帧数 \(queue.sync { frames })")
            } catch { report("摄像头失败 "+error.localizedDescription) }
        } else { report("摄像头未授权") }
        report("系统音频自检 · 采样 1 秒并删除，不采集桌面图像")
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            do {
                let tap = SoundTap()
                let url = directory.appendingPathComponent("system.caf")
                try await tap.start(url)
                try? await Task.sleep(nanoseconds:1_100_000_000)
                try await tap.stop()
                let file = try AVAudioFile(forReading:url)
                report("系统音频采集帧数 \(file.length)")
            } catch { report("系统音频失败 "+error.localizedDescription) }
        } else { report("未获得屏幕与系统录音权限") }
    }
}

@main
enum DeviceCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await HardwareCheck().run()
            NSApp.terminate(nil)
        }
        app.run()
    }
}
