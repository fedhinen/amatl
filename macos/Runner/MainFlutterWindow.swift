import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    contentMinSize = NSSize(width: 760, height: 520)
    setContentSize(NSSize(width: 1180, height: 760))
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)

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
}
