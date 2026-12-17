import AVFoundation

// 独立录音通过会话选择输入设备，不更改系统默认麦克风。
final class Microphone:NSObject,AVCaptureFileOutputRecordingDelegate {
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioFileOutput()
    var finished:((Error?)->Void)?
    @MainActor func start(_ url:URL,deviceID:String) async throws {
        guard await AVCaptureDevice.requestAccess(for:.audio) else { throw ShotError.message("请在系统设置中允许净格使用麦克风") }
        guard let device = deviceID.isEmpty ? AVCaptureDevice.default(for:.audio):AVCaptureDevice(uniqueID:deviceID),
              device.hasMediaType(.audio) else { throw ShotError.message("录音设备已断开，请重新选择麦克风") }
        let input = try AVCaptureDeviceInput(device:device)
        guard session.canAddInput(input) else { throw ShotError.message("无法连接麦克风") }
        session.addInput(input)
        guard session.canAddOutput(output),AVCaptureAudioFileOutput.availableOutputFileTypes().contains(.caf) else {
            throw ShotError.message("不支持此录音设备的输出格式")
        }
        session.addOutput(output)
        output.audioSettings = [AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:16,
                                AVSampleRateKey:48000,AVNumberOfChannelsKey:1,AVLinearPCMIsFloatKey:false,
                                AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
        await Task.detached { [session] in session.startRunning() }.value
        guard session.isRunning else { throw ShotError.message("麦克风没有启动") }
        output.startRecording(to:url,outputFileType:.caf,recordingDelegate:self)
    }
    func pause() { output.pauseRecording() }
    func resume() { output.resumeRecording() }
    func stop() { output.stopRecording() }
    func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,
                    from connections:[AVCaptureConnection],error:Error?) {
        DispatchQueue.global().async { [session] in session.stopRunning() }
        DispatchQueue.main.async { self.finished?(error) }
    }
}
