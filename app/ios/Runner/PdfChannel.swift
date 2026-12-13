import Flutter
import Foundation
import PDFKit
import UIKit

/// PDF 预览通道（companion/pdf）的 iOS 对位：PDFKit 按页光栅化为 PNG。
/// 方法、参数与返回值逐项对齐 Android PdfRendererPlugin.kt：
/// - open {path} -> {handle, pageCount}
/// - renderPage {handle, pageIndex, maxWidth} -> PNG bytes
/// - close {handle} -> true
///
/// PDFDocument/PDFPage 的访问与关闭统一在串行队列上执行；结果回主线程。
/// 只接受应用临时目录下的文件，避免通道被用来读任意路径。尺寸钳制与
/// Android 相同：最长边不超过 4096、总像素不超过 4,194,304，透明 PDF
/// 先铺白底，避免深色主题下黑字不可见。
final class PdfChannel {
  private final class OpenDocument {
    let document: PDFDocument
    let url: URL

    init(document: PDFDocument, url: URL) {
      self.document = document
      self.url = url
    }
  }

  private let queue = DispatchQueue(label: "dev.zcodeapp.pdf-preview")
  private var documents: [String: OpenDocument] = [:]
  private var closedHandles = Set<String>()
  private var closedGenerations = Set<Int64>()

