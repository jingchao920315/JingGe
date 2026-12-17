import AppKit
import UniformTypeIdentifiers

enum Still {
    static let formats:[UTType] = [.png,.jpeg,.tiff]
    static var selected:UTType { formats[min(2,max(0,UserDefaults.standard.integer(forKey:"imageFormat")))] }
    static func encode(_ image:CGImage,as format:UTType) throws -> Data {
        if format == .png { return try Raster.png(image) }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data,format.identifier as CFString,1,nil) else { throw ImageFailure.encode }
        let quality = UserDefaults.standard.double(forKey:"imageQuality")
        let options:[CFString:Any] = [kCGImageDestinationLossyCompressionQuality:quality == 0 ? 0.92:quality,
            kCGImageDestinationBackgroundColor:NSColor.white.cgColor]
        CGImageDestinationAddImage(dest,image,options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageFailure.encode }
        return data as Data
    }
    static func path(_ type:UTType)->URL {
        let dir = UserDefaults.standard.string(forKey:"defaultFolder").map{URL(fileURLWithPath:$0)} ??
            FileManager.default.urls(for:.picturesDirectory,in:.userDomainMask)[0]
        return dir.appendingPathComponent("净格-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(5))").appendingPathExtension(type.preferredFilenameExtension ?? "png")
    }
}

extension AppController {
    func didSave(_ url:URL) {
        remember(url)
        let prefs = UserDefaults.standard
        switch prefs.integer(forKey:"afterSave") {
        case 1: NSWorkspace.shared.activateFileViewerSelecting([url])
        case 2: NSWorkspace.shared.open(url)
        case 3:
            if let path = prefs.string(forKey:"openApp") {
                NSWorkspace.shared.open([url],withApplicationAt:URL(fileURLWithPath:path),configuration:.init()) { _,error in
                    if let error { DispatchQueue.main.async { self.notice(error.localizedDescription) } }
                }
            }
        default: break
        }
    }
    func deliver(_ result:CGImage) throws {
        let action = UserDefaults.standard.integer(forKey:"shotAction")
        if action == 0 { load { try Raster(pixels:result) }; return }
        if [2,3].contains(action) {
            let file = Still.path(Still.selected)
            try Still.encode(result,as:Still.selected).write(to:file,options:.withoutOverwriting)
            didSave(file)
        }
        if [1,3,4,5].contains(action) {
            let image = try Raster.png(result)
            if action == 4 { pins.pin(image) }
            else if action == 5 { pins.remember(image,clipboard:false) }
            else { try Clipboard.write(image,to:board); pins.remember(image,clipboard:true) }
        }
    }
}
