import AppKit
import SwiftUI
import Vision
import Translation

enum Reader {
    static func lines(_ image:CGImage) throws -> String {
        let prefs = UserDefaults.standard
        if prefs.bool(forKey:"preferQR") {
            let codes = VNDetectBarcodesRequest()
            codes.symbologies = [.qr]
            try VNImageRequestHandler(cgImage:image).perform([codes])
            let payloads = codes.results?.compactMap(\.payloadStringValue) ?? []
            if !payloads.isEmpty { return payloads.joined(separator:"\n") }
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans","zh-Hant","en-US","ja-JP","ko-KR"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage:image).perform([request])
        let strings = request.results?.compactMap{$0.topCandidates(1).first?.string} ?? []
        if strings.isEmpty { throw ShotError.message("没有识别到文字，请选择更清晰的范围") }
        var text = strings.joined(separator:prefs.bool(forKey:"singleLine") ? " ":"\n")
        if prefs.bool(forKey:"asciiSigns") {
            for (from,to) in zip("，。！？：（）；"," ,.!?:();".dropFirst()) {
                text = text.replacingOccurrences(of:String(from),with:String(to))
            }
        }
        return text
    }
}

private struct ReadResult:View {
    let source:String
    let copy:(String)->Void
    let retry:()->Void
    let floatWindow:(Bool)->Void
    @AppStorage("translator") var provider = 0
    @AppStorage("ocrFloating") var floating = false
    @State var error:String?
    @State var result = ""
    @State var copied = false
    @AppStorage("targetLanguage") var language = "zh-Hans"
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("识别原文").font(.headline)
                Spacer()
                Toggle("置顶",isOn:$floating).onChange(of:floating) { _,v in floatWindow(v) }
                Button("再次识别") { retry() }
                Button("复制原文") { copy(source); copied = true }
            }
            ScrollView { Text(source).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                .padding(14).background(.background,in:RoundedRectangle(cornerRadius:10))
            HStack {
                TranslationOptions()
                Spacer()
                if provider != 4 {
                    Button("打开翻译网页") {
                        do { try WebTranslator.open(source,using:provider,language:language) }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            if provider == 4 {
                if #available(macOS 15.0,*) {
                    HStack {
                        Picker("翻译为",selection:$language) {
                            ForEach(["zh-Hans","en","ja","ko","fr","de","es","it"],id:\.self) { key in
                                Text(Locale(identifier:"zh_CN").localizedString(forIdentifier:key) ?? key).tag(key)
                            }
                        }.frame(width:240)
                        Spacer()
                        Button("复制译文") { copy(result); copied = true }.disabled(result.isEmpty)
                    }
                    TranslationContent(source:source,language:language,result:$result).id(language+source)
                } else { Text("翻译需要 macOS 15 或更高版本") }
            }
            Text(copied ? "已复制":"可选中文字复制").foregroundStyle(.secondary)
        }.padding(20).frame(width:590,height:provider == 4 ? 550:360)
    }
}

@available(macOS 15.0,*)
private struct TranslationContent:View {
    let source:String
    let language:String
    @Binding var result:String
    @State var errorText:String?
    var body:some View {
        ScrollView {
            Text(errorText ?? (result.isEmpty ? "正在准备系统翻译…" : result))
                .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
        }.padding(14).background(.background,in:RoundedRectangle(cornerRadius:10))
        .translationTask(source:nil,target:Locale.Language(identifier:language)) { session in
            result = ""
            do { result = try await session.translate(source).targetText }
            catch { errorText = "无法翻译，请确认目标语言与原文不同，并检查系统语言包。\n"+error.localizedDescription }
        }
    }
}

extension AppController {
    func readEditor(_ translate:Bool) {
        guard let image = editor.canvas.output else { return }
        recognize(image,translate:translate)
    }
    func recognize(_ image:CGImage,translate:Bool) {
        let title = translate ? "截图翻译":"截图识字"
        present(title,ProgressView("正在识别文字…").frame(width:340,height:150))
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try Reader.lines(image) }
            DispatchQueue.main.async { [self] in
                guard secondary[title]?.isVisible == true else { return }
                do {
                    let text = try result.get()
                    let prefs = UserDefaults.standard
                    let provider = prefs.integer(forKey:"translator")
                    let web = translate && provider != 4
                    if web && !prefs.bool(forKey:"reviewWeb") {
                        do {
                            try WebTranslator.open(text,using:provider,language:prefs.string(forKey:"targetLanguage") ?? "zh-Hans")
                            secondary[title]?.close()
                            return
                        } catch { notice(error.localizedDescription) }
                    }
                    if !translate && prefs.bool(forKey:"ocrCopy") {
                        board.clearContents()
                        board.setString(text,forType:.string)
                        secondary[title]?.close()
                        return
                    }
                    let result = ReadResult(source:text,copy:{ [weak self] value in
                        self?.board.clearContents()
                        self?.board.setString(value,forType:.string)
                        if prefs.bool(forKey:"ocrClose") { self?.secondary[title]?.close() }
                    },retry:{ [weak self] in
                        self?.secondary[title]?.orderOut(nil)
                        self?.beginCapture(translate ? .translate:.ocr)
                    },floatWindow:{ [weak self] v in self?.secondary[title]?.level = v ? .floating:.normal })
                    present(title,result).level = prefs.bool(forKey:"ocrFloating") ? .floating:.normal
                } catch { secondary[title]?.close(); notice(error.localizedDescription) }
            }
        }
    }
    func sampleColor() {
        colorSampler.show { [weak self] selected in
            guard let self,let c = selected else { return }
            let prefs = UserDefaults.standard
            let rgb = ColorCode.components(c,space:prefs.integer(forKey:"colorSpace"))
            let hex = String(format:"#%02X%02X%02X",rgb[0],rgb[1],rgb[2])
            let decimal = "rgb(\(rgb[0]), \(rgb[1]), \(rgb[2]))"
            let value = ColorCode.string(rgb,mode:prefs.integer(forKey:"colorMode"),template:prefs.string(forKey:"colorTemplate") ?? "_R, _G, _B")
            board.clearContents()
            board.setString(value,forType:.string)
            present("屏幕取色",HStack(spacing:20) {
                RoundedRectangle(cornerRadius:15).fill(Color(nsColor:c)).frame(width:84,height:84)
                VStack(alignment:.leading,spacing:8) {
                    Text(hex).font(.title2.bold())
                    Text(decimal)
                    Text("已复制 "+value).foregroundStyle(.secondary)
                }.textSelection(.enabled)
            }.padding(24))
        }
    }
}
