// Swift over ONNX Runtime's C API: the parts Spark's Microsoft.ML.OnnxRuntime calls use (Models/SpeechModels.cs).
import Foundation
import onnxruntime

/// A failure inside ONNX Runtime, with its own message (model and file names, never audio or words).
public struct OrtError: Error, CustomStringConvertible {
  public let description: String
}

/// The C API's function table, the process's one environment and the CPU memory description. Created once, kept for
/// the life of the process, as ONNX Runtime expects.
final class OrtRuntime: Sendable {
  let api: OrtApi
  // An environment and a memory description that never change after `init`. ONNX Runtime documents both as safe to
  // share between threads; Swift can't see that through `OpaquePointer`.
  nonisolated(unsafe) let environment: OpaquePointer
  nonisolated(unsafe) let memory: OpaquePointer

  static let shared: Result<OrtRuntime, OrtError> = Result { try OrtRuntime() }.mapError {
    $0 as? OrtError ?? OrtError(description: "\($0)")
  }

  static func get() throws(OrtError) -> OrtRuntime { try shared.get() }

  private init() throws(OrtError) {
    guard let table = OrtGetApiBase()?.pointee.GetApi?(UInt32(ORT_API_VERSION)) else {
      throw OrtError(description: "This ONNX Runtime doesn't offer API version \(ORT_API_VERSION).")
    }
    api = table.pointee
    var environment: OpaquePointer?
    try Self.check(api, api.CreateEnv?(ORT_LOGGING_LEVEL_WARNING, "sosia", &environment))
    var memory: OpaquePointer?
    try Self.check(api, api.CreateCpuMemoryInfo?(OrtArenaAllocator, OrtMemTypeDefault, &memory))
    guard let environment, let memory else { throw OrtError(description: "ONNX Runtime didn't start.") }
    self.environment = environment
    self.memory = memory
  }

  /// Such as "1.24.0".
  static var version: String { OrtGetApiBase()?.pointee.GetVersionString?().map { String(cString: $0) } ?? "unknown" }

  func check(_ status: OpaquePointer?) throws(OrtError) { try Self.check(api, status) }

  private static func check(_ api: OrtApi, _ status: OpaquePointer?) throws(OrtError) {
    guard let status else { return }
    let message = api.GetErrorMessage?(status).map { String(cString: $0) } ?? "unknown error"
    api.ReleaseStatus?(status)
    throw OrtError(description: message)
  }
}

/// A type a tensor can hold.
protocol OrtElement {
  static var onnxType: ONNXTensorElementDataType { get }
}

extension Float: OrtElement {
  static var onnxType: ONNXTensorElementDataType { ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT }
}

extension Int32: OrtElement {
  static var onnxType: ONNXTensorElementDataType { ONNX_TENSOR_ELEMENT_DATA_TYPE_INT32 }
}

extension Int64: OrtElement {
  static var onnxType: ONNXTensorElementDataType { ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 }
}

/// Something `run` can take as an input.
protocol OrtInput: AnyObject {
  var value: OpaquePointer { get }
}

/// An input tensor over memory it owns: write into `buffer`, then run. Made once and reused where the shape is fixed, so
/// a model call allocates nothing for it.
final class OrtTensor<Element: OrtElement>: OrtInput {
  let buffer: UnsafeMutableBufferPointer<Element>
  let value: OpaquePointer
  private let runtime: OrtRuntime

  /// A tensor of `shape` with every element `initial`. An empty shape is a scalar.
  convenience init(shape: [Int], filledWith initial: Element) throws(OrtError) {
    try self.init(shape: shape) { $0.initialize(repeating: initial) }
  }

  /// A tensor of `shape` holding a copy of `values`.
  convenience init(shape: [Int], copying values: UnsafeBufferPointer<Element>) throws(OrtError) {
    precondition(values.count == shape.reduce(1, *), "The values don't fill the tensor.")
    try self.init(shape: shape) { _ = $0.initialize(fromContentsOf: values) }
  }

  private init(shape: [Int], fill: (UnsafeMutableBufferPointer<Element>) -> Void) throws(OrtError) {
    let count = shape.reduce(1, *)
    precondition(count > 0, "A tensor needs at least one element.")
    let runtime = try OrtRuntime.get()
    let buffer = UnsafeMutableBufferPointer<Element>.allocate(capacity: count)
    fill(buffer)
    var value: OpaquePointer?
    let dimensions = shape.map { Int64($0) }
    do {
      try runtime.check(
        runtime.api.CreateTensorWithDataAsOrtValue?(
          runtime.memory, buffer.baseAddress, count * MemoryLayout<Element>.stride, dimensions, dimensions.count,
          Element.onnxType, &value))
    } catch {
      buffer.deallocate()
      throw error
    }
    guard let value else {
      buffer.deallocate()
      throw OrtError(description: "ONNX Runtime made no tensor.")
    }
    self.runtime = runtime
    self.buffer = buffer
    self.value = value
  }

  deinit {
    // The value only points at `buffer`, so it goes first.
    runtime.api.ReleaseValue?(value)
    buffer.deallocate()
  }
}

/// One output of a run, freed when dropped. Read it inside `withData` only: the memory belongs to ONNX Runtime.
final class OrtOutput {
  private let value: OpaquePointer
  private let runtime: OrtRuntime

  fileprivate init(_ value: OpaquePointer, runtime: OrtRuntime) {
    self.value = value
    self.runtime = runtime
  }

  deinit { runtime.api.ReleaseValue?(value) }

  func shape() throws(OrtError) -> [Int] { try describe().shape }

