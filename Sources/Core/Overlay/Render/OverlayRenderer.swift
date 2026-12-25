import Metal
import QuartzCore
import Synchronization
import os

/// One Metal device, one queue and the two pipelines (orb, edge light), compiled once from `OverlayShaders.source`.
/// It draws into `CAMetalLayer`s on the main thread, from the frame clock (docs/research/edge-look.md §2.2).
final class OverlayRenderer {
  /// What `compile` builds off the main thread.
  nonisolated struct Pipelines: @unchecked Sendable {
    // @unchecked Sendable: Metal's device, queue and pipeline states are thread-safe objects (Apple's Metal
    // documentation: "MTLDevice … and MTLRenderPipelineState objects are thread-safe"), and these are only handed
    // from the compiling task to the main thread once, then never mutated.
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let orb: any MTLRenderPipelineState
    let edge: any MTLRenderPipelineState
  }

  nonisolated enum Failure: Error {
    case noDevice
    case noQueue
    case missingFunction(String)
  }

  nonisolated static let pixelFormat = MTLPixelFormat.bgra8Unorm
  private static let log = Logger(subsystem: "app.sosia", category: "overlay")

  let device: any MTLDevice
  private let queue: any MTLCommandQueue
  private let orbPipeline: any MTLRenderPipelineState
  private let edgePipeline: any MTLRenderPipelineState

  init(_ pipelines: Pipelines) {
    device = pipelines.device
    queue = pipelines.queue
    orbPipeline = pipelines.orb
    edgePipeline = pipelines.edge
  }

  /// Compiles the shaders and builds both pipelines: about 65 ms, so call it off the main thread at launch.
  nonisolated static func compile() throws -> Pipelines {
    guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noDevice }
    guard let queue = device.makeCommandQueue() else { throw Failure.noQueue }
    let library = try device.makeLibrary(source: OverlayShaders.source, options: nil)
    func function(_ name: String) throws -> any MTLFunction {
      guard let function = library.makeFunction(name: name) else { throw Failure.missingFunction(name) }
      return function
    }
    func pipeline(_ fragment: String) throws -> any MTLRenderPipelineState {
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = try function(OverlayShaders.vertex)
      descriptor.fragmentFunction = try function(fragment)
      let attachment = descriptor.colorAttachments[0]
      attachment?.pixelFormat = pixelFormat
      // The shaders output premultiplied colour.
      attachment?.isBlendingEnabled = true
      attachment?.sourceRGBBlendFactor = .one
      attachment?.sourceAlphaBlendFactor = .one
      attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
      attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      return try device.makeRenderPipelineState(descriptor: descriptor)
    }
    return Pipelines(
      device: device, queue: queue, orb: try pipeline(OverlayShaders.orb), edge: try pipeline(OverlayShaders.edge))
  }

  /// A layer this renderer can draw into: transparent, sRGB (the shaders work in gamma space, as WebGL did), with
  /// three drawables.
  func configure(_ layer: CAMetalLayer) {
    layer.device = device
    layer.pixelFormat = Self.pixelFormat
    layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    layer.isOpaque = false
    layer.framebufferOnly = true
    layer.maximumDrawableCount = 3
  }

  /// Drawables handed out and not yet presented, per layer. `nextDrawable` blocks the main thread (for up to a
  /// second) when none is free, which would hold up Stop (SPEC §11). With at most two in flight per layer and one
  /// on screen, one of the three is always free, and a frame the compositor hasn't taken is skipped instead.
  private let inFlight = InFlight()

  private nonisolated final class InFlight: Sendable {
    private let counts = Mutex<[ObjectIdentifier: Int]>([:])

    func take(_ layer: ObjectIdentifier) -> Bool {
      counts.withLock { counts in
        guard counts[layer, default: 0] < 2 else { return false }
        counts[layer, default: 0] += 1
        return true
      }
    }

    func give(_ layer: ObjectIdentifier) {
      counts.withLock { $0[layer] = max(0, $0[layer, default: 0] - 1) }
    }
  }

  /// What one layer shows: the orb or the edge light, with its uniforms.
  enum Shader {
    case orb(OrbUniforms)
    case edge(EdgeUniforms)
  }

  /// One layer to draw, and what goes in it.
  struct Item {
    let layer: CAMetalLayer
    let shader: Shader
  }

  /// Draws one frame: each layer with its shader, in one command buffer. A layer with no drawable free is skipped.
  func draw(_ items: [Item]) {
    guard !items.isEmpty, let command = queue.makeCommandBuffer() else { return }
    for item in items {
      let layer = item.layer
      let key = ObjectIdentifier(layer)
      guard layer.drawableSize.width >= 1, layer.drawableSize.height >= 1, inFlight.take(key) else { continue }
      guard let drawable = layer.nextDrawable() else {
        inFlight.give(key)
        continue
      }
      // Called once the drawable is shown, or dropped unshown.
      drawable.addPresentedHandler { [inFlight] _ in inFlight.give(key) }
      guard let encoder = command.makeRenderCommandEncoder(descriptor: Self.pass(drawable.texture)) else { continue }
      encode(item.shader, into: encoder)
      encoder.endEncoding()
      command.present(drawable)
    }
    command.commit()
  }

  private func encode(_ shader: Shader, into encoder: any MTLRenderCommandEncoder) {
    switch shader {
    case .orb(var uniforms):
      encoder.setRenderPipelineState(orbPipeline)
      encoder.setFragmentBytes(&uniforms, length: MemoryLayout<OrbUniforms>.stride, index: 0)
    case .edge(var uniforms):
      encoder.setRenderPipelineState(edgePipeline)
      encoder.setFragmentBytes(&uniforms, length: MemoryLayout<EdgeUniforms>.stride, index: 0)
    }
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  }

  private static func pass(_ texture: any MTLTexture) -> MTLRenderPassDescriptor {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    return pass
  }

  // MARK: - Offscreen, for tests and checks

  /// Renders one frame into a `width` × `height` texture and returns its BGRA bytes, rows top first.
  func renderOffscreen(_ shader: Shader, width: Int, height: Int) -> [UInt8]? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: descriptor), let command = queue.makeCommandBuffer(),
      let encoder = command.makeRenderCommandEncoder(descriptor: Self.pass(texture))
    else { return nil }
    encode(shader, into: encoder)
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard let base = buffer.baseAddress else { return }
      texture.getBytes(
        base, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    }
    return bytes
  }

  /// Compiles on a background task and hands the renderer over on the main actor; nil (and logged) if Metal is
  /// unavailable, in which case the overlay draws without the orb and the edge light.
  static func load() async -> OverlayRenderer? {
    do {
      let pipelines = try await Task.detached(priority: .userInitiated) { try compile() }.value
      return OverlayRenderer(pipelines)
    } catch {
      log.error("overlay shaders didn't build: \(String(describing: error), privacy: .public)")
      return nil
    }
  }
}
