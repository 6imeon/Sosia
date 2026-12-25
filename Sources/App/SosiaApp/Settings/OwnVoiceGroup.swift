import AVFoundation
import Overlay
import SwiftUI

/// Settings → Voice → Only my voice (plan 83).
struct OwnVoiceGroup: View {
  let voice: OwnVoice
  let look: WindowLook
  /// Stopped by a reading, which would hear it.
  let sample: VoiceSample

  var body: some View {
    SettingsGroup(
      look, title: "Only my voice",
      note:
        "Sosia ignores other people near your Mac, nearly always. A short “stop” still counts from anyone, and holding the "
        + "talk key hears everyone. It keeps numbers that describe your voice, on this Mac only, never the recording. "
        + "It’s a filter, not a lock: a recording of you, or somebody who sounds like you, may get through."
    ) {
      SettingsSwitch(
        "Only my voice", look,
        detail: voice.isOn && voice.readings.isEmpty ? "Works once Sosia knows your voice." : nil,
        isOn: Binding(get: { voice.isOn }, set: { voice.turn($0) }))
      if voice.isReading {
        reading
      } else if voice.isOn || !voice.readings.isEmpty {
        SettingsRow(
          voice.readings.isEmpty ? "Teach it your voice" : "Your voice", look, detail: voice.problem?.words ?? detail,
          isProblem: voice.problem != nil
        ) {
          HStack(spacing: 8) {
            Button(voice.readings.isEmpty ? "Start reading" : "Read again") {
              sample.stop()
              voice.read()
            }
            if !voice.readings.isEmpty { Button("Forget my voice", role: .destructive) { voice.forget() } }
          }
        }
      }
      if voice.isOn {
        SettingsRow(
          "Two people at once", look, detail: "Sosia can’t tell them apart. While it’s awake, macOS can help."
        ) {
          Button("Mic Mode") { AVCaptureDevice.showSystemUserInterface(.microphoneModes) }
        }
      }
    }
    .onDisappear { voice.cancel() }
  }

  private var detail: String {
    guard let last = voice.readings.last else { return "Read a few lines out loud, about 20 seconds." }
    let day = last.day.formatted(Notebook.day)
    return voice.wantsAnother
      ? "Read once, on \(day). Read it again today: a second day makes it surer." : "Last read on \(day)."
  }

  private var reading: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Read this out loud, as you’d normally talk").font(.system(size: 12)).foregroundStyle(look.ink2)
      Text(OwnVoice.passage).font(.system(size: 15)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 14) {
        ProgressView(value: voice.progress).tint(look.fill).accessibilityLabel("How much Sosia has heard")
        Button("Cancel") { voice.cancel() }
      }
    }
    .padding(15)
  }
}
