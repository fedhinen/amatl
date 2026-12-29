import Cocoa
import FlutterMacOS
import PDFKit
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow, NSDraggingDestination {
  private var files: FlutterMethodChannel!

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    contentMinSize = NSSize(width: 980, height: 520)
    setContentSize(NSSize(width: 1180, height: 760))
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    files = FlutterMethodChannel(name: "amatl/files", binaryMessenger: flutterViewController.engine.binaryMessenger)
    files.setMethodCallHandler { call, result in
      switch call.method {
      case "paste":
        result(pastedPaths())
      case "pdf":
        let args = call.arguments as! [String: Any]
        DispatchQueue.global(qos: .userInitiated).async {
          let pages: Any
          do {
            pages = try renderPDF(
              args["path"] as! String, to: URL(fileURLWithPath: args["dir"] as! String),
              name: args["name"] as! String, width: CGFloat(args["width"] as! Int))
          } catch {
            pages = FlutterError(code: "pdf", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(pages) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    registerForDraggedTypes([.fileURL])

    super.awakeFromNib()
  }

  // AppKit puts the traffic lights back on every layout, so move them to (14, 14) after each one.
  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    guard !styleMask.contains(.fullScreen) else { return }
    let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(standardWindowButton)
    for (i, button) in buttons.enumerated() {
      guard let bar = button.superview else { continue }
      button.setFrameOrigin(NSPoint(x: 14 + CGFloat(i) * 23, y: bar.bounds.height - 14 - button.frame.height))
    }
  }

  // MARK: Files dropped from Finder

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    filePaths(sender.draggingPasteboard).isEmpty ? [] : .copy
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = filePaths(sender.draggingPasteboard)
    guard !paths.isEmpty, let view = contentView else { return false }
    let p = view.convert(sender.draggingLocation, from: nil)
    files.invokeMethod(
      "drop",
      arguments: ["paths": paths, "x": Double(p.x), "y": Double(view.isFlipped ? p.y : view.bounds.height - p.y)])
    return true
  }
}

/// The images and PDFs among the files of a pasteboard.
private func filePaths(_ board: NSPasteboard) -> [String] {
  let urls = board.readObjects(forClasses: [NSURL.self], options: [
    .urlReadingFileURLsOnly: true,
    .urlReadingContentsConformToTypes: [UTType.image.identifier, UTType.pdf.identifier],
  ])
  return (urls as? [URL] ?? []).map(\.path)
}

/// Files copied in Finder, or an image copied without text, saved to a temporary file.
private func pastedPaths() -> [String] {
  let board = NSPasteboard.general
  let paths = filePaths(board)
  if !paths.isEmpty || board.string(forType: .string) != nil { return paths }
  guard
    let png = board.data(forType: .png)
      ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
  else { return [] }
  let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
  return (try? png.write(to: file)) == nil ? [] : [file.path]
}

private struct PDFError: LocalizedError {
  let errorDescription: String?
}

/// Each page of a PDF as a JPEG in `dir`.
private func renderPDF(_ path: String, to dir: URL, name: String, width: CGFloat) throws -> [[String: Any]] {
  guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
    throw PDFError(errorDescription: "el PDF está dañado")
  }
  if doc.isLocked { throw PDFError(errorDescription: "está protegido con contraseña") }
  var made: [URL] = []
  do {
    return try (0..<doc.pageCount).map { i in
      try autoreleasepool {
        guard let page = doc.page(at: i) else { throw PDFError(errorDescription: "el PDF está dañado") }
        var size = page.bounds(for: .cropBox).size
        if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
        // Very long pages, narrower.
        let scale = min(width / size.width, width * 4 / size.height)
        let (w, h) = (max(1, Int(size.width * scale)), max(1, Int(size.height * scale)))
        let file = dir.appendingPathComponent("\(name)-\(i + 1).jpg")
        made.append(file)
        guard
          let context = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PDFError(errorDescription: "no hay memoria suficiente") }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        guard
          let image = context.makeImage(),
          let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PDFError(errorDescription: "no se pudo guardar") }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw PDFError(errorDescription: "no se pudo guardar") }
        return ["file": file.lastPathComponent, "ratio": Double(w) / Double(h)]
      }
    }
  } catch {
    for file in made { try? FileManager.default.removeItem(at: file) }
    throw error
  }
}
