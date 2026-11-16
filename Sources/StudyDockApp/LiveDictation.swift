import AVFoundation
import Speech
import SwiftUI
import StudyDockCore

/// Receives microphone buffers on the audio thread and hands them to the recognizer and the recording file.
private final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var file: AVAudioFile?
    func set(request: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); self.request = request; lock.unlock() }
    func set(file: AVAudioFile?) { lock.lock(); self.file = file; lock.unlock() }
    func write(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
        try? file?.write(from: buffer)
    }
    func close() { lock.lock(); request = nil; file = nil; lock.unlock() }
}

/// Live dictation: words appear while you talk, there is no time limit, and class names are given to the
/// recognizer as vocabulary. On macOS 26 and later the finished recording gets a second, more accurate pass.
@MainActor
final class LiveDictation: ObservableObject {
    enum Phase: Equatable { case idle, preparing, listening, finishing, polishing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var committed = ""
    @Published private(set) var partial = ""
    @Published private(set) var level: Double = 0
    @Published private(set) var startedAt: Date?
    @Published var error: String?
    /// Set once each time a recording ends with usable text.
    @Published private(set) var finished: String?

    var isBusy: Bool { phase != .idle }
    var liveText: String { [committed, partial].filter { !$0.isEmpty }.joined(separator: " ") }

    private let engine = AVAudioEngine()
    private let sink = AudioSink()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var session = 0
    private var taskRun = 0
    private var emptyRestarts = 0
    private var recordingURL: URL?
    private var onDevice = true
    private var tapInstalled = false

    private var vocabulary: [String] {
        SchoolSchedule.subjects + CaptureParser.commonSubjects
            + ["homework", "quiz", "test", "midterm", "final exam", "project", "presentation", "worksheet", "essay", "lab report", "chapter", "due tomorrow", "due Friday"]
    }

