import AVFoundation
import SwiftUI

@main
struct Literate: App {
    @NSApplicationDelegateAdaptor(Reader.self) private var reader

    var body: some Scene {
        MenuBarExtra {
            ReadingPanel(reader: reader)
        } label: {
            MenuIcon(reader: reader)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuIcon: View {
    @ObservedObject var reader: Reader

    var body: some View {
        Label("Literate — \(reader.state.title)", systemImage: reader.state.symbol)
            .help("Literate — \(reader.state.title)")
    }
}

struct ReadingPanel: View {
    @ObservedObject var reader: Reader
    @FocusState private var editing: Bool

    private func submit() {
        guard let lookup = Lookup(reader.spelling) else { return }
        reader.open(lookup)
        reader.spelling = ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Literate")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(reader.state == .listening ? Color.green : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(reader.state.title)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(reader.state.action, action: reader.toggleListening)
            }

            if reader.state == .reconnecting, let message = reader.retryMessage {
                Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if case .failed(let message, let needsPermission) = reader.state {
                Text(message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if needsPermission {
                    Link("Open Microphone Settings",
                         destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Require “define”", isOn: $reader.requireDefine)
                    .toggleStyle(.switch)
                Text(reader.requireDefine
                     ? "Say “define ephemeral” and pause."
                     : "Say a word like “ephemeral” and pause.")
                    .foregroundStyle(.secondary)
            }
            PlaybackControls(playback: reader.playback, word: reader.lastWord)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Type a word", text: $reader.spelling)
                        .focused($editing)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(submit)
                    Button("Look Up", action: submit)
                        .disabled(Lookup(reader.spelling) == nil)
                }
                if let word = reader.lastWord {
                    Button {
                        reader.spelling = word
                        editing = true
                    } label: {
                        Label("Edit “\(word)”", systemImage: "pencil")
                            .lineLimit(1)
                    }
                    .buttonStyle(.link)
                }
                if let error = reader.browserError {
                    Text(error).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Text("Merriam-Webster in Firefox")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(18)
        .frame(width: 366)
    }
}

private struct PlaybackControls: View {
    @ObservedObject var playback: Playback
    let word: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Ping on lookup", isOn: $playback.pingEnabled)
                .toggleStyle(.switch)
            HStack {
                Toggle("Read word and definition", isOn: $playback.enabled)
                    .toggleStyle(.switch)
                Spacer()
                if playback.active {
                    Button("Stop", action: playback.stop)
                } else if playback.enabled, let word, let lookup = Lookup(word) {
                    Button("Replay") { playback.play(lookup) }
                }
            }
            if playback.enabled {
                VoiceControls(playback: playback)
            }
            if playback.enabled, let notice = playback.notice {
                Text(notice).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct VoiceControls: View {
    @ObservedObject var playback: Playback

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Picker("Voice", selection: $playback.voiceID) {
                    Text("Automatic").tag("")
                    Divider()
                    ForEach(playback.localVoices) { voice in
                        Text(voice.title).tag(voice.id)
                    }
                }
                Button("Preview") { playback.preview() }
                    .disabled(playback.active)
            }
            HStack {
                if let voice = playback.comparing {
                    Text(voice.title)
                    Spacer()
                    Button("Use \(voice.name)") { playback.voiceID = voice.id }
                } else {
                    if playback.voiceID.isEmpty, let selected = playback.selectedVoice {
                        Text("Using \(selected.title)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Compare voices") { playback.preview(compare: true) }
                        .disabled(playback.active || playback.localVoices.count < 2)
                }
            }
            .controlSize(.small)
            if !playback.localVoices.contains(where: { $0.quality == .premium }) {
                Text("For a more natural voice, try Ava (Premium). Click ⓘ beside System voice in Read & Speak.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Link("Open Read & Speak settings",
                 destination: URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent")!)
                .font(.caption)
        }
        .onAppear { playback.refreshVoices() }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            playback.refreshVoices()
        }
    }
}
