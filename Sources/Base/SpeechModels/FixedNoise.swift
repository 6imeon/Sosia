/// Noise that is the same every time, to run a model on before anything is said. From -0.5 to 0.5.
struct FixedNoise {
  private var seed: UInt64
  init(seed: UInt64) { self.seed = seed }

  mutating func next() -> Float {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Float(seed >> 40) / Float(1 << 24) - 0.5
  }
}
