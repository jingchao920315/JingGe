import AppKit
import NaturalLanguage
import SwiftUI

enum WebTranslator {
    static let names = ["百度翻译","Google 翻译","有道词典","DeepL","系统翻译","自定义网页"]
    static func link(_ text:String,service:Int,language:String,custom:String="") throws -> URL {
        let raw = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ShotError.message("没有可翻译的文字") }
        let allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"))
        let query = raw.addingPercentEncoding(withAllowedCharacters:allowed) ?? ""
        let target = language == "zh-Hans" ? "zh" : language
        let detected = NLLanguageRecognizer.dominantLanguage(for:raw)?.rawValue ?? "auto"
        let source = detected.hasPrefix("zh") ? "zh" : detected
        let input = source == target ? (target == "zh" ? "en":"zh") : source
        let lookup = ["ja":"jp","ko":"kor","fr":"fra","es":"spa"]
        let path:String
        switch service {
        case 0:
            path = "https://fanyi.baidu.com/mtpe-individual/multimodal?query=\(query)&lang=\(lookup[input] ?? input)2\(lookup[target] ?? target)"
        case 1: path = "https://translate.google.com/?sl=auto&tl=\(target == "zh" ? "zh-CN":target)&text=\(query)&op=translate"
        case 2: path = "https://www.youdao.com/result?word=\(query)&lang=en"
        case 3: path = "https://www.deepl.com/zh/translator#\(input)/\(target == "zh" ? "zh-hans":target)/\(query)"
        case 5:
            guard custom.contains("{text}") else { throw ShotError.message("请在自定义网址中加入 {text}") }
            path = custom.replacingOccurrences(of:"{text}",with:query).replacingOccurrences(of:"{target}",with:target)
        default: throw ShotError.message("请先选择网页翻译服务")
        }
        guard let url = URL(string:path),url.scheme=="https",url.host != nil,url.user == nil else {
            throw ShotError.message("翻译地址必须为有效的 HTTPS 网页")
        }
        guard url.absoluteString.count < 8000 else { throw ShotError.message("文字过长，请选取较短内容后重试") }
        return url
    }
    static func open(_ text:String,using service:Int,language:String) throws {
        let url = try link(text,service:service,language:language,custom:UserDefaults.standard.string(forKey:"translateTemplate") ?? "")
        guard NSWorkspace.shared.open(url) else { throw ShotError.message("无法打开默认浏览器") }
    }
}
struct TranslationOptions:View {
    @AppStorage("translator") var provider = 0
    @AppStorage("translateTemplate") var format = ""
    var body:some View {
        Picker("翻译服务",selection:$provider) {
            ForEach(WebTranslator.names.indices,id:\.self) { i in Text(WebTranslator.names[i]).tag(i) }
        }
        if provider == 5 { TextField("自定义 HTTPS 地址",text:$format,prompt:Text("使用 {text} 和 {target} 占位")) }
    }
}

enum ColorCode {
    static func components(_ color:NSColor,space:Int)->[Int] {
        let options:[NSColorSpace] = [.sRGB,.displayP3,.adobeRGB1998,.genericRGB,.deviceRGB]
        let c = color.usingColorSpace(options.indices.contains(space) ? options[space]:.sRGB) ?? .black
        return [c.redComponent,c.greenComponent,c.blueComponent].map { Int(round(max(0,min(1,$0))*255)) }
    }
    static func string(_ rgb:[Int],mode:Int,template:String)->String {
        switch mode {
        case 1:return "rgb(\(rgb[0]), \(rgb[1]), \(rgb[2]))"
        case 2:return template.replacingOccurrences(of:"_R",with:String(rgb[0])).replacingOccurrences(of:"_G",with:String(rgb[1])).replacingOccurrences(of:"_B",with:String(rgb[2]))
        default:return String(format:mode == 3 ? "%02X%02X%02X":"#%02X%02X%02X",rgb[0],rgb[1],rgb[2])
        }
    }
}
