import AppKit
import CryptoKit
import Foundation
import Hands
import PDFKit

/// A deck as pages (plan 111): whatever program made it, Sosia shows them on its own slide screen, so it is always on the
/// slide it means to be, and can light a part of it. What moves in a deck doesn't.
nonisolated struct Slides: Sendable {
  struct Page: Sendable, Equatable {
    var text: String
    /// What the deck's author wrote for the one presenting.
    var notes: String
  }

  /// The pages, as a PDF.
  var file: URL
  var pages: [Page]

  static let kinds: Set = ["pdf", "key", "pptx", "ppt"]
  static let mostPages = 200

  struct Failure: Error { let words: String }

  static func isDeck(_ file: URL) -> Bool { kinds.contains(file.pathExtension.lowercased()) }

  /// Makes the pages in `folder`. A deck of Keynote's or PowerPoint's is opened in Keynote for it, and closed again unless
  /// the owner had it open.
  static func make(_ deck: URL, in folder: URL) async throws(Failure) -> Slides {
    let file = folder.appending(path: "slides.pdf")
    var notes: [String] = []
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
      if deck.pathExtension.lowercased() == "pdf" {
        try FileManager.default.copyItem(at: deck, to: file)
      } else {
        guard let keynote = keynote() else {
          throw Failure(words: "Keynote isn't on this Mac; ask them to save the deck as a PDF and give you that")
        }
        let said = try await Scripts.run(script(keynote, deck: deck, to: file)) { Task.isCancelled }
        notes = said.components(separatedBy: divider).dropLast().map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
      }
    } catch let error as Failure { throw error } catch let error as HandsError {
      throw Failure(words: "Keynote couldn't turn it into pages: \(error)")
    } catch { throw Failure(words: "the deck couldn't be read") }
    guard let document = PDFDocument(url: file), document.pageCount > 0, !document.isLocked else {
      throw Failure(words: "the deck couldn't be read")
    }
    guard document.pageCount <= mostPages else { throw Failure(words: "a deck has at most \(mostPages) slides") }
    let pages = (0..<document.pageCount).map { index in
      Page(
        text: (document.page(at: index)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
        // Counted differently, they would be said of the wrong slides.
        notes: notes.count == document.pageCount ? notes[index] : "")
    }
    return Slides(file: file, pages: pages)
  }

  private static let divider = "\u{241E}sosia\u{241E}"

  private static func keynote() -> String? {
    ["com.apple.Keynote", "com.apple.iWork.Keynote"].first {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
    }
  }

  static func quoted(_ text: String) -> String {
    "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
  }

  private static func script(_ app: String, deck: URL, to file: URL) -> String {
    """
    tell application id "\(app)"
    set openBefore to (count of documents)
    set d to open (POSIX file \(quoted(deck.path)))
    set said to ""
    repeat with s in slides of d
    if not (skipped of s) then set said to said & (presenter notes of s) & "\(divider)"
    end repeat
    export d to (POSIX file \(quoted(file.path))) as PDF with properties {skipped slides:false}
    if (count of documents) > openBefore then close d saving no
    return said
    end tell
    """
  }

  // MARK: Pictures

  /// A page as big as fits `size`, in pixels.
  static func picture(_ number: Int, of file: URL, fitting size: CGSize) -> CGImage? {
    guard let page = PDFDocument(url: file)?.page(at: number - 1) else { return nil }
    let box = page.bounds(for: .cropBox)
    let turned = page.rotation % 180 != 0
    let shape = turned ? CGSize(width: box.height, height: box.width) : box.size
    guard shape.width > 0, shape.height > 0 else { return nil }
    let share = min(size.width / shape.width, size.height / shape.height)
    let (width, height) = (Int(shape.width * share), Int(shape.height * share))
    guard width > 0, height > 0,
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.interpolationQuality = .high
    context.scaleBy(x: share, y: share)
    page.draw(with: .cropBox, to: context)
    return context.makeImage()
  }

  static func count(_ file: URL) -> Int? { PDFDocument(url: file)?.pageCount }

  static let sheetPages = 6

  /// Six slides on a sheet, numbered, for the model to see what is on them.
  func sheet(from first: Int) -> Data? {
    let cell = CGSize(width: 620, height: 380)
    let numbers = Array(first..<min(first + Self.sheetPages, pages.count + 1))
    guard !numbers.isEmpty,
      let context = CGContext(
        data: nil, width: Int(cell.width) * 2, height: Int(cell.height) * ((numbers.count + 1) / 2),
        bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 0.15, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (index, number) in numbers.enumerated() {
      let corner = CGPoint(
        x: CGFloat(index % 2) * cell.width, y: CGFloat(context.height) - CGFloat(index / 2 + 1) * cell.height)
      if let image = Self.picture(number, of: file, fitting: CGSize(width: cell.width - 20, height: cell.height - 40)) {
        context.draw(
          image,
          in: CGRect(x: corner.x + 10, y: corner.y + 8, width: CGFloat(image.width), height: CGFloat(image.height)))
      }
      NSAttributedString(
        string: "\(number)",
        attributes: [.font: NSFont.boldSystemFont(ofSize: 18), .foregroundColor: NSColor.white]
      ).draw(at: CGPoint(x: corner.x + 12, y: corner.y + cell.height - 27))
    }
    guard let image = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.75])
  }

  /// Of the pages themselves, so that a deck changed after the approval isn't the approved one.
  static func mark(_ file: URL) -> String {
    guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return "" }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
