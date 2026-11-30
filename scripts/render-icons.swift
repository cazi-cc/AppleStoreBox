import AppKit
import Foundation
import WebKit

/// Renders AppleStoreBox official SVG icons into:
/// 1. Full 10-size macOS `AppIcon.iconset` PNGs (for `iconutil -c icns`)
/// 2. Crisp @1x / @2x / @3x template PNGs for menu bar and action icons
/// Zero third-party dependencies — uses built-in macOS WebKit + CoreGraphics.

struct RenderJob {
    let svgURL: URL
    let outputURL: URL
    let pixelWidth: Int
    let pixelHeight: Int
    let makeBlackTemplateAlpha: Bool
}

@MainActor
final class SVGRenderer: NSObject, WKNavigationDelegate {
    private var jobs: [RenderJob]
    private var currentJob: RenderJob?
    private let webView: WKWebView

    init(jobs: [RenderJob]) {
        self.jobs = jobs
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 1024), configuration: config)
        super.init()
        self.webView.navigationDelegate = self
        self.webView.setValue(false, forKey: "drawsBackground")
    }

    func start() {
        runNext()
    }

    private func runNext() {
        guard !jobs.isEmpty else {
            NSApp.terminate(nil)
            return
        }
        let job = jobs.removeFirst()
        currentJob = job

        guard let svgText = try? String(contentsOf: job.svgURL, encoding: .utf8) else {
            fputs("Failed to read SVG: \(job.svgURL.path)\n", stderr)
            exit(1)
        }

        let w = job.pixelWidth
        let h = job.pixelHeight
        webView.frame = NSRect(x: 0, y: 0, width: w, height: h)

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body {
            margin: 0;
            padding: 0;
            width: \(w)px;
            height: \(h)px;
            background: transparent;
            overflow: hidden;
          }
          svg {
            display: block;
            width: \(w)px;
            height: \(h)px;
          }
        </style>
        </head>
        <body>\(svgText)</body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: job.svgURL.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let job = currentJob else { return }
        // Give WebKit one compositor tick to paint gradients cleanly
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self else { return }
            let snapConfig = WKSnapshotConfiguration()
            snapConfig.rect = CGRect(x: 0, y: 0, width: job.pixelWidth, height: job.pixelHeight)
            snapConfig.snapshotWidth = NSNumber(value: job.pixelWidth)
            webView.takeSnapshot(with: snapConfig) { image, error in
                if let error {
                    fputs("Snapshot error for \(job.outputURL.lastPathComponent): \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
                guard let image else {
                    fputs("Empty snapshot for \(job.outputURL.lastPathComponent)\n", stderr)
                    exit(1)
                }
                do {
                    try self.writeExactPNG(image: image, width: job.pixelWidth, height: job.pixelHeight, to: job.outputURL)
                } catch {
                    fputs("Failed writing PNG \(job.outputURL.path): \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
                self.runNext()
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fputs("WebKit load failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }

    private func writeExactPNG(image: NSImage, width: Int, height: Int, to url: URL) throws {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "RenderIcons", code: 1)
        }
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.clear.set()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.draw(
            in: NSRect(x: 0, y: 0, width: width, height: height),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "RenderIcons", code: 2)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url, options: .atomic)
    }
}

@MainActor
final class AppRunner: NSObject, NSApplicationDelegate {
    let renderer: SVGRenderer
    init(jobs: [RenderJob]) {
        self.renderer = SVGRenderer(jobs: jobs)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        renderer.start()
    }
}

@main
enum RenderIconsMain {
    @MainActor
    static func main() {
        guard CommandLine.arguments.count == 4 else {
            fputs("Usage: render-icons <svg-dir> <iconset-out-dir> <template-png-out-dir>\n", stderr)
            exit(64)
        }

        let svgDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let templateOutDir = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)

        var jobs: [RenderJob] = []

        let appIconSVG = svgDir.appendingPathComponent("AppIcon.svg")
        let appIconSizes: [(String, Int)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024),
        ]
        for (name, px) in appIconSizes {
            jobs.append(RenderJob(
                svgURL: appIconSVG,
                outputURL: iconsetDir.appendingPathComponent(name),
                pixelWidth: px,
                pixelHeight: px,
                makeBlackTemplateAlpha: false
            ))
        }

        let templates: [(String, Int)] = [
            ("MenuBarIdleTemplate", 18),
            ("MenuBarActiveTemplate", 18),
            ("StoreActionTemplate", 16),
            ("SubscriptionsActionTemplate", 16),
            ("AddAccountTemplate", 16),
        ]
        for (stem, pt) in templates {
            let svg = svgDir.appendingPathComponent("\(stem).svg")
            jobs.append(RenderJob(svgURL: svg, outputURL: templateOutDir.appendingPathComponent("\(stem).png"), pixelWidth: pt, pixelHeight: pt, makeBlackTemplateAlpha: true))
            jobs.append(RenderJob(svgURL: svg, outputURL: templateOutDir.appendingPathComponent("\(stem)@2x.png"), pixelWidth: pt * 2, pixelHeight: pt * 2, makeBlackTemplateAlpha: true))
            jobs.append(RenderJob(svgURL: svg, outputURL: templateOutDir.appendingPathComponent("\(stem)@3x.png"), pixelWidth: pt * 3, pixelHeight: pt * 3, makeBlackTemplateAlpha: true))
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let runner = AppRunner(jobs: jobs)
        app.delegate = runner
        app.run()
    }
}
