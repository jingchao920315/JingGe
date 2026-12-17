import AppKit
import AVFoundation

if CommandLine.arguments.contains("--check-permissions") {
    print("麦克风",AVCaptureDevice.authorizationStatus(for:.audio) == .authorized)
    print("摄像头",AVCaptureDevice.authorizationStatus(for:.video) == .authorized)
    print("屏幕与系统录音",CGPreflightScreenCaptureAccess())
    print("辅助功能",AXIsProcessTrusted())
    print("发送滚轮事件",CGPreflightPostEventAccess())
    fflush(stdout)
    exit(0)
}

if CommandLine.arguments.contains("--request-permissions") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        application.activate(ignoringOtherApps:true)
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        application.terminate(nil)
    }
    application.run()
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
