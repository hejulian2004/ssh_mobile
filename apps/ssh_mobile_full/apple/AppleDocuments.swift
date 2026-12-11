import Foundation

#if os(iOS)
import Flutter
import QuickLook
import UIKit
import UniformTypeIdentifiers
#elseif os(macOS)
import AppKit
import FlutterMacOS
import QuickLookUI
#endif

final class AppleDocuments: NSObject {
  private let storage = AppleDocumentStorage()
  private let io = DispatchQueue(label: "ssh-mobile.apple-documents")
  private var documents: [String: StagedAppleDocument] = [:]
  private var busy = false

#if os(iOS)
  private enum PickerRequest {
    case open(maximumBytes: Int64?, result: FlutterResult)
    case save(FlutterResult)
  }

  private var pickerRequest: PickerRequest?
  private var previewRequest: (item: DocumentPreviewItem, result: FlutterResult)?
#elseif os(macOS)
  private weak var window: NSWindow?
  private weak var previewWindow: NSWindow?
#endif

  private override init() {
    super.init()
    io.async { [storage] in try? storage.prepare() }
  }

#if os(iOS)
  static func register(messenger: FlutterBinaryMessenger) {
    AppleDocuments().attach(messenger: messenger)
  }
#elseif os(macOS)
  static func register(messenger: FlutterBinaryMessenger, window: NSWindow) {
    let documents = AppleDocuments()
    documents.window = window
    documents.attach(messenger: messenger)
  }
#endif

  private func attach(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "ssh_mobile/apple_documents", binaryMessenger: messenger)
      .setMethodCallHandler { [self] call, result in handle(call, result: result) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "isAvailable" {
      result(true)
      return
    }
    if call.method == "releaseDocument" {
      if let id = call.arguments as? String, let document = documents.removeValue(forKey: id) {
        io.async { [storage] in
          storage.release(document)
          DispatchQueue.main.async { result(nil) }
        }
      } else {
        result(nil)
      }
      return
    }
    guard ["openDocument", "previewDocument", "saveCopy"].contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard !busy else {
      result(FlutterError(code: "BUSY", message: nil, details: nil))
      return
    }
    busy = true
    let complete: FlutterResult = { [self] value in
      busy = false
      result(value)
    }
    if call.method == "openDocument" {
      guard let limit = call.arguments as? Int64, limit >= 0 else {
        fail(.openFailed, result: complete)
        return
      }
      pickDocument(maximumBytes: limit == 0 ? nil : limit, result: complete)
      return
    }
    guard let id = call.arguments as? String, let document = documents[id] else {
      fail(.openFailed, result: complete)
      return
    }
    if call.method == "previewDocument" {
      preview(document, result: complete)
    } else {
      saveCopy(document, result: complete)
    }
  }

  private func stage(_ url: URL, maximumBytes: Int64?, result: @escaping FlutterResult) {
#if os(iOS)
    let ownsScope = url.startAccessingSecurityScopedResource()
#elseif os(macOS)
    // NSOpenPanel granted the security scope before returning the URL.
    let ownsScope = true
#endif
    io.async { [self] in
      let imported = Result { try storage.importFile(url, maximumBytes: maximumBytes) }
      if ownsScope { url.stopAccessingSecurityScopedResource() }
      DispatchQueue.main.async { [self] in
        switch imported {
        case .success(let document):
          let id = UUID().uuidString
          documents[id] = document
          result([
            "id": id,
            "name": document.url.lastPathComponent,
            "size": document.size,
            "canPreview": canPreview(document),
          ])
        case .failure(let error):
          fail(error as? AppleDocumentError ?? .openFailed, result: result)
        }
      }
    }
  }

  private func fail(_ error: AppleDocumentError, result: FlutterResult) {
    result(FlutterError(code: error.rawValue, message: nil, details: nil))
  }

#if os(iOS)
  private func presenter() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    var controller = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }

  private func pickDocument(maximumBytes: Int64?, result: @escaping FlutterResult) {
    guard let presenter = presenter() else {
      fail(.openFailed, result: result)
      return
    }
    pickerRequest = .open(maximumBytes: maximumBytes, result: result)
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
    presentPicker(picker, from: presenter)
  }

  private func saveCopy(_ document: StagedAppleDocument, result: @escaping FlutterResult) {
    guard let presenter = presenter() else {
      fail(.saveFailed, result: result)
      return
    }
    pickerRequest = .save(result)
    let picker = UIDocumentPickerViewController(forExporting: [document.url], asCopy: true)
    presentPicker(picker, from: presenter)
  }

  private func presentPicker(_ picker: UIDocumentPickerViewController, from presenter: UIViewController) {
    picker.delegate = self
    picker.isModalInPresentation = true
    presenter.present(picker, animated: true)
  }

  private func canPreview(_ document: StagedAppleDocument) -> Bool {
    QLPreviewController.canPreview(DocumentPreviewItem(url: document.url))
  }

  private func preview(_ document: StagedAppleDocument, result: @escaping FlutterResult) {
    guard let presenter = presenter(), canPreview(document) else {
      fail(.previewUnavailable, result: result)
      return
    }
    previewRequest = (DocumentPreviewItem(url: document.url), result)
    let controller = QLPreviewController()
    controller.dataSource = self
    controller.delegate = self
    presenter.present(controller, animated: true)
  }