  /// The tensor's shape and element type.
  private func describe() throws(OrtError) -> (shape: [Int], type: ONNXTensorElementDataType) {
    var info: OpaquePointer?
    try runtime.check(runtime.api.GetTensorTypeAndShape?(value, &info))
    defer { runtime.api.ReleaseTensorTypeAndShapeInfo?(info) }
    var count = 0
    try runtime.check(runtime.api.GetDimensionsCount?(info, &count))
    var dimensions = [Int64](repeating: 0, count: count)
    try runtime.check(runtime.api.GetDimensions?(info, &dimensions, count))
    var type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
    try runtime.check(runtime.api.GetTensorElementType?(info, &type))
    return (dimensions.map { Int($0) }, type)
  }

  /// Reads the output as `Element`s. Throws if it holds another type, so a model that doesn't match its code fails
  /// with an error instead of being read as the wrong bytes.
  func withData<Element: OrtElement, Result>(
    _ type: Element.Type, _ body: (UnsafeBufferPointer<Element>) throws -> Result
  ) throws -> Result {
    let (shape, actual) = try describe()
    guard actual == Element.onnxType else {
      throw OrtError(
        description: "A model output holds element type \(actual.rawValue), not \(Element.onnxType.rawValue).")
    }
    let count = shape.reduce(1, *)
    var data: UnsafeMutableRawPointer?
    try runtime.check(runtime.api.GetTensorMutableData?(value, &data))
    guard let data else { throw OrtError(description: "ONNX Runtime returned no data.") }
    return try withExtendedLifetime(self) {
      try body(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Element.self), count: count))
    }
  }

  /// The output's first element; throws if it is empty.
  func first<Element: OrtElement>(_ type: Element.Type) throws -> Element {
    try withData(type) { values in
      guard let first = values.first else { throw OrtError(description: "A model output is empty.") }
      return first
    }
  }

  /// Copies the output into `tensor`; throws unless they hold the same number of elements.
  func copy<Element: OrtElement>(into tensor: OrtTensor<Element>) throws {
    try withData(Element.self) { values in
      guard values.count == tensor.buffer.count else {
        throw OrtError(
          description: "A model output has \(values.count) values where \(tensor.buffer.count) were expected.")
      }
      _ = tensor.buffer.update(fromContentsOf: values)
    }
  }
}

/// Input or output names as C strings, made once per model.
final class OrtNames {
  let pointers: [UnsafePointer<CChar>?]

  init(_ names: [String]) {
    pointers = names.map { UnsafePointer(strdup($0)) }
  }

  var count: Int { pointers.count }

  deinit { pointers.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
}

/// One model loaded on the CPU with every graph optimisation, one call at a time on its threads, as Spark sets it up
/// (`SpeechModels.Session`).
final class OrtSession {
  private let session: OpaquePointer
  private let runtime: OrtRuntime

  /// How a model is loaded (plan 100; Spark only has the first).
  enum Loading {
    case asIs
    /// As it is, and its packed copy is written to this file, the weights beside it.
    case saving(URL)
    /// A packed copy: its graph is optimised already, and its weights stay in their file.
    case packed
  }

  init(model: URL, threads: Int, as loading: Loading = .asIs) throws(OrtError) {
    guard FileManager.default.fileExists(atPath: model.path) else {
      throw OrtError(
        description: "The speech model \(model.lastPathComponent) is missing; scripts/fetch-models.sh fetches it.")
    }
    let runtime = try OrtRuntime.get()
    let api = runtime.api
    var options: OpaquePointer?
    try runtime.check(api.CreateSessionOptions?(&options))
    defer { api.ReleaseSessionOptions?(options) }
    try runtime.check(api.SetIntraOpNumThreads?(options, Int32(threads)))
    try runtime.check(api.SetInterOpNumThreads?(options, 1))
    try runtime.check(api.SetSessionExecutionMode?(options, ORT_SEQUENTIAL))
    switch loading {
    case .asIs: try runtime.check(api.SetSessionGraphOptimizationLevel?(options, ORT_ENABLE_ALL))
    case .packed: try runtime.check(api.SetSessionGraphOptimizationLevel?(options, ORT_DISABLE_ALL))
    case .saving(let file):
      try runtime.check(api.SetSessionGraphOptimizationLevel?(options, ORT_ENABLE_ALL))
      try runtime.check(api.SetOptimizedModelFilePath?(options, file.path))
      // From onnxruntime_session_options_config_keys.h, which the module leaves out.
      for (key, value) in [
        ("session.optimized_model_external_initializers_file_name", file.lastPathComponent + ".data"),
        ("session.optimized_model_external_initializers_min_size_in_bytes", "1024"),
        ("session.save_external_prepacked_constant_initializers", "1"),
      ] {
        try runtime.check(api.AddSessionConfigEntry?(options, key, value))
      }
    }
    var session: OpaquePointer?
    try runtime.check(api.CreateSession?(runtime.environment, model.path, options, &session))
    guard let session else { throw OrtError(description: "ONNX Runtime didn't load \(model.lastPathComponent).") }
    self.session = session
    self.runtime = runtime
  }

  deinit { runtime.api.ReleaseSession?(session) }

  func run(_ inputs: [any OrtInput], names: OrtNames, outputs: OrtNames) throws(OrtError) -> [OrtOutput] {
    precondition(inputs.count == names.count, "One name per input.")
    var values: [OpaquePointer?] = inputs.map(\.value)
    var results = [OpaquePointer?](repeating: nil, count: outputs.count)
    let status = withExtendedLifetime(inputs) {
      runtime.api.Run?(
        session, nil, names.pointers, &values, values.count, outputs.pointers, outputs.count, &results)
    }
    let kept = results.compactMap { $0.map { OrtOutput($0, runtime: runtime) } }
    try runtime.check(status)
    guard kept.count == outputs.count else { throw OrtError(description: "ONNX Runtime returned too few outputs.") }
    return kept
  }
}
