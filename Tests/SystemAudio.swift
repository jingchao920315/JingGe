import AppKit
import AVFoundation

// 按用户授权独立运行 1 秒系统录音检查。只报告有效帧数，不保留样本。
@main
enum SystemAudioCheck {
    @MainActor static func main() async {
        _ = NSApplication.shared
        guard CGPreflightScreenCaptureAccess() else { print("测试进程未获权限"); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("JingGeCheck-"+UUID().uuidString+".caf")
        defer {
            try? FileManager.default.removeItem(at:url)
            print("测试文件已删除",!FileManager.default.fileExists(atPath:url.path))
        }
        do {
            let tap = SoundTap()
            try await tap.start(url)
            try await Task.sleep(nanoseconds:1_150_000_000)
            try await tap.stop()
            let file = try AVAudioFile(forReading:url)
            print("系统录音解码帧数",file.length)
        } catch { print("系统录音自检失败",error.localizedDescription) }
    }
}
