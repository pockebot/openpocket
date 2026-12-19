import AVFAudio
import Observation
import Speech
import UIKit

/// Speech is an input method only. It may change the editable draft, never
/// start a plan, confirm an action, or fall back to a network recognizer.
@MainActor
@Observable
final class Dictation {
    enum Phase { case idle, requesting, listening, finishing }
    private(set) var phase: Phase = .idle
    private(set) var feedback: String?
    var active: Bool { phase != .idle }

    @ObservationIgnored private var token: UUID?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?

    func begin(update: @escaping (String) -> Void) {
        guard !active else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              recognizer.supportsOnDeviceRecognition else {
            feedback = "这台设备暂不支持本机普通话识别，请用键盘输入。"
            return
        }
        self.recognizer = recognizer
        let id = UUID()
        token = id
        phase = .requesting
        feedback = "等待麦克风与语音识别权限…"
        Task {
            let allowed = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
            guard token == id else { return }
            guard allowed else { return cancel("未获语音识别权限，请在系统设置中授权或用键盘输入。") }
            let microphone = await AVAudioApplication.requestRecordPermission()
            guard token == id else { return }
            guard microphone else { return cancel("未获麦克风权限，请在系统设置中授权或用键盘输入。") }
            // The permission dialog can dismiss a moment before iOS marks
            // the scene active. Never start recording while in background.
            for _ in 0..<10 where token == id && UIApplication.shared.applicationState == .inactive {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard token == id else { return }
            guard UIApplication.shared.applicationState == .active,
                  recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                return cancel("本机语音识别暂不可用，请稍后重试或用键盘输入。")
            }
            do {
                try listen(recognizer, id: id, update: update)
            } catch {
                cancel("无法启动麦克风，请检查音频设备或用键盘输入。")
            }
        }
    }

    private func listen(_ recognizer: SFSpeechRecognizer, id: UUID, update: @escaping (String) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            return cancel("当前没有可用的麦克风。")
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = ["记笔记", "添加待办", "搜索", "在地图搜索", "提醒我", "计时"]
        self.request = request
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.token == id else { return }
                if !text.isEmpty { update(text) }
                if final || failed {
                    self.cancel(text.isEmpty ? "未识别到完整语音，请核对已有内容或重试。" : nil)
                }
            }
        }
        engine.prepare()
        try engine.start()
        phase = .listening
        feedback = "正在本机听写普通话，最多 30 秒。结束后请核对文字。"
        timer = Task {
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled && token == id { finish() }
        }
    }

    func finish() {
        guard phase == .listening, let id = token else { return cancel() }
        stopMicrophone()
        phase = .finishing
        feedback = "正在完成听写…"
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled && token == id { cancel() }
        }
    }

    func cancel(_ message: String? = nil) {
        token = nil
        timer?.cancel()
        timer = nil
        stopMicrophone()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        phase = .idle
        feedback = message
    }

    private func stopMicrophone() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        request?.endAudio()
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
