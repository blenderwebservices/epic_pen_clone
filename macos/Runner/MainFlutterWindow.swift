import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // Make window transparent and borderless
    self.isOpaque = false
    self.backgroundColor = .clear
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.hasShadow = false
    self.styleMask.insert(.fullSizeContentView)
    self.styleMask.remove(.titled) // Remove title bar completely for borderless look
    
    // Enable transparency for Flutter view controller
    flutterViewController.backgroundColor = .clear

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Setup MethodChannel for window manipulation
    let channel = FlutterMethodChannel(
      name: "com.epicpenclone.overlay/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    
    channel.setMethodCallHandler { [weak self] (call, result) in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "Window is nil", details: nil))
        return
      }
      
      switch call.method {
      case "setWindowRect":
        if let args = call.arguments as? [String: Any],
           let x = args["x"] as? Double,
           let y = args["y"] as? Double,
           let w = args["width"] as? Double,
           let h = args["height"] as? Double {
          self.setWindowFrame(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
          result(nil)
        } else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "Arguments missing", details: nil))
        }
        
      case "getScreenSize":
        if let mainScreen = NSScreen.screens.first {
          let size: [String: Double] = [
            "width": Double(mainScreen.frame.width),
            "height": Double(mainScreen.frame.height)
          ]
          result(size)
        } else {
          result(FlutterError(code: "UNAVAILABLE", message: "No screens available", details: nil))
        }
        
      case "setClickThrough":
        if let args = call.arguments as? [String: Any],
           let clickThrough = args["clickThrough"] as? Bool {
          self.ignoresMouseEvents = clickThrough
          result(nil)
        } else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "clickThrough argument is missing", details: nil))
        }
        
      case "setAlwaysOnTop":
        if let args = call.arguments as? [String: Any],
           let alwaysOnTop = args["alwaysOnTop"] as? Bool {
          self.level = alwaysOnTop ? .statusBar : .normal
          result(nil)
        } else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "alwaysOnTop argument is missing", details: nil))
        }
        
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
  
  private func setWindowFrame(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
    if let mainScreen = NSScreen.screens.first {
      let screenHeight = mainScreen.frame.height
      // Invert Y coordinate since macOS origin (0,0) is bottom-left, Flutter is top-left
      let bottomY = screenHeight - y - height
      let newFrame = NSRect(x: x, y: bottomY, width: width, height: height)
      self.setFrame(newFrame, display: true, animate: false)
    }
  }
  
  override var canBecomeKey: Bool {
    return true
  }
  
  override var canBecomeMain: Bool {
    return true
  }
}