  static func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "companion/pdf",
      binaryMessenger: messenger
    )
    let owner = PdfChannel()
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "open":
        let arguments = call.arguments as? [String: Any]
        owner.open(path: arguments?["path"] as? String, generation: 0, result: result)
      case "renderPage":
        let arguments = call.arguments as? [String: Any]
        owner.renderPage(
          handle: arguments?["handle"] as? String,
          pageIndex: (arguments?["pageIndex"] as? NSNumber)?.intValue,
          maxWidth: (arguments?["maxWidth"] as? NSNumber)?.intValue,
          generation: 0,
          result: result
        )
      case "close":
        let arguments = call.arguments as? [String: Any]
        owner.close(handle: arguments?["handle"] as? String, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func replyOnMain(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async {
      result(value)
    }
  }

  private func fail(
    _ result: @escaping FlutterResult,
    code: String,
    message: String
  ) {
    replyOnMain(result, FlutterError(code: code, message: message, details: nil))
  }

  private func open(
    path: String?,
    generation: Int64,
    result: @escaping FlutterResult
  ) {
    guard let path = path, !path.isEmpty else {
      fail(result, code: "invalid", message: "Missing PDF path")
      return
    }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let cacheRoot = FileManager.default.temporaryDirectory.standardizedFileURL
    let cachePath = cacheRoot.path.hasSuffix("/") ? cacheRoot.path : cacheRoot.path + "/"
    guard url.path.hasPrefix(cachePath),
          FileManager.default.fileExists(atPath: url.path) else {
      fail(result, code: "invalid", message: "PDF path outside cache directory")
      return
    }
    queue.async { [weak self] in
      guard let self = self else { return }
      guard !self.closedGenerations.contains(generation) else {
        self.fail(result, code: "invalid", message: "Engine closed")
        return
      }
      guard let document = PDFDocument(url: url) else {
        self.fail(result, code: "invalid", message: "Unable to open PDF")
        return
      }
      guard !document.isLocked else {
        self.fail(result, code: "encrypted", message: "PDF is password protected")
        return
      }
      guard document.pageCount > 0 else {
        self.fail(result, code: "invalid", message: "PDF has no pages")
        return
      }
      let handle = UUID().uuidString
      self.documents[handle] = OpenDocument(document: document, url: url)
      self.replyOnMain(result, [
        "handle": handle,
        "pageCount": document.pageCount,
      ])
    }
  }

  private func renderPage(
    handle: String?,
    pageIndex: Int?,
    maxWidth: Int?,
    generation: Int64,
    result: @escaping FlutterResult
  ) {
    guard let handle = handle, !handle.isEmpty, let pageIndex = pageIndex else {
      fail(result, code: "render_failed", message: "Missing render arguments")
      return
    }
    queue.async { [weak self] in
      guard let self = self else { return }
      guard !self.closedHandles.contains(handle),
            !self.closedGenerations.contains(generation) else {
        self.fail(result, code: "render_failed", message: "PDF document is closed")
        return
      }
      guard let document = self.documents[handle]?.document,
            pageIndex >= 0,
            pageIndex < document.pageCount,
            let page = document.page(at: pageIndex) else {
        self.fail(result, code: "render_failed", message: "Invalid PDF page")
        return
      }
      do {
        let data = try Self.render(page: page, maxWidth: maxWidth ?? 1440)
        self.replyOnMain(result, FlutterStandardTypedData(bytes: data))
      } catch {
        self.fail(result, code: "render_failed", message: "PDF page render failed")
      }
    }
  }

  private static func render(page: PDFPage, maxWidth: Int) throws -> Data {
    let bounds = page.bounds(for: .mediaBox)
    // PDFKit 的 thumbnail 自己处理 /Rotate。90/270 度时交换目标宽高，
    // 不再用未旋转的 mediaBox 手写 CTM（那会放大并裁切旋转页）。
    let rotation = ((page.rotation % 360) + 360) % 360
    let swapsSides = rotation == 90 || rotation == 270
    let pageWidth = max(1.0, swapsSides ? bounds.height : bounds.width)
    let pageHeight = max(1.0, swapsSides ? bounds.width : bounds.height)
    var width = min(max(200.0, CGFloat(maxWidth)), 4096.0)
    var height = pageHeight * width / pageWidth
    let longSide = max(width, height)
    let pixels = width * height
    if longSide > 4096.0 || pixels > 4_194_304.0 {
      let shrink = min(
        4096.0 / longSide,
        (4_194_304.0 / pixels).squareRoot()
      )
      width *= shrink
      height *= shrink
    }
    let size = CGSize(
      width: max(1.0, min(4096.0, width.rounded())),
      height: max(1.0, min(4096.0, height.rounded()))
    )
    // init(size:) 默认按设备 scale（2x/3x）出图，会突破 Android 同款的
    // 像素上限。固定 1 倍真实像素，长边与总像素约束才成立。
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    // 尺寸为 0 只出现在页面本身退化（空 mediaBox）：明确报错，不回一张
    // 看起来像空白页的全白图。
    let thumbnail = page.thumbnail(of: size, for: .mediaBox)
    guard thumbnail.size.width > 0, thumbnail.size.height > 0 else {
      throw NSError(domain: "PdfChannel", code: 2)
    }
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    let image = renderer.image { context in
      let cgContext = context.cgContext
      cgContext.setFillColor(UIColor.white.cgColor)
      cgContext.fill(CGRect(origin: .zero, size: size))
      // 等比居中，任何旋转角度都不裁切；白底兼作透明 PDF 的底色。
      let scale = min(
        size.width / thumbnail.size.width,
        size.height / thumbnail.size.height
      )
      let drawSize = CGSize(
        width: thumbnail.size.width * scale,
        height: thumbnail.size.height * scale
      )
      let drawRect = CGRect(
        x: (size.width - drawSize.width) / 2,
        y: (size.height - drawSize.height) / 2,
        width: drawSize.width,
        height: drawSize.height
      )
      thumbnail.draw(in: drawRect)
    }
    guard let data = image.pngData(), !data.isEmpty else {
      throw NSError(domain: "PdfChannel", code: 1)
    }
    return data
  }

  private func close(handle: String?, result: @escaping FlutterResult) {
    guard let handle = handle, !handle.isEmpty else {
      replyOnMain(result, true)
      return
    }
    queue.async { [weak self] in
      // 与读取、渲染都在同一串行队列，关闭页与渲染中页面不会并发改 Set。
      self?.closedHandles.insert(handle)
      self?.documents.removeValue(forKey: handle)
      self?.closedHandles.remove(handle)
      self?.replyOnMain(result, true)
    }
  }
}
