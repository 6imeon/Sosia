import ApplicationServices
import CoreGraphics
import Testing

@testable import AXKit

struct GeometryTests {
  /// The 14-inch built-in display, the primary.
  let laptop = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
  /// A 2,560 × 1,440-point display to the left of and above the primary.
  let leftAbove = DisplayInfo(number: 2, id: 2, frame: CGRect(x: -2560, y: -1440, width: 2560, height: 1440))

  @Test func aSmallDisplayIsPlainScreenPoints() {
    #expect(laptop.scale == 1)
    #expect(laptop.modelSize == CGSize(width: 1512, height: 982))
    let point = CGPoint(x: 402, y: 46)
    #expect(Geometry.toModel(point, on: laptop) == point)
    #expect(Geometry.toQuartz(point, on: laptop) == point)
  }

  @Test func aWideDisplayIsScaledToTheModelsLongEdge() {
    #expect(abs(leftAbove.scale - 1568.0 / 2560.0) < 1e-9)
    #expect(leftAbove.modelSize == CGSize(width: 1568, height: 882))
  }

  @Test func modelSpaceIsRelativeToTheDisplaysTopLeft() {
    // The display's top-left corner is model (0, 0), even at negative global coordinates.
    #expect(Geometry.toModel(CGPoint(x: -2560, y: -1440), on: leftAbove) == .zero)
    let centre = Geometry.toModel(CGPoint(x: -1280, y: -720), on: leftAbove)
    #expect(abs(centre.x - 784) < 1e-9)
    #expect(abs(centre.y - 441) < 1e-9)
  }

  @Test func modelAndQuartzRoundTrip() {
    let rect = CGRect(x: -2000.5, y: -300.25, width: 120, height: 40)
    let back = Geometry.toQuartz(Geometry.toModel(rect, on: leftAbove), on: leftAbove)
    #expect(abs(back.minX - rect.minX) < 1e-9)
    #expect(abs(back.minY - rect.minY) < 1e-9)
    #expect(abs(back.width - rect.width) < 1e-9)
    #expect(abs(back.height - rect.height) < 1e-9)
  }

  @Test func cocoaAndQuartzFlipAroundThePrimarysHeight() {
    // A 100 × 20 rect 10 points above the bottom of a 982-point primary.
    let cocoa = CGRect(x: 50, y: 10, width: 100, height: 20)
    let quartz = Geometry.flip(cocoa, primaryHeight: 982)
    #expect(quartz == CGRect(x: 50, y: 952, width: 100, height: 20))
    #expect(Geometry.flip(quartz, primaryHeight: 982) == cocoa)
    // A display above the primary has negative Quartz y and Cocoa y above the primary's height.
    let above = Geometry.flip(CGRect(x: -2560, y: 982, width: 2560, height: 1440), primaryHeight: 982)
    #expect(above == leftAbove.frame)
    #expect(Geometry.flip(CGPoint(x: 5, y: 0), primaryHeight: 982) == CGPoint(x: 5, y: 982))
  }

  @Test func theDisplayHoldingMostOfAWindowWins() {
    let displays = [laptop, leftAbove]
    let straddling = CGRect(x: -100, y: 100, width: 400, height: 300)
    #expect(Geometry.display(for: straddling, in: displays)?.number == 1)
    let mostlyLeft = CGRect(x: -350, y: -200, width: 400, height: 300)
    #expect(Geometry.display(for: mostlyLeft, in: displays)?.number == 2)
    let offScreen = CGRect(x: 5000, y: 5000, width: 10, height: 10)
    #expect(Geometry.display(for: offScreen, in: displays)?.number == 1)
    #expect(Geometry.display(containing: CGPoint(x: -1, y: -1), in: displays)?.number == 2)
    #expect(Geometry.display(number: 2, in: displays) == leftAbove)
  }

  @Test func elementIDsParse() {
    #expect(ElementID(parsing: "e12") == ElementID(12))
    #expect(ElementID(parsing: "e0") == nil)
    #expect(ElementID(parsing: "12") == nil)
    #expect(ElementID(parsing: "e1x") == nil)
    #expect(ElementID(parsing: "e99999999999") == nil)
    #expect(ElementID(7).description == "e7")
  }

  @Test func axErrorsMapToToolWords() {
    #expect(AXFailure(.invalidUIElement) == .staleID)
    #expect(AXFailure(.actionUnsupported) == .unsupported)
    #expect(AXFailure(.cannotComplete) == .busy)
    #expect(AXFailure(.apiDisabled) == .notTrusted)
    #expect(AXFailure(.illegalArgument) == .failed(AXError.illegalArgument.rawValue))
  }
}
