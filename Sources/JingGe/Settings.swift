import SwiftUI
import AppKit

extension AppController {
    func preferences(guide:Bool) {
        status?.isVisible = true
        present(guide ? "使用指南":"偏好设置",Preferences(app:self,selection:guide ? 9:0))
    }
}

struct Preferences:View {
    private let pages = ["截图","标注","贴图","取色","录屏","录音","文字识别","截图翻译","通用设置","使用指南"]
    private let icons = ["viewfinder","pencil.tip","pin.fill","eyedropper","video.fill","mic.fill","text.viewfinder","character.bubble","gearshape.fill","book.fill"]
    private let tints:[Color] = [.green,.purple,.mint,.orange,.indigo,.red,.pink,.cyan,.blue,.teal]
    unowned let app:AppController
    @State var selection:Int
    @ObservedObject private var store:ShortcutStore
    @AppStorage("blurSize") var blurSize = 26.0
    @AppStorage("lightShadow") var lightShadow = false
    @AppStorage("frameDelay") var frameDelay = 0
    @AppStorage("pinRadius") var pinRadius = 0.0
    @AppStorage("pinButtons") var pinButtons = false
    @AppStorage("singleSpace") var singleSpace = false
    @AppStorage("noDoubleClose") var noDoubleClose = false
    @AppStorage("preferQR") var preferQR = true
    @AppStorage("asciiSigns") var asciiSigns = false
    @AppStorage("ocrCopy") var ocrCopy = false
    @AppStorage("ocrClose") var ocrClose = false
    @AppStorage("ocrFixed") var ocrFixed = false
    @AppStorage("reviewWeb") var reviewWeb = false
    @AppStorage("colorTemplate") var colorTemplate = "_R, _G, _B"
    @AppStorage("colorMode") var colorMode = 0
    @AppStorage("colorSpace") var colorSpace = 0
    @AppStorage("watermark") var watermark = ""
    @AppStorage("saveCopy") var saveCopy = false
    @AppStorage("cursor") var cursor = false
    @AppStorage("crosshair") var crosshair = true
    @AppStorage("shadow") var shadow = false
    @AppStorage("radius") var radius = 0.0
    @AppStorage("wide") var wide = 400
    @AppStorage("tall") var tall = 300
    @AppStorage("delay") var delay = 3
    @AppStorage("sound") var sound = false
    @AppStorage("keepOpen") var keepOpen = false
    @AppStorage("skipWarning") var skipWarning = false
    @AppStorage("privateMode") var privateMode = false
    @AppStorage("pinLimit") var pinLimit = 16
    @AppStorage("pinOpacity") var opacity = 1.0
    @AppStorage("rightCancel") var rightCancel = true
    @AppStorage("timedSound") var timedSound = true
    @AppStorage("onlyModified") var onlyModified = false
    @AppStorage("fastVideo") var fastVideo = false
    @AppStorage("videoMic") var videoMic = false
    @AppStorage("sysAudio") var sysAudio = true
    @AppStorage("clicks") var clicks = false
    @AppStorage("playAfter") var playAfter = false
    @AppStorage("fps") var fps = 30
    @AppStorage("targetLanguage") var language = "zh-Hans"
    @AppStorage("singleLine") var singleLine = false
    @AppStorage("doubleModifier") var doubleModifier = 0
    @AppStorage("doubleAction") var doubleAction = "capture"
    @AppStorage("optionOnly") var optionOnly = false
    @AppStorage("fontWeight") var fontWeight = 6
    @AppStorage("cellSize") var cellSize = 12

