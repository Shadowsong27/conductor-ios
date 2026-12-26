import Foundation
import AVFoundation
import Speech
import ConductorCore

@MainActor
final class SpeechDictation: ObservableObject {
    @Published private(set) var isDictating = false
    @Published private(set) var unavailableReason: String?
    @Published private(set) var text = ""

    var onTextChange: (@MainActor (String) -> Void)?

    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var merge = DictationText()
    private var generation = 0
    private var hasInstalledTap = false

    func start(base: String) {
        guard !isDictating else {
            return
        }
        unavailableReason = nil
        let currentGeneration = nextGeneration()
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            requestMicrophone(base: base, generation: currentGeneration)
        case .notDetermined:
            let callback = Self.makeSpeechAuthorizationCallback(
                owner: self,
                base: base,
                generation: currentGeneration
            )
            SFSpeechRecognizer.requestAuthorization(callback)
        case .denied, .restricted:
            unavailableReason = Self.speechDeniedMessage
        @unknown default:
            unavailableReason = "Speech recognition is not available."
        }
    }

    func stop() {
        generation &+= 1
        teardown()
    }

    private func nextGeneration() -> Int {
        generation &+= 1
        return generation
    }

    private func requestMicrophone(base: String, generation: Int) {
        let callback = Self.makeRecordPermissionCallback(
            owner: self,
            base: base,
            generation: generation
        )
        AVAudioApplication.requestRecordPermission(completionHandler: callback)
    }

    private func handleSpeechAuthorization(
        _ status: SFSpeechRecognizerAuthorizationStatus,
        base: String,
        generation: Int
    ) {
        guard generation == self.generation, !isDictating else {
            return
        }
        switch status {
        case .authorized:
            requestMicrophone(base: base, generation: generation)
        case .denied, .restricted:
            unavailableReason = Self.speechDeniedMessage
        default:
            unavailableReason = "Speech recognition is not available."
        }
    }

    private func handleRecordPermission(_ granted: Bool, base: String, generation: Int) {
        guard generation == self.generation, !isDictating else {
            return
        }
        guard granted else {
            unavailableReason = "Microphone access is not allowed. Enable it in Settings to use dictation."
            return
        }
        beginRecognition(base: base, generation: generation)
    }

    private func beginRecognition(base: String, generation: Int) {
        guard generation == self.generation else {
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            unavailableReason = "Speech recognition is not available for this language."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            unavailableReason = "On-device speech recognition is not available for this language."
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            unavailableReason = "Could not start the microphone."
            return
        }

        merge = DictationText(base: base)
        text = merge.text
        onTextChange?(text)

        let resultHandler = Self.makeRecognitionResultHandler(
            owner: self,
            generation: generation
        )
        let newTask = recognizer.recognitionTask(with: request, resultHandler: resultHandler)
        self.recognizer = recognizer
        self.request = request
        self.task = newTask

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            teardown()
            unavailableReason = "Could not start the microphone."
            return
        }
        if hasInstalledTap {
            inputNode.removeTap(onBus: 0)
            hasInstalledTap = false
        }
        inputNode.installTap(
            onBus: 0,
            bufferSize: 1024,
            format: format,
            block: Self.makeAudioTapBlock(request: request)
        )
        hasInstalledTap = true
        audioEngine.prepare()
        isDictating = true
        do {
            try audioEngine.start()
        } catch {
            teardown()
            unavailableReason = "Could not start the microphone."
        }
    }

    private func handleRecognitionResult(
        transcript: String?,
        endsSegment: Bool,
        isFinal: Bool,
        errorMessage: String?,
        generation: Int
    ) {
        guard generation == self.generation, isDictating else {
            return
        }
        if let transcript {
            merge.update(transcript: transcript, endsSegment: endsSegment)
            text = merge.text
            onTextChange?(text)
        }
        if let errorMessage {
            unavailableReason = "Dictation stopped: \(errorMessage)"
            stop()
            return
        }
        if isFinal {
            stop()
        }
    }

    private func teardown() {
        if hasInstalledTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasInstalledTap = false
        }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
        isDictating = false
    }

    private static let speechDeniedMessage =
        "Speech recognition is not allowed. Enable it in Settings to use dictation."

    nonisolated private static func makeAudioTapBlock(
        request: SFSpeechAudioBufferRecognitionRequest
    ) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func makeSpeechAuthorizationCallback(
        owner: SpeechDictation,
        base: String,
        generation: Int
    ) -> (SFSpeechRecognizerAuthorizationStatus) -> Void {
        return { status in
            Task { @MainActor in
                owner.handleSpeechAuthorization(
                    status,
                    base: base,
                    generation: generation
                )
            }
        }
    }

    nonisolated private static func makeRecordPermissionCallback(
        owner: SpeechDictation,
        base: String,
        generation: Int
    ) -> (Bool) -> Void {
        return { granted in
            Task { @MainActor in
                owner.handleRecordPermission(
                    granted,
                    base: base,
                    generation: generation
                )
            }
        }
    }

    nonisolated private static func makeRecognitionResultHandler(
        owner: SpeechDictation,
        generation: Int
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            let transcript = result?.bestTranscription.formattedString
            let endsSegment = result?.speechRecognitionMetadata != nil
            let isFinal = result?.isFinal ?? false
            let errorMessage = error?.localizedDescription
            Task { @MainActor in
                owner.handleRecognitionResult(
                    transcript: transcript,
                    endsSegment: endsSegment,
                    isFinal: isFinal,
                    errorMessage: errorMessage,
                    generation: generation
                )
            }
        }
    }
}
