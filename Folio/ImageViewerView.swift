import AppKit
import SwiftUI
import WebKit

/// Displays one image with independent image navigation, zoom, and metadata.
struct ImageViewerView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @State private var loadedImage: NSImage?
    @State private var loadingFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { workspace.stepImage(by: -1) } label: { Image(systemName: "chevron.left") }
                    .help("Previous Image")
                Button { workspace.stepImage(by: 1) } label: { Image(systemName: "chevron.right") }
                    .help("Next Image")
                Divider().frame(height: 20)
                Button { workspace.zoomViewerOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .help("Zoom Out")
                Button { workspace.zoomViewerIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .help("Zoom In")
                Button("Fit") { workspace.fitViewer() }
                    .help("Fit to Window")
                Button("100%") { workspace.actualViewerSize() }
                    .help("Actual Size")
                Spacer()
                Text(workspace.viewingAsset?.filename ?? "Image")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button { workspace.viewingImageID = nil } label: { Image(systemName: "xmark") }
                    .help("Close Viewer")
            }
            .buttonStyle(.borderless)
            .padding(12)
            Divider()
            if let asset = workspace.viewingAsset {
                Group {
                    if usesWebKit(asset) {
                        WebImagePreview(
                            asset: asset,
                            fitsWindow: workspace.viewerFitsWindow,
                            zoom: workspace.viewerZoom
                        )
                    } else if let loadedImage {
                        zoomableBitmap(loadedImage, asset: asset)
                    } else if loadingFailed {
                        ContentUnavailableView("Could Not Open Image", systemImage: "exclamationmark.triangle", description: Text("The file may be corrupt or its format is unavailable on this Mac."))
                    } else {
                        ProgressView("Opening image…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(Color(nsColor: .windowBackgroundColor))
                .task(id: asset.id) {
                    loadedImage = nil
                    loadingFailed = false
                    guard !usesWebKit(asset) else { return }
                    let url = asset.url
                    let image = await Task.detached(priority: .userInitiated) {
                        NSImage(contentsOf: url)
                    }.value
                    loadedImage = image
                    loadingFailed = image == nil
                }
                Divider()
                HStack(spacing: 16) {
                    Text(asset.filename).lineLimit(1)
                    Text(asset.dimensionsLabel)
                    Text(asset.fileSizeLabel)
                    Text(asset.fileType)
                    Spacer()
                    Text(asset.url.path).lineLimit(1).truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(height: 30)
            }
        }
        .onMoveCommand { direction in
            switch direction {
            case .left: workspace.stepImage(by: -1)
            case .right: workspace.stepImage(by: 1)
            default: break
            }
        }
        .onExitCommand { workspace.viewingImageID = nil }
    }

    /// Places a full-resolution still image inside a scrollable, pannable canvas.
    /// - Parameters:
    ///   - image: Image loaded only after opening the full viewer.
    ///   - asset: Indexed dimensions used for actual-size scaling.
    /// - Returns: Scrollable preview at fit or selected zoom.
    private func zoomableBitmap(_ image: NSImage, asset: ImageAsset) -> some View {
        GeometryReader { geometry in
            let screenScale = NSScreen.main?.backingScaleFactor ?? 2
            let naturalWidth = CGFloat(asset.pixelWidth ?? Int(image.size.width)) / screenScale
            let naturalHeight = CGFloat(asset.pixelHeight ?? Int(image.size.height)) / screenScale
            let fitScale = min(geometry.size.width / max(naturalWidth, 1), geometry.size.height / max(naturalHeight, 1), 1)
            let scale = workspace.viewerFitsWindow ? fitScale : workspace.viewerZoom
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: naturalWidth * scale, height: naturalHeight * scale)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
            }
        }
    }

    /// Routes formats requiring browser rendering through WebKit for animation and SVG.
    /// - Parameter asset: Indexed image metadata.
    /// - Returns: Whether the format should use the web preview.
    private func usesWebKit(_ asset: ImageAsset) -> Bool {
        ["GIF", "WEBP", "SVG", "APNG"].contains(asset.fileType)
    }
}

/// Lets WebKit animate GIF, WebP, and APNG and render SVG documents.
private struct WebImagePreview: NSViewRepresentable {
    let asset: ImageAsset
    let fitsWindow: Bool
    let zoom: Double

    /// Creates a browser without script access or remote navigation.
    /// - Parameter context: SwiftUI representation context.
    /// - Returns: Web view for a local image document.
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        return view
    }

    /// Reloads local image markup when the file or zoom mode changes.
    /// - Parameters:
    ///   - view: Existing browser instance.
    ///   - context: Coordinator tracking the last rendered state.
    func updateNSView(_ view: WKWebView, context: Context) {
        let key = "\(asset.id)|\(fitsWindow)|\(zoom)"
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        let filename = (asset.url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let sizeRule: String
        if fitsWindow {
            sizeRule = "max-width:100vw;max-height:100vh;width:auto;height:auto;"
        } else if let width = asset.pixelWidth {
            sizeRule = "width:\(Double(width) * zoom)px;height:auto;max-width:none;max-height:none;"
        } else {
            sizeRule = "width:auto;height:auto;max-width:none;max-height:none;zoom:\(zoom);"
        }
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;width:100%;height:100%;background:#202020;overflow:auto;}
        body{display:flex;align-items:center;justify-content:center;}
        img{display:block;object-fit:contain;\(sizeRule)}</style></head>
        <body><img src="\(filename)" alt="Image preview"></body></html>
        """
        view.loadHTMLString(html, baseURL: asset.url.deletingLastPathComponent())
    }

    /// Stores the last file and zoom state to avoid unnecessary animation restarts.
    /// - Returns: A new WebKit update coordinator.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Tracks changes that require WebKit to reload its local image document.
    final class Coordinator {
        var lastKey = ""
    }
}
