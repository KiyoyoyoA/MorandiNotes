import Foundation
import AVFoundation
import Speech
import Combine

/// 语音转文字目的地
enum SpeechRecordingTarget: Equatable {
    case capsule
    case note(UUID)
}

/// 基于 AVAudioEngine + SFSpeechRecognizer 的原生实时语音转文字管理器
@MainActor
final class SpeechManager: ObservableObject {
    static let shared = SpeechManager()

    @Published var isRecording: Bool = false
    @Published var liveText: String = ""
    @Published var errorMessage: String?
    @Published var statusHint: String = ""
    @Published var waveformBars: [CGFloat] = Array(repeating: 0.12, count: 16)
    @Published var currentTarget: SpeechRecordingTarget?

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?
    private var lastWaveformUpdate: CFAbsoluteTime = 0
    private var onCompletionHandler: ((String) -> Void)?

    private init() {
        self.speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
            ?? SFSpeechRecognizer()
    }

    /// 请求麦克风与语音识别权限后开始录音
    func startRecording(target: SpeechRecordingTarget, onComplete: @escaping (String) -> Void) {
        if isRecording {
            stopRecording()
            return
        }

        errorMessage = nil
        liveText = ""
        statusHint = "正在准备麦克风…"
        currentTarget = target
        onCompletionHandler = onComplete

        if target == .capsule {
            NotesStore.shared.recordingNoteID = nil
        } else if case .note(let id) = target {
            NotesStore.shared.recordingNoteID = id
        }

        Task {
            let micGranted = await requestMicrophonePermission()
            guard micGranted else {
                self.failWith("请在「系统设置 → 隐私与安全性 → 麦克风」中允许 MorandiNotes 使用麦克风。")
                return
            }

            let speechGranted = await requestSpeechPermission()
            guard speechGranted else {
                self.failWith("请在「系统设置 → 隐私与安全性 → 语音识别」中允许 MorandiNotes 进行语音转文字。")
                return
            }

            self.beginAudioSession()
        }
    }

    func stopRecording() {
        guard isRecording || audioEngine != nil else { return }

        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()

        let finalCaptured = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        let completion = onCompletionHandler

        recognitionTask?.finish()
        cleanupEngineOnly()

        isRecording = false
        statusHint = ""
        currentTarget = nil
        NotesStore.shared.recordingNoteID = nil
        waveformBars = Array(repeating: 0.12, count: 16)
        onCompletionHandler = nil

        if !finalCaptured.isEmpty {
            completion?(finalCaptured)
        }
    }

    func cancelRecording() {
        recognitionTask?.cancel()
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        cleanupEngineOnly()

        isRecording = false
        liveText = ""
        statusHint = ""
        currentTarget = nil
        NotesStore.shared.recordingNoteID = nil
        waveformBars = Array(repeating: 0.12, count: 16)
        onCompletionHandler = nil
    }

    private func beginAudioSession() {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            failWith("系统语音识别服务当前不可用，请检查网络或系统听写设置。")
            return
        }

        cleanupEngineOnly()

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = false // 允许系统智能选择（离线/在线无缝切换以提高中文准确率）
        }

        let inputNode = engine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
            failWith("未检测到可用的音频输入设备。")
            return
        }

        // 在音频线程安全写入 buffer，并节流计算波形
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            request.append(buffer)
            let rms = Self.computeRMS(buffer: buffer)
            let now = CFAbsoluteTimeGetCurrent()
            Task { @MainActor [weak self] in
                guard let self else { return }
                if now - self.lastWaveformUpdate >= 0.045 {
                    self.lastWaveformUpdate = now
                    self.pushWaveformSample(rms)
                }
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            failWith("启动音频引擎失败：\(error.localizedDescription)")
            return
        }

        self.audioEngine = engine
        self.recognitionRequest = request
        self.isRecording = true
        self.statusHint = "正在聆听，请说话…"

        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    self.liveText = result.bestTranscription.formattedString
                    if result.isFinal && !self.isRecording {
                        // 已在 stopRecording 处理，这里无需重复触发
                    }
                }
                if let error, self.isRecording {
                    // 部分系统静默超时码无需当成硬错误弹窗
                    let nsErr = error as NSError
                    if nsErr.code != 1110 && nsErr.code != 216 {
                        self.errorMessage = "语音识别中断：\(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func cleanupEngineOnly() {
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
    }

    private func failWith(_ message: String) {
        cleanupEngineOnly()
        isRecording = false
        statusHint = ""
        currentTarget = nil
        NotesStore.shared.recordingNoteID = nil
        errorMessage = message
    }

    private func pushWaveformSample(_ rms: Float) {
        // 将 RMS 对数映射到 0.12 ~ 1.0 之间
        let normalized = min(max(CGFloat(rms) * 9.5, 0.12), 1.0)
        var next = waveformBars
        if !next.isEmpty {
            next.removeFirst()
        }
        next.append(normalized)
        waveformBars = next
    }

    nonisolated private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        return sqrtf(sum / Float(frameLength))
    }

    private func requestMicrophonePermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func requestSpeechPermission() async -> Bool {
        let status = SFSpeechRecognizer.authorizationStatus()
        switch status {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { authStatus in
                    continuation.resume(returning: authStatus == .authorized)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}
