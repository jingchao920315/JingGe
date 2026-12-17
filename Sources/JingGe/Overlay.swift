import AppKit
import AVFoundation
import CoreImage

struct InsetLayout {
    let area:CGRect
    func rect(corner:Int,percent:Int,wide:Bool) -> CGRect {
        let padding = min(12,min(area.width,area.height)*0.06)
        let w = min(360,area.width*CGFloat(min(48,max(12,percent)))/100,area.height*0.56)
        let h = wide ? w*0.75:w
        return CGRect(x:corner%2 == 0 ? area.maxX-padding-w:area.minX+padding,
                      y:corner < 2 ? area.minY+padding:area.maxY-padding-h,width:w,height:h).integral
    }
}

// 将相机帧作为普通图层内容显示，避免录制到预览层的空白占位。
final class CameraInset:NSView, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let context = CIContext(options:[.cacheIntermediates:false])
    private let delivery = DispatchSemaphore(value:1)
    private let area:CGRect
    private var anchor = CGPoint.zero
    private var origin = CGPoint.zero
    private(set) var frames = 0
    private let mirrored:Bool
    init(frame:CGRect,area:CGRect,shape:Int,mirrored:Bool) {
        self.area = area
        self.mirrored = mirrored
        super.init(frame:CGRect(origin:.zero,size:frame.size))
        wantsLayer = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        layer?.borderWidth = 2
        layer?.borderColor = NSColor.white.withAlphaComponent(0.84).cgColor
        layer?.cornerRadius = shape == 0 ? frame.width/2:min(16,frame.height/6)
        toolTip = "拖动画中画调整位置"
    }
    required init?(coder:NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        anchor = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
    }
    override func mouseDragged(with event:NSEvent) {
        let p = NSEvent.mouseLocation
        window?.setFrameOrigin(CGPoint(x:max(area.minX,min(area.maxX-bounds.width,origin.x+p.x-anchor.x)),
                                       y:max(area.minY,min(area.maxY-bounds.height,origin.y+p.y-anchor.y))))
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        guard let pixel = sampleBuffer.imageBuffer, delivery.wait(timeout:.now()) == .success else { return }
        var image = CIImage(cvPixelBuffer:pixel)
        if mirrored { image = image.oriented(.upMirrored) }
        let factor = min(1,800/image.extent.width)
        image = image.transformed(by:CGAffineTransform(scaleX:factor,y:factor))
        guard let cg = context.createCGImage(image,from:image.extent) else { delivery.signal(); return }
        DispatchQueue.main.async {
            defer { self.delivery.signal() }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layer?.contents = cg
            CATransaction.commit()
            self.frames += 1
        }
    }
}

final class ScreenInk:NSView {
    private var lines = [[CGPoint]]()
    var drawing = false {
        didSet { window?.ignoresMouseEvents = !drawing; window?.invalidateCursorRects(for:self) }
    }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { if drawing { addCursorRect(bounds,cursor:.crosshair) } }
    override func mouseDown(with event:NSEvent) { lines.append([convert(event.locationInWindow,from:nil)]) }
    override func mouseDragged(with event:NSEvent) {
        guard !lines.isEmpty else { return }
        lines[lines.count-1].append(convert(event.locationInWindow,from:nil))
        needsDisplay = true
    }
    override func rightMouseDown(with event:NSEvent) { _ = lines.popLast(); needsDisplay = true }
    func clear() { lines = []; needsDisplay = true }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.white.withAlphaComponent(0.005).setFill()
        bounds.fill()
        for points in lines where points.count > 1 {
            let path = NSBezierPath()
            path.move(to:points[0])
            for p in points.dropFirst() { path.line(to:p) }
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.lineWidth = 6
            NSColor.white.setStroke()
            path.stroke()
            path.lineWidth = 4
            NSColor.systemRed.setStroke()
            path.stroke()
        }
    }
}
