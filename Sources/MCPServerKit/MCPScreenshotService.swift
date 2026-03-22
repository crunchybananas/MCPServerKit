//
//  MCPScreenshotService.swift
//  MCPServerKit
//
//  Built-in screenshot capability for MCP servers.
//  Captures the host app's own window without Screen Recording permission.
//

import Foundation

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

/// Captures the host app's window using CGWindowListCreateImage via dlsym.
/// No Screen Recording permission needed for own-process windows.
@MainActor
public final class MCPScreenshotService {
  /// Cached window ID — set this from your render loop if main thread may be busy.
  public static var cachedWindowID: CGWindowID?

  public init() {}

  /// Capture the app's window as PNG data.
  /// - Parameter windowTitle: Optional title hint to select a specific window.
  ///   Use "smallest" for the smallest window, "other" for a non-primary window.
  /// - Returns: PNG image data
  public func capture(windowTitle: String? = nil) -> Data? {
    let windowID = resolveWindowID(titleHint: windowTitle)
    guard let windowID else { return nil }
    guard let cgImage = cgWindowListCapture(windowID: windowID) else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])
  }

  private func resolveWindowID(titleHint: String?) -> CGWindowID? {
    // Use cached ID if available and no specific title requested
    if titleHint == nil, let cached = Self.cachedWindowID {
      return cached
    }

    let windows = NSApplication.shared.windows.filter {
      $0.isVisible && $0.frame.width > 50 && $0.frame.height > 50
    }
    guard !windows.isEmpty else { return nil }

    let target: NSWindow?
    if let hint = titleHint?.lowercased(), !hint.isEmpty {
      if hint == "smallest" {
        target = windows.filter { $0.frame.width > 200 && $0.frame.height > 200 }
          .min(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) })
      } else if hint == "other" {
        let sorted = windows.filter { $0.frame.width > 200 && $0.frame.height > 200 }
          .sorted { ($0.frame.width * $0.frame.height) > ($1.frame.width * $1.frame.height) }
        target = sorted.count >= 2 ? sorted[1] : sorted.first
      } else {
        target = windows.first { $0.title.lowercased().contains(hint) }
      }
    } else {
      target = windows.max(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) })
    }

    guard let window = target else { return nil }
    return CGWindowID(window.windowNumber)
  }
}

/// CGWindowListCreateImage via dlsym — works for own-process windows without
/// Screen Recording permission on macOS.
private func cgWindowListCapture(windowID: CGWindowID) -> CGImage? {
  typealias CGWLCreateImage = @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> CGImage?
  guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
        let sym = dlsym(handle, "CGWindowListCreateImage") else {
    return nil
  }
  let fn = unsafeBitCast(sym, to: CGWLCreateImage.self)
  // kCGWindowListOptionIncludingWindow = 1 << 3 = 8
  // kCGWindowImageBoundsIgnoreFraming = 1, kCGWindowImageBestResolution = 8 → 9
  return fn(.null, 8, windowID, 9)
}

#elseif canImport(UIKit)
import UIKit

/// Captures the host app's key window on iOS using UIGraphicsImageRenderer.
/// No special permissions needed.
@MainActor
public final class MCPScreenshotService {
  public init() {}

  /// Capture the app's key window as PNG data.
  /// - Parameter windowTitle: Ignored on iOS (single window).
  /// - Returns: PNG image data
  public func capture(windowTitle: String? = nil) -> Data? {
    guard let scene = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive }),
      let window = scene.keyWindow else {
      return nil
    }
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
    let image = renderer.image { ctx in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
    return image.pngData()
  }
}
#endif
