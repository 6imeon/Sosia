// Development only: what the speech models keep in memory, as they are and packed (plan 100). See main.swift.
import CryptoKit
import Foundation
import SpeechModels

enum MemoryBench {
  /// What Activity Monitor calls Memory, in MB, and its highest so far.
  static func footprint() -> (now: Int, most: Int) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return (Int(info.phys_footprint >> 20), Int(info.ledger_phys_footprint_peak >> 20))
  }

  static func run(models folder: URL, isPacked: Bool, clips: URL) throws {
    let clips = try load(folder: clips)
    let before = footprint().now
    let store = ModelStore(bundleFolder: try ModelStore.standard().bundleFolder, supportFolder: folder)
    let started = ContinuousClock.now
    let models = try SpeechModelSet.load(store: store, isPacked: isPacked)
    let took = ms(since: started)
    let warm = footprint()
    var times: [Double] = []
    var words = SHA256()
    for _ in 0..<3 {
      for clip in clips {
        let started = ContinuousClock.now
        let text = try clip.samples.withUnsafeBufferPointer { try models.transcribe($0) }
        times.append(ms(since: started))
        words.update(data: Data(text.utf8))
      }
    }
    times.sort()
    let print8 = words.finalize().prefix(4).map { String(format: "%02x", $0) }.joined()
    let after = footprint()
    print(
      "\(isPacked ? "packed" : "as is"): ready in \(Int(took)) ms; memory \(warm.now - before) MB ready, \(after.now - before) after \(times.count) clips, \(after.most) at most; a clip \(String(format: "%.1f", times[times.count / 2])) ms, \(String(format: "%.1f", times[times.count * 9 / 10])) at p90; words \(print8)"
    )
  }
}