#elseif os(macOS)
  private func pickDocument(maximumBytes: Int64?, result: @escaping FlutterResult) {
    guard let window = window else {
      fail(.openFailed, result: result)
      return
    }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.beginSheetModal(for: window) { [self] response in
      guard response == .OK, let url = panel.url else {
        result(nil)
        return
      }
      stage(url, maximumBytes: maximumBytes, result: result)
    }
  }

  private func saveCopy(_ document: StagedAppleDocument, result: @escaping FlutterResult) {
    guard let window = window else {
      fail(.saveFailed, result: result)
      return
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = document.url.lastPathComponent
    panel.beginSheetModal(for: window) { [self] response in
      guard response == .OK, let url = panel.url else {
        result(false)
        return
      }
      io.async { [self] in
        let saved = Result { try storage.save(document, to: url) }
        url.stopAccessingSecurityScopedResource()
        DispatchQueue.main.async { [self] in
          switch saved {
          case .success: result(true)
          case .failure: fail(.saveFailed, result: result)
          }
        }
      }
    }
  }

  private func canPreview(_ document: StagedAppleDocument) -> Bool {
    // Quick Look on macOS does not expose a canPreview predicate.
    ["txt", "log", "md", "pdf", "png", "jpg", "jpeg"].contains(
      document.url.pathExtension.lowercased())
  }

  private func preview(_ document: StagedAppleDocument, result: @escaping FlutterResult) {
    guard let window = window, canPreview(document) else {
      fail(.previewUnavailable, result: result)
      return
    }
    let frame = NSRect(x: 0, y: 0, width: 640, height: 440)
    let sheet = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    guard let preview = QLPreviewView(frame: frame, style: .normal) else {
      fail(.previewUnavailable, result: result)
      return
    }
    preview.previewItem = DocumentPreviewItem(url: document.url)
    let content = NSView(frame: frame)
    let close = NSButton(title: "", target: self, action: #selector(closePreview))
    close.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
    close.setAccessibilityLabel(NSLocalizedString("Close", comment: "Close the document preview"))
    close.isBordered = false
    close.keyEquivalent = "\u{1b}"
    preview.translatesAutoresizingMaskIntoConstraints = false
    close.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(preview)
    content.addSubview(close)
    NSLayoutConstraint.activate([
      close.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
      close.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
      close.widthAnchor.constraint(equalToConstant: 24),
      close.heightAnchor.constraint(equalToConstant: 24),
      preview.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8),
      preview.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      preview.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      preview.bottomAnchor.constraint(equalTo: content.bottomAnchor),
    ])
    sheet.contentView = content
    sheet.title = document.url.lastPathComponent
    sheet.isReleasedWhenClosed = false
    previewWindow = sheet
    sheet.standardWindowButton(.closeButton)?.isHidden = true
    window.beginSheet(sheet) { [self] _ in
      preview.previewItem = nil
      previewWindow = nil
      result(nil)
    }
  }

  @objc private func closePreview() {
    if let sheet = previewWindow { window?.endSheet(sheet) }
  }
#endif
}

private final class DocumentPreviewItem: NSObject, QLPreviewItem {
  let previewItemURL: URL?
  init(url: URL) { previewItemURL = url }
}

#if os(iOS)
extension AppleDocuments: UIDocumentPickerDelegate, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let request = pickerRequest
    pickerRequest = nil
    switch request {
    case .open(_, let result): result(nil)
    case .save(let result): result(false)
    case nil: break
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let request = pickerRequest
    pickerRequest = nil
    switch request {
    case .open(let maximumBytes, let result):
      guard let url = urls.first else {
        fail(.openFailed, result: result)
        return
      }
      stage(url, maximumBytes: maximumBytes, result: result)
    case .save(let result):
      if urls.isEmpty {
        fail(.saveFailed, result: result)
      } else {
        result(true)
      }
    case nil: break
    }
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
    previewRequest == nil ? 0 : 1
  }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    guard let item = previewRequest?.item else {
      preconditionFailure("Quick Look requested an item after the preview ended")
    }
    return item
  }

  func previewControllerDidDismiss(_ controller: QLPreviewController) {
    let request = previewRequest
    previewRequest = nil
    request?.result(nil)
  }
}
#endif