    init(app:AppController,selection:Int) {
        self.app = app
        _selection = State(initialValue:selection)
        _store = ObservedObject(wrappedValue:app.shortcuts)
    }
    var body:some View {
        HStack(spacing:0) {
            VStack(spacing:4) {
                HStack(spacing:12) {
                    Image(nsImage:croc).resizable().scaledToFit().frame(width:66)
                    VStack(alignment:.leading) {
                        Text("净格").font(.title2.bold())
                        Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.4.0").foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(.vertical,20).padding(.leading,5)
                ForEach(pages.indices,id:\.self) { i in
                    Button { selection = i } label:{
                        HStack(spacing:10) {
                            Image(systemName:icons[i]).font(.system(size:13,weight:.semibold))
                                .foregroundStyle(.white).frame(width:25,height:25).background(tints[i].gradient,in:RoundedRectangle(cornerRadius:7))
                            Text(pages[i]).font(.system(size:14,weight:.medium))
                            Spacer()
                        }.padding(.horizontal,12).frame(height:40).contentShape(Rectangle())
                            .background(selection == i ? Color(nsColor:.selectedFill):.clear,in:RoundedRectangle(cornerRadius:10))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(.horizontal,14).frame(width:192).background(LinearGradient(colors:[Color(nsColor:NSColor(hex:0x17BFFE)).opacity(0.36),Color(nsColor:NSColor(hex:0xFF9EBE)).opacity(0.30),Color.orange.opacity(0.22)],startPoint:.top,endPoint:.bottom))
            Divider()
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text(pages[selection]).font(.title.bold())
                    Spacer()
                    if selection == 0 || selection == 8 {
                        Button("重置快捷键") {
                            for cmd in Command.allCases { UserDefaults.standard.removeObject(forKey:"key."+cmd.rawValue) }
                            optionOnly = false
                            doubleModifier = 0
                            app.registerShortcut()
                        }
                    }
                }.padding(.horizontal,24).padding(.vertical,16)
                Form { content }.formStyle(.grouped).id(selection)
            }
        }.frame(width:850,height:620).background(Color(nsColor:.windowBackgroundColor)).tint(Color(nsColor:.accent))
    }

    @ViewBuilder private func bindings(_ commands:[Command]) -> some View {
        Section("全局快捷键") {
            ForEach(commands) { cmd in
                HStack {
                    Text(cmd.title)
                    Spacer()
                    if store.conflicts.contains(cmd) { Text("已占用").foregroundStyle(.orange) }
                    Text(optionOnly ? "⌥":"⌃⌥").foregroundStyle(.secondary)
                    Picker(cmd.title,selection:Binding(get:{cmd.key},set:{ key in
                        UserDefaults.standard.set(key,forKey:"key."+cmd.rawValue)
                        app.registerShortcut()
                    })) {
                        Text("关闭").tag("")
                        ForEach(Command.keys,id:\.self) { key in Text(key).tag(key) }
                    }.labelsHidden().frame(width:84)
                }
            }
        }
    }
    @ViewBuilder var content:some View {
        switch selection {
        case 0:
            bindings([.capture,.quick,.fixed,.last,.window,.timed,.frame,.scroll,.multi,.merge])
            Section("截图模式") {
                HStack {
                    Text("固定区域（点）")
                    Spacer()
                    TextField("宽",value:$wide,format:.number).frame(width:68)
                    Text("×")
                    TextField("高",value:$tall,format:.number).frame(width:68)
                }
                Stepper("延时全屏截图    \(delay) 秒",value:$delay,in:1...30)
                Toggle("截取鼠标指针",isOn:$cursor)
                Toggle("框选时显示辅助十字线",isOn:$crosshair)
                Toggle("截图完成后播放提示音",isOn:$sound)
                Toggle("延时截图单独播放提示音",isOn:$timedSound)
                Toggle("右键退出框选",isOn:$rightCancel)
                Toggle("圆角与阴影仅用于区域截图",isOn:$onlyModified)
                Toggle("添加阴影",isOn:$shadow)
                if shadow {
                    Slider(value:$blurSize,in:2...60,step:1) { Text("阴影半径  \(Int(blurSize))") }
                    Toggle("使用浅色阴影",isOn:$lightShadow)
                }
                Slider(value:$radius,in:0...64,step:2) { Text("圆角  \(Int(radius)) px") }
            }
            ScrollOptions()
            Section("带壳截图") {
                Button("选择设备模型…") { app.gallery(current:false) }
                Stepper("带壳截图延时  \(frameDelay) 秒",value:$frameDelay,in:0...20)
                TextField("底部水印",text:$watermark,prompt:Text("留空不添加"))
            }
            Section("保存与动作") {
                StorageOptions()
                Toggle("另存后同时复制 PNG 到剪贴板",isOn:$saveCopy)
                Button("选择默认保存目录…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url { UserDefaults.standard.set(url.path,forKey:"defaultFolder") }
                }
            }
            Text("快速截图直接复制选区，不进入编辑器。")
        case 1:
            bindings([.paste])
            Section("下一张图片") {
                Picker("标注线宽",selection:$fontWeight) { ForEach([3,6,9,12],id:\.self) { Text("\($0) px") } }
                Picker("合成马赛克大小",selection:$cellSize) { ForEach([6,12,20],id:\.self) { Text("\($0) px") } }
                Toggle("复制后保持编辑窗口打开",isOn:$keepOpen)
                Toggle("未使用马赛克时跳过输出提醒",isOn:$skipWarning)
            }
            MarkOptions()
            Text("默认工具始终是合成马赛克。颜色和线宽仅用于下一笔。普通标注和半透明高亮无法遮挡隐私。")
        case 2:
            bindings([.pin,.library,.hidePins,.clipboard])
            Section("悬浮窗口") {
                Toggle("固定在创建时的桌面",isOn:$singleSpace)
                Toggle("显示贴图关闭按钮",isOn:$pinButtons)
                Toggle("禁用双击关闭",isOn:$noDoubleClose)
                Slider(value:$pinRadius,in:0...40,step:1) { Text("圆角  \(Int(pinRadius)) pt") }
                Slider(value:$opacity,in:0.2...1,step:0.05) { Text("默认不透明度  \(Int(opacity*100))%") }
                Stepper("每个图库最多保留 \(pinLimit) 张",value:$pinLimit,in:1...60)
                Toggle("不保留历史，开启后清空现有记录",isOn:$privateMode).onChange(of:privateMode) { _,value in
                    if value { app.pins.history = []; app.pins.clips = [] }
                }
            }
            Text("双击关闭，滚动缩放，按住 ⌥ 滚动调节透明度。右键可复制、标注或另存。记录仅在内存中保留。")
        case 3:
            bindings([.color])
            Picker("色域",selection:$colorSpace) {
                Text("sRGB").tag(0); Text("Display P3").tag(1); Text("Adobe RGB").tag(2); Text("普通 RGB").tag(3); Text("设备 RGB").tag(4)
            }
            Picker("复制格式",selection:$colorMode) {
                Text("#HEX").tag(0); Text("RGB").tag(1); Text("自定义").tag(2); Text("HEX").tag(3)
            }
            if colorMode == 2 { TextField("用 _R、_G、_B 代表分量",text:$colorTemplate) }
            Button("立即取色") { app.sampleColor() }
        case 4:
            bindings([.video,.pause,.drawVideo])
            Section("视频与声音") {
                Picker("帧率",selection:$fps) { ForEach([15,24,25,30,50,60],id:\.self) { Text("\($0) fps") } }
                Toggle("选区后直接录到指定目录",isOn:$fastVideo)
                Toggle("录制系统声音",isOn:$sysAudio)
                Toggle("录制麦克风",isOn:$videoMic)
                Toggle("显示鼠标点击",isOn:$clicks)
                Toggle("录制完成后播放",isOn:$playAfter)
            }
            RecordingOptions(audio:false)
            InsetOptions()
            Text("选择区域后指定存储位置。暂停和恢复产生的片段会在结束时自动合并。净格的工具窗口不会出现在录像中。")
        case 5:
            bindings([.audio])
            Toggle("录制完成后播放",isOn:$playAfter)
            RecordingOptions(audio:true)
            Text("录音支持暂停和继续。录制系统声音需要允许屏幕与系统录音权限，录制期间只保存声音。")
        case 6:
            bindings([.ocr])
            Toggle("优先识别二维码",isOn:$preferQR)
            Toggle("将常用中文标点转换为英文标点",isOn:$asciiSigns)
            Toggle("直接复制识别结果，不打开结果窗口",isOn:$ocrCopy)
            Toggle("复制后关闭结果窗口",isOn:$ocrClose)
            Toggle("复用上一次识别区域",isOn:$ocrFixed)
            Button("重新选区") { app.savedOCR = nil; app.performCommand(.ocr) }
            Toggle("将换行合并为空格",isOn:$singleLine)
            Text("使用本机 Vision 识别文字。在编辑器里执行时只读取当前处理后的画面。")
        case 7:
            bindings([.translate])
            TranslationOptions()
            Toggle("打开网站前先预览识别结果",isOn:$reviewWeb)
            Picker("目标语言",selection:$language) {
                ForEach(["zh-Hans","en","ja","ko","fr","de","es","it"],id:\.self) { key in
                    Text(Locale(identifier:"zh_CN").localizedString(forIdentifier:key) ?? key).tag(key)
                }
            }
            Text("默认在浏览器打开百度翻译。识别文字会出现在网址中并发送给所选网站，图片不会上传。处理敏感文字时可选择系统翻译。有道词典适合中英短语查词。")
        case 8:
            Picker("全局组合键",selection:$optionOnly) {
                Text("⌃⌥  Control + Option").tag(false)
                Text("⌥  Option").tag(true)
            }.onChange(of:optionOnly) { _,_ in app.registerShortcut() }
            if !store.conflicts.isEmpty {
                Text("快捷键已占用，请更换字母或组合键。").foregroundStyle(.orange)
            }
            Picker("双击修饰键",selection:$doubleModifier) {
                Text("关闭").tag(0); Text("Option").tag(1); Text("Control").tag(2)
                Text("Shift").tag(3); Text("Command").tag(4)
            }.onChange(of:doubleModifier) { _,_ in app.configureDoublePress() }
            if doubleModifier != 0 {
                Picker("触发功能",selection:$doubleAction) {
                    ForEach([Command.capture,.pin,.paste,.scroll,.ocr,.color]) { cmd in Text(cmd.title).tag(cmd.rawValue) }
                }
                Text("仅检测修饰键状态，跨应用触发可能需要辅助功能权限。")
            }
            LoginOption()
            PermissionOptions()
            Button("打开上次保存目录") { NSWorkspace.shared.open(app.saveFolder) }
            Text("菜单栏左键打开工具，右键编辑剪贴板图片。若隐藏图标，重新打开应用即可恢复。")
        default:
            Section("选区与标注") {
                Text("点击菜单栏图标选择截图，拖动框选。数字 1 至 5 依次锁定正方形、4∶3、16∶9、3∶4、9∶16，0 取消比例。Esc 取消。编辑器底部切换标注工具，⌘Z 撤销，⇧⌘Z 重做。回车复制，⌘S 保存，⌘P 置顶。")
            }
            Section("滚动长截图") {
                Text("仅框选正文，避开视频、滚动条和固定栏。在原应用慢慢向下滚动，每次保留一半重叠。点自动滚动后，会滚动选区中心的窗口。开启移出暂停时需将光标放到选区内。确认尺寸增加后点完成。已有连续截图可以用更多截图方式中的拼接工具。")
            }
            Section("隐私") {
                Text("请完整覆盖敏感信息的边缘。只有马赛克或实色遮挡会替换像素。快速截图和从剪贴板直接贴图会使用原图。")
            }
        }
    }
}
