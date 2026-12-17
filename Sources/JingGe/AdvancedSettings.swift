import AppKit
import SwiftUI
import AVFoundation
import ServiceManagement

struct StorageOptions:View {
    @AppStorage("shotAction") var action = 0
    @AppStorage("imageFormat") var format = 0
    @AppStorage("imageQuality") var quality = 0.92
    @AppStorage("directSave") var direct = false
    @AppStorage("afterSave") var after = 0
    @AppStorage("openApp") var application = ""
    var body: some View {
        Picker("普通截图完成后",selection:$action) {
            Text("打开编辑器").tag(0); Text("复制原图").tag(1); Text("保存原图").tag(2)
            Text("保存并复制原图").tag(3); Text("立即贴图").tag(4); Text("加入贴图库").tag(5)
        }
        if action != 0 { Text("此动作跳过编辑器，不会自动遮挡隐私。").foregroundStyle(.orange) }
        Picker("文件格式",selection:$format) { Text("PNG").tag(0); Text("JPEG").tag(1); Text("TIFF").tag(2) }
        if format == 1 { Slider(value:$quality,in:0.1...1,step:0.01) { Text("JPEG 质量  \(Int(quality*100))%") } }
        Toggle("⌘S 直接保存到默认目录",isOn:$direct)
        Picker("保存文件后",selection:$after) {
            Text("无动作").tag(0); Text("在访达中显示").tag(1); Text("用默认应用打开").tag(2); Text("指定应用").tag(3)
        }
        if after == 3 {
            Button(application.isEmpty ? "选择应用…":URL(fileURLWithPath:application).lastPathComponent) {
                let picker = NSOpenPanel()
                picker.allowedContentTypes = [.applicationBundle]
                picker.directoryURL = URL(fileURLWithPath:"/Applications")
                if picker.runModal() == .OK,let url = picker.url { application = url.path }
            }
        }
    }
}
struct MarkOptions:View {
    @AppStorage("filled") var filled = false
    @AppStorage("opacity") var opacity = 1.0
    @AppStorage("textFont") var font = ""
    @AppStorage("textStyle") var style = 0
    @AppStorage("doubleCopy") var doubleCopy = false
    @State var revision = 0
    var body:some View {
        Section("样式与操作") {
            Toggle("矩形与椭圆使用实心填充",isOn:$filled)
            Toggle("双击画布复制",isOn:$doubleCopy)
            Slider(value:$opacity,in:0.15...1,step:0.05) { Text("标注不透明度  \(Int(opacity*100))%") }
            Text("不透明度只影响普通标注，合成马赛克始终完全覆盖。").foregroundStyle(.secondary)
            Picker("文字样式",selection:$style) {
                Text("纯文字").tag(0); Text("描边").tag(1); Text("底色").tag(2)
            }
            Picker("字体",selection:$font) {
                Text("系统默认").tag("")
                ForEach(NSFontManager.shared.availableFontFamilies,id:\.self) { name in Text(name).tag(name) }
            }
        }
        Section("编辑器单键切换") {
            ForEach(Tool.allCases,id:\.rawValue) { t in
                Picker(t.title,selection:Binding(get:{t.key},set:{ key in
                    let old = t.key
                    if let other = Tool.allCases.first(where:{$0.key == key}) {
                        UserDefaults.standard.set(old,forKey:"tool.\(other.rawValue)")
                    }
                    UserDefaults.standard.set(key,forKey:"tool.\(t.rawValue)")
                    revision += 1
                })) {
                    ForEach(Array("0123456789abcdefghijklmnopqrstuvwxyz").map(String.init),id:\.self) { key in Text(key.uppercased()).tag(key) }
                }
            }.id(revision)
        }
    }
}
struct RecordingOptions:View {
    let audio:Bool
    @AppStorage("audioFormat") var audioFormat = 0
    @AppStorage("recordSystem") var systemAudio = false
    @AppStorage("videoFormat") var videoFormat = 0
    @AppStorage("videoQuality") var quality = 0
    @AppStorage("gifScale") var scale = 0.5
    @AppStorage("gifRate") var gifFPS = 10
    @AppStorage("videoDelay") var delay = 0
    @AppStorage("videoCursor") var cursor = true
    @AppStorage("showKeys") var keys = false
    @AppStorage("camera") var camera = false
    @AppStorage("micDevice") var mic = ""
    @AppStorage("audioMic") var audioMic = ""
    @AppStorage("audioLimit") var audioLimit = 0
    @AppStorage("videoLimit") var videoLimit = 0
    @AppStorage("audioFolder") var audioFolder = ""
    @AppStorage("videoFolder") var videoFolder = ""
    var body: some View {
        Section("录制选项") {
            if audio {
                Picker("来源",selection:$systemAudio) { Text("麦克风").tag(false); Text("系统声音").tag(true) }
                if !systemAudio {
                    Picker("录音设备",selection:$audioMic) {
                        Text("系统默认").tag("")
                        ForEach(AVCaptureDevice.DiscoverySession(deviceTypes:[.microphone,.external],mediaType:.audio,position:.unspecified).devices,id:\.uniqueID) { input in
                            Text(input.localizedName).tag(input.uniqueID)
                        }
                    }
                }
                Picker("录音格式",selection:$audioFormat) { Text("M4A").tag(0); Text("AIFF").tag(1); Text("MP3").tag(2) }
                if audioFormat == 2 { Link("使用 LAME 编码器",destination:URL(string:"https://lame.sourceforge.io/")!) }
            } else {
                Picker("录屏格式",selection:$videoFormat) { Text("MP4").tag(0); Text("MOV").tag(1); Text("GIF").tag(2) }
                Picker("清晰度上限",selection:$quality) { Text("4K").tag(0); Text("1080p").tag(1); Text("720p").tag(2) }
                if videoFormat == 2 {
                    Stepper("GIF 每秒 \(gifFPS) 帧",value:$gifFPS,in:1...30)
                    Slider(value:$scale,in:0.1...1,step:0.1) { Text("GIF 尺寸 \(Int(scale*100))%") }
                    Text("GIF 无声音。长时间录制建议选择 MP4。")
                }
                Stepper("开始前延时 \(delay) 秒",value:$delay,in:0...20)
                Toggle("显示光标",isOn:$cursor)
                Toggle("显示修饰键提示，不采集打字内容",isOn:$keys)
                Toggle("摄像头画中画",isOn:$camera)
                Picker("麦克风设备",selection:$mic) {
                    Text("系统默认").tag("")
                    ForEach(AVCaptureDevice.DiscoverySession(deviceTypes:[.microphone,.external],mediaType:.audio,position:.unspecified).devices,id:\.uniqueID) { device in
                        Text(device.localizedName).tag(device.uniqueID)
                    }
                }
            }
            HStack {
                Text("定时停止（秒，0 表示不限）")
                Spacer()
                TextField("时长",value:audio ? $audioLimit:$videoLimit,format:.number).frame(width:85)
            }
            Button("选择保存目录…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                if panel.runModal() == .OK,let url = panel.url {
                    if audio { audioFolder = url.path } else { videoFolder = url.path }
                }
            }
            Text(audio ? audioFolder:videoFolder).font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct LoginOption:View {
    @State var enabled = SMAppService.mainApp.status == .enabled
    @State var error = ""
    var body:some View {
        Toggle("登录时启动净格",isOn:Binding(get:{enabled},set:{ value in
            do {
                if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                enabled = SMAppService.mainApp.status == .enabled
                error = value && !enabled ? "请在系统设置的登录项中允许净格。":""
            } catch { self.error = error.localizedDescription }
        }))
        if !error.isEmpty { Text(error).foregroundStyle(.orange) }
    }
}

struct ScrollOptions:View {
    @AppStorage("scrollAuto") var auto = false
    @AppStorage("scrollFinish") var finish = false
    @AppStorage("scrollHover") var hover = false
    @AppStorage("scrollPreview") var preview = true
    @AppStorage("scrollStep") var step = 28
    @AppStorage("scrollDelay") var delay = 680
    var body:some View {
        Section("滚动长截图") {
            Toggle("框选后自动滚动",isOn:$auto)
            Toggle("指针移出选区时暂停",isOn:$hover)
            Toggle("页面连续静止后自动完成",isOn:$finish)
            Toggle("显示最近一帧预览",isOn:$preview)
            Stepper("每次滚动选区高度的 \(step)%",value:$step,in:10...50,step:2)
            Stepper("滚动后等待 \(delay) 毫秒",value:$delay,in:300...1800,step:20)
            Text("请将选区中心对准正文。自动滚动需要辅助功能权限。动态页面建议缩短步长、延长等待时间。")
        }
    }
}

struct InsetOptions:View {
    @AppStorage("camera") var camera = false
    @AppStorage("cameraID") var device = ""
    @AppStorage("pipShape") var shape = 0
    @AppStorage("pipCorner") var corner = 0
    @AppStorage("pipSize") var size = 26
    @AppStorage("pipLocked") var locked = false
    @AppStorage("pipMirror") var mirror = false
    @AppStorage("videoInk") var ink = false
    @AppStorage("showKeys") var keys = false
    @AppStorage("keyDuration") var duration = 1.2
    @AppStorage("keySize") var font = 24
    var body:some View {
        if camera {
            Section("摄像头画中画") {
                Picker("摄像头",selection:$device) {
                    Text("系统默认").tag("")
                    ForEach(AVCaptureDevice.DiscoverySession(deviceTypes:[.builtInWideAngleCamera,.external],mediaType:.video,position:.unspecified).devices,id:\.uniqueID) { item in
                        Text(item.localizedName).tag(item.uniqueID)
                    }
                }
                Picker("外形",selection:$shape) {
                    Text("圆形").tag(0); Text("圆角方形").tag(1); Text("横向 4∶3").tag(2)
                }
                Picker("初始位置",selection:$corner) {
                    Text("右下").tag(0); Text("左下").tag(1); Text("右上").tag(2); Text("左上").tag(3)
                }
                Stepper("宽度占选区的 \(size)%",value:$size,in:12...48,step:2)
                Toggle("水平镜像",isOn:$mirror)
                Toggle("锁定位置并允许鼠标穿透",isOn:$locked)
                Text("默认可在选区内拖动，浮窗会录入视频。暂停时摄像头仍保持预览。")
            }
        }
        Section("屏幕标注与提示") {
            Toggle("在录制控制条显示标注和清空按钮",isOn:$ink)
            if keys {
                Stepper("修饰键字号  \(font) pt",value:$font,in:14...44,step:2)
                Slider(value:$duration,in:0.3...4,step:0.1) { Text("显示 \(duration,specifier:"%.1f") 秒") }
            }
        }
    }
}

struct PermissionOptions:View {
    @State private var access = [false,false,false,false]
    private let names = ["屏幕与系统录音","辅助功能","摄像头","麦克风"]
    private let pages = ["ScreenCapture","Accessibility","Camera","Microphone"]
    private func update() {
        access = [CGPreflightScreenCaptureAccess(),CGPreflightPostEventAccess(),AVCaptureDevice.authorizationStatus(for:.video) == .authorized,AVCaptureDevice.authorizationStatus(for:.audio) == .authorized]
    }
    var body:some View {
        Section("本机权限") {
            ForEach(names.indices,id:\.self) { i in
                HStack {
                    Text(names[i])
                    Spacer()
                    Label(access[i] ? "已允许":"未获授权",systemImage:access[i] ? "checkmark.circle.fill":"exclamationmark.circle")
                        .foregroundStyle(access[i] ? Color(nsColor:.accent):.secondary)
                    Button("系统设置") {
                        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+pages[i]) { NSWorkspace.shared.open(url) }
                    }
                }
            }
            Text("截图和录屏需要屏幕权限，自动滚动需要辅助功能。若开关已开启仍显示未授权，请核对应用路径并退出后重新打开。")
            Text(Bundle.main.bundleURL.path).font(.caption).textSelection(.enabled)
            HStack {
                Button("在访达中定位净格") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                Button("重新检查") { update() }
            }
        }.onAppear { update() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in update() }
    }
}
