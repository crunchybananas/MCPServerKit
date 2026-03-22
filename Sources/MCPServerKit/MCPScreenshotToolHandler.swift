//
//  MCPScreenshotToolHandler.swift
//  MCPServerKit
//
//  Built-in MCP tool handler for app.screenshot.
//  Automatically registered by MCPServer so every host app gets screenshots.
//

import Foundation
import MCPCore

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#endif

/// Built-in tool handler that provides `app.screenshot` to any MCP server.
/// Returns a base64-encoded PNG of the host app's window.
@MainActor
public final class MCPScreenshotToolHandler: MCPToolHandling {
  private let screenshotService = MCPScreenshotService()

  public let supportedTools: Set<String> = ["app.screenshot"]

  public init() {}

  public static let definition = MCPToolDefinition(
    name: "app.screenshot",
    description: "Capture a screenshot of the app's window. Returns base64-encoded PNG data.",
    inputSchema: [
      "type": "object",
      "properties": [
        "windowTitle": [
          "type": "string",
          "description": "Optional window title hint. Use 'smallest' for smallest window, 'other' for non-primary."
        ],
        "outputDir": [
          "type": "string",
          "description": "Optional directory path to save the PNG file. If provided, returns the file path instead of base64 data."
        ]
      ]
    ],
    category: .app,
    isMutating: false
  )

  public func handle(name: String, id: Any?, arguments: [String: Any]) async -> (Int, Data) {
    let windowTitle = optionalString("windowTitle", from: arguments)
    let outputDir = optionalString("outputDir", from: arguments)

    guard let pngData = screenshotService.capture(windowTitle: windowTitle) else {
      return (500, makeError(id: id, code: JSONRPCResponseBuilder.ErrorCode.internalError,
                             message: "Failed to capture screenshot — no visible window found"))
    }

    if let outputDir, !outputDir.isEmpty {
      do {
        let path = try saveToFile(pngData: pngData, outputDir: outputDir)
        let dimensions = Self.imageDimensions(from: pngData)
        return (200, JSONRPCResponseBuilder.makeToolResult(id: id, result: [
          "path": path,
          "width": dimensions.width,
          "height": dimensions.height
        ]))
      } catch {
        return (500, makeError(id: id, code: JSONRPCResponseBuilder.ErrorCode.internalError,
                               message: "Failed to save screenshot: \(error.localizedDescription)"))
      }
    }

    let base64 = pngData.base64EncodedString()
    return (200, JSONRPCResponseBuilder.makeToolResult(id: id, result: [
      "type": "image",
      "format": "png",
      "data": base64,
      "size": pngData.count
    ]))
  }

  private func saveToFile(pngData: Data, outputDir: String) throws -> String {
    let expandedPath = (outputDir as NSString).expandingTildeInPath
    let dirURL = URL(fileURLWithPath: expandedPath, isDirectory: true)
    try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
    let fileURL = dirURL.appendingPathComponent("\(timestamp)-screenshot.png")
    try pngData.write(to: fileURL, options: .atomic)
    return fileURL.path
  }

  /// Extract width/height from PNG IHDR chunk (bytes 16-23).
  private static func imageDimensions(from pngData: Data) -> (width: Int, height: Int) {
    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    if let rep = NSBitmapImageRep(data: pngData) {
      return (rep.pixelsWide, rep.pixelsHigh)
    }
    #endif
    // Fallback: read IHDR directly from PNG bytes
    guard pngData.count >= 24 else { return (0, 0) }
    let w = Int(pngData[16]) << 24 | Int(pngData[17]) << 16 | Int(pngData[18]) << 8 | Int(pngData[19])
    let h = Int(pngData[20]) << 24 | Int(pngData[21]) << 16 | Int(pngData[22]) << 8 | Int(pngData[23])
    return (w, h)
  }
}