    func start() async {
        guard phase == .idle else { return }
        error = nil; finished = nil; committed = ""; partial = ""; emptyRestarts = 0
        phase = .preparing
        session += 1
        let current = session
        do {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw StudyError.message("StudyDock can’t use the microphone. Turn it on in System Settings → Privacy & Security → Microphone.")
            }
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard permission == .authorized else {
                throw StudyError.message("Speech recognition is off for StudyDock. Turn it on in System Settings → Privacy & Security → Speech Recognition.")
            }
            guard current == session, phase == .preparing else { return }
            guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
                throw StudyError.message("Speech recognition isn’t available right now. Try again in a moment.")
            }
            let allowOnline = UserDefaults.standard.bool(forKey: "allowOnlineDictation")
            guard recognizer.supportsOnDeviceRecognition || allowOnline else {
                throw StudyError.message("On-device dictation isn’t set up for your language yet. Turn on Dictation in System Settings → Keyboard so macOS downloads it, or allow online recognition in Settings → Voice & AI.")
            }
            onDevice = recognizer.supportsOnDeviceRecognition
            self.recognizer = recognizer

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw StudyError.message("No microphone was found. Connect one, or choose an input in System Settings → Sound.")
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("studydock-\(UUID().uuidString).caf")
            sink.set(file: try? AVAudioFile(forWriting: url, settings: format.settings))
            recordingURL = url
            let sink = self.sink
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                sink.write(buffer)
                let value = LiveDictation.loudness(buffer)
                Task { @MainActor [weak self] in self?.level = value }
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()
            beginTask()
            startedAt = Date()
            phase = .listening
        } catch {
            guard current == session else { return }
            reset()
            self.error = error.localizedDescription
        }
    }

    /// Stops listening and delivers the transcript through `finished`.
    func finish() {
        guard phase == .listening else { return }
        phase = .finishing
        stopAudio()
        request?.endAudio()
        let run = taskRun
        Task {
            // The recognizer normally sends a final result right away. Don't wait on it forever.
            try? await Task.sleep(for: .seconds(2.5))
            if phase == .finishing, run == taskRun { commitPartial(); complete() }
        }
    }

    func cancel() {
        session += 1
        reset()
        error = nil
    }

    private func beginTask() {
        guard let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = onDevice
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = vocabulary
        self.request = request
        sink.set(request: request)
        taskRun += 1
        let run = taskRun
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in self?.handle(run: run, text: text, isFinal: isFinal, failed: failed) }
        }
    }

    private func handle(run: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard run == taskRun, phase == .listening || phase == .finishing else { return }
        if let text { partial = text }
        guard isFinal || failed else { return }
        let heardSomething = !partial.isEmpty
        commitPartial()
        if phase == .finishing { complete(); return }
        emptyRestarts = heardSomething ? 0 : emptyRestarts + 1
        // A long silence ends the recording with whatever was heard.
        if emptyRestarts >= 4 { finish(); return }
        // Otherwise keep listening: this is what removes the old one-minute limit.
        beginTask()
    }

    private func commitPartial() {
        committed = [committed, partial].filter { !$0.isEmpty }.joined(separator: " ")
        partial = ""
    }

    private func complete() {
        taskRun += 1
        task?.cancel(); task = nil; request = nil
        sink.close()
        let heard = committed
        let url = recordingURL
        recordingURL = nil
        let polish = UserDefaults.standard.object(forKey: "polishDictation") as? Bool ?? true
        if #available(macOS 26, *), polish, let url, SpeechTranscriber.isAvailable, !heard.isEmpty {
            phase = .polishing
            let current = session
            Task {
                let better = try? await Self.modernTranscript(url)
                try? FileManager.default.removeItem(at: url)
                guard current == session, phase == .polishing else { return }
                deliver(better?.isEmpty == false ? better ?? heard : heard)
            }
            Task {
                // If the second pass stalls (for example while a language model downloads), use the live text.
                try? await Task.sleep(for: .seconds(20))
                if current == session, phase == .polishing { deliver(heard) }
            }
        } else {
            if let url { try? FileManager.default.removeItem(at: url) }
            deliver(heard)
        }
    }

    private func deliver(_ text: String) {
        phase = .idle; startedAt = nil; level = 0; partial = ""
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { committed = ""; error = "I didn’t catch any speech. Check your microphone and try again." }
        else { committed = clean; finished = clean }
    }

    private func reset() {
        taskRun += 1
        task?.cancel(); task = nil; request = nil
        stopAudio()
        sink.close()
        if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
        recordingURL = nil
        phase = .idle; startedAt = nil; level = 0; committed = ""; partial = ""
    }

    private func stopAudio() {
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        if engine.isRunning { engine.stop() }
    }

    nonisolated private static func loudness(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += data[index] * data[index] }
        let decibels = 10 * log10(max(sum / Float(buffer.frameLength), 1e-10))
        return Double(max(0, min(1, (decibels + 50) / 45)))
    }

    @available(macOS 26, *)
    private static func modernTranscript(_ url: URL) async throws -> String {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw StudyError.message("This language is unavailable for on-device transcription.")
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installation.downloadAndInstall()
        }
        try Task.checkCancellation()
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        // The transcription preset produces finalized ranges in audio order.
        async let transcript: String = {
            var text: [String] = []
            for try await result in transcriber.results {
                let phrase = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !phrase.isEmpty { text.append(phrase) }
            }
            return text.joined(separator: " ")
        }()

        do {
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            return try await transcript
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

/// The microphone control used in the capture sheet.
struct DictationPanel: View {
    @ObservedObject var recorder: LiveDictation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                micButton
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.system(.headline, design: .rounded))
                    Text(detail).font(.caption).foregroundStyle(DockStyle.muted)
                }
                Spacer(minLength: 0)
                if recorder.phase == .listening {
                    meter
                    if let started = recorder.startedAt {
                        Text(started, style: .timer).monospacedDigit().font(.callout).foregroundStyle(DockStyle.muted).frame(minWidth: 44, alignment: .trailing)
                    }
                    Button("Cancel") { recorder.cancel() }.buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.muted)
                }
            }
            if recorder.isBusy && !recorder.liveText.isEmpty {
                (Text(recorder.committed.isEmpty ? "" : recorder.committed + " ") + Text(recorder.partial).foregroundColor(DockStyle.muted))
                    .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(DockStyle.paper, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Live transcript: \(recorder.liveText)")
            }
            if let error = recorder.error {
                Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(DockStyle.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(recorder.phase == .listening ? DockStyle.accent : DockStyle.line, lineWidth: recorder.phase == .listening ? 1.5 : 0.8))
    }

    private var headline: String {
        switch recorder.phase {
        case .idle: return recorder.finished == nil ? "Say it out loud" : "Add more by voice"
        case .preparing: return "Getting the microphone ready…"
        case .listening: return "Listening…"
        case .finishing: return "Finishing up…"
        case .polishing: return "Polishing the transcript…"
        }
    }
    private var detail: String {
        switch recorder.phase {
        case .idle: return "Example: “Math worksheet due tomorrow, and a bio quiz on Friday at nine.”"
        case .listening: return "Talk as long as you like. Press the button again when you’re done."
        default: return "This only takes a moment."
        }
    }

    private var micButton: some View {
        Button {
            if recorder.phase == .listening { recorder.finish() }
            else if recorder.phase == .idle { Task { await recorder.start() } }
        } label: {
            ZStack {
                Circle().fill(recorder.phase == .listening ? DockStyle.danger : DockStyle.accent).frame(width: 46, height: 46)
                if recorder.phase == .listening || recorder.phase == .idle {
                    Image(systemName: recorder.phase == .listening ? "stop.fill" : "mic.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(recorder.phase == .listening ? Color.white : DockStyle.onAccent)
                } else { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 23))
        .disabled(recorder.phase != .listening && recorder.phase != .idle)
        .keyboardShortcut("d", modifiers: [.command])
        .accessibilityLabel(recorder.phase == .listening ? "Stop dictation" : "Start dictation")
        .help(recorder.phase == .listening ? "Stop (⌘D)" : "Start dictating (⌘D)")
    }

    private var meter: some View {
        HStack(spacing: 3) {
            ForEach(0..<7, id: \.self) { index in
                Capsule().fill(DockStyle.accent)
                    .frame(width: 3, height: 4 + 18 * recorder.level * (1 - Double(abs(index - 3)) / 5))
            }
        }
        .frame(height: 24)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: recorder.level)
        .accessibilityHidden(true)
    }
}
