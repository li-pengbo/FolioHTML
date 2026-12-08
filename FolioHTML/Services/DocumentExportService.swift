import Foundation
import UIKit
import WebKit

/// Provides native iOS Print and PDF generation for the active `WKWebView`.
@MainActor
enum DocumentExportService {
    static func presentPrintSheet(for webView: WKWebView, jobName: String) {
        let printInfo = UIPrintInfo(dictionary: nil)
        printInfo.jobName = jobName
        printInfo.outputType = .general

        let controller = UIPrintInteractionController.shared
        controller.printInfo = printInfo
        controller.printFormatter = webView.viewPrintFormatter()
        controller.present(animated: true, completionHandler: nil)
    }

    static func exportTemporaryPDF(from webView: WKWebView, title: String) async throws -> URL {
        let config = WKPDFConfiguration()
        let pdfData: Data = try await withCheckedThrowingContinuation { continuation in
            webView.createPDF(configuration: config) { result in
                continuation.resume(with: result)
            }
        }

        let sanitized = title
            .components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>"))
            .joined(separator: "_")
        let fileName = (sanitized.isEmpty ? "Document" : sanitized) + ".pdf"
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try pdfData.write(to: outputURL, options: Data.WritingOptions.atomic)
        return outputURL
    }
}
