// Ported from Spark: backend/src/Spark.Speech/Audio/Fft.cs. Same algorithm, same twiddle table, same order of sums.
import Foundation

/// A complex FFT for any length whose prime factors are at most 7, by recursive mixed-radix Cooley–Tukey. Smart Turn's
/// Whisper features need 400 points (2⁴·5²), which vDSP refuses (research §2.4), and Parakeet's need 512. A plan holds
/// only its twiddle factors, so one is shared by every call.
struct Fft: Sendable {
  enum Failure: Error, Equatable {
    case badLength(Int)
  }

  let length: Int
  private let factors: [Int]
  private let cosines: [Double]
  private let sines: [Double]

  init(length: Int) throws(Failure) {
    guard length >= 1 else { throw .badLength(length) }
    var factors: [Int] = []
    var n = length
    var p = 2
    while n > 1 {
      if n % p == 0 {
        factors.append(p)
        n /= p
      } else {
        p += 1
      }
    }
    // Each level costs length × factor, so a large prime factor would make this a slow DFT.
    guard factors.allSatisfy({ $0 <= 7 }) else { throw .badLength(length) }
    self.length = length
    self.factors = factors
    var cosines = [Double](repeating: 0, count: length)
    var sines = [Double](repeating: 0, count: length)
    for k in 0..<length {
      let angle = -2 * Double.pi * Double(k) / Double(length)
      cosines[k] = cos(angle)
      sines[k] = sin(angle)
    }
    self.cosines = cosines
    self.sines = sines
  }

  /// The power spectrum |X[k]|² of a real frame, for k from 0 to length/2. `scratch` holds 3 × length.
  func power(
    _ frame: UnsafeBufferPointer<Double>, into power: UnsafeMutableBufferPointer<Double>,
    scratch: UnsafeMutableBufferPointer<Double>
  ) {
    let zeros = UnsafeMutableBufferPointer(rebasing: scratch[0..<length])
    let re = UnsafeMutableBufferPointer(rebasing: scratch[length..<(2 * length)])
    let im = UnsafeMutableBufferPointer(rebasing: scratch[(2 * length)..<(3 * length)])
    zeros.update(repeating: 0)
    forward(re: frame, im: UnsafeBufferPointer(zeros), outRe: re, outIm: im)
    for k in 0...(length / 2) { power[k] = re[k] * re[k] + im[k] * im[k] }
  }

  /// X[k] = Σ x[n]·e^(−2πikn/N), into `outRe` and `outIm`.
  func forward(
    re: UnsafeBufferPointer<Double>, im: UnsafeBufferPointer<Double>, outRe: UnsafeMutableBufferPointer<Double>,
    outIm: UnsafeMutableBufferPointer<Double>
  ) {
    precondition(re.count == length && im.count == length && outRe.count >= length && outIm.count >= length)
    cosines.withUnsafeBufferPointer { cosines in
      sines.withUnsafeBufferPointer { sines in
        transform(re, im, 0, 1, length, outRe, outIm, 0, 0, cosines, sines)
      }
    }
  }

  /// The arrays version of `forward`, for tests.
  func forward(re: [Double], im: [Double]) -> (re: [Double], im: [Double]) {
    var outRe = [Double](repeating: 0, count: length)
    var outIm = [Double](repeating: 0, count: length)
    re.withUnsafeBufferPointer { re in
      im.withUnsafeBufferPointer { im in
        outRe.withUnsafeMutableBufferPointer { outRe in
          outIm.withUnsafeMutableBufferPointer { outIm in forward(re: re, im: im, outRe: outRe, outIm: outIm) }
        }
      }
    }
    return (outRe, outIm)
  }

  private func transform(
    _ re: UnsafeBufferPointer<Double>, _ im: UnsafeBufferPointer<Double>, _ offset: Int, _ stride: Int, _ n: Int,
    _ outRe: UnsafeMutableBufferPointer<Double>, _ outIm: UnsafeMutableBufferPointer<Double>, _ outOffset: Int,
    _ level: Int, _ cosines: UnsafeBufferPointer<Double>, _ sines: UnsafeBufferPointer<Double>
  ) {
    if n == 1 {
      outRe[outOffset] = re[offset]
      outIm[outOffset] = im[offset]
      return
    }
    // Split into p interleaved sequences of length m, transform each, then combine them:
    // X[k + q·m] = Σ_r W_n^(r·(k + q·m)) · Y_r[k], where W_n^j is the table's entry j·(length/n).
    let p = factors[level]
    let m = n / p
    for r in 0..<p {
      transform(
        re, im, offset + r * stride, stride * p, m, outRe, outIm, outOffset + r * m, level + 1, cosines, sines)
    }
    let step = length / n
    withUnsafeTemporaryAllocation(of: Double.self, capacity: 2 * p) { y in
      for k in 0..<m {
        // The table's place goes up by the same amount each time, round and round: no division (plan 100).
        var t = 0
        for r in 0..<p {
          let i = outOffset + r * m + k
          y[r] = outRe[i] * cosines[t] - outIm[i] * sines[t]
          y[p + r] = outRe[i] * sines[t] + outIm[i] * cosines[t]
          t += k * step
          if t >= length { t -= length }
        }
        for q in 0..<p {
          var sumRe = 0.0
          var sumIm = 0.0
          var t = 0
          for r in 0..<p {
            sumRe += y[r] * cosines[t] - y[p + r] * sines[t]
            sumIm += y[r] * sines[t] + y[p + r] * cosines[t]
            t += q * m * step
            if t >= length { t -= length }
          }
          outRe[outOffset + q * m + k] = sumRe
          outIm[outOffset + q * m + k] = sumIm
        }
      }
    }
  }
}
