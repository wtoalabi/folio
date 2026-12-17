import AppKit
import SwiftUI
import WebKit

/// Plays audio and video or displays images in a single, keyboard-navigable gallery.
struct MediaViewerView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @State private var loadedImage: NSImage?
    @State private var loadingFailed = false
    @State private var filmstripThumbnailSize = 88.0
    @State private var showsFilmstrip = true

    var body: some View {
        let sequence = workspace.galleryAssets
        let current = workspace.viewingAsset
        let itemName = current?.kind == .audio ? "Track" : current?.kind == .video ? "Video" : "Image"
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: returnToFolderBrowser) {
                    Label("Folders", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Return to Folders")
                Divider().frame(height: 20)
                Button { workspace.stepGallery(by: -1) } label: { Image(systemName: "chevron.left") }
                    .help("Previous \(itemName) (←)")
                    .disabled(sequence.count < 2)
                Button { workspace.stepGallery(by: 1) } label: { Image(systemName: "chevron.right") }
                    .help("Next \(itemName) (→)")
                    .disabled(sequence.count < 2)
                if current?.kind == .image {
                    Divider().frame(height: 20)
                    Button { workspace.zoomViewerOut() } label: { Image(systemName: "minus.magnifyingglass") }
                        .help("Zoom Out")
                    Button { workspace.zoomViewerIn() } label: { Image(systemName: "plus.magnifyingglass") }
                        .help("Zoom In")
                    Button("Fit") { workspace.fitViewer() }
                        .help("Fit to Window")
                    Button("100%") { workspace.actualViewerSize() }
                        .help("Actual Size")
                }
                Spacer()
                Text(current?.filename ?? "Gallery")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button {
                    returnToFolderBrowser()
                } label: { Image(systemName: "xmark") }
                    .help("Close Viewer")
            }
            .buttonStyle(.borderless)
            .padding(12)
            Divider()
            if let asset = current {
                Group {
                    if asset.kind.usesPlayer {
                        GalleryPlayer(
                            asset: asset,
                            canStep: sequence.count > 1,
                            step: workspace.stepGallery(by:),
                            close: returnToFolderBrowser
                        )
                        .id(asset.kind)
                    } else if loadingFailed {
                        ContentUnavailableView("Could Not Open Image", systemImage: "exclamationmark.triangle", description: Text("The file may be corrupt or its format is unavailable on this Mac."))
                    } else if usesWebKit(asset) {
                        WebImagePreview(
                            asset: asset,
                            fitsWindow: workspace.viewerFitsWindow,
                            zoom: workspace.viewerZoom,
                            loadingFailed: $loadingFailed
                        )
                    } else if let loadedImage {
                        zoomableBitmap(loadedImage, asset: asset)
                    } else {
                        ProgressView("Opening image…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(Color(nsColor: .windowBackgroundColor))
                .task(id: asset.id) {
                    loadedImage = nil
                    loadingFailed = false
                    guard asset.kind == .image, !usesWebKit(asset) else { return }
                    let url = asset.url
                    let image = await Task.detached(priority: .userInitiated) {
                        NSImage(contentsOf: url)
                    }.value
                    guard !Task.isCancelled else { return }
                    loadedImage = image
                    loadingFailed = image == nil
                }
                Divider()
                HStack(spacing: 16) {
                    if let duration = asset.durationLabel { Text(duration).monospacedDigit() }
                    if asset.kind != .audio { Text(asset.dimensionsLabel) }
                    Text(asset.fileSizeLabel)
                    Text(asset.fileType)
                    if workspace.mediaSort.field == .dateCreated {
                        Text(asset.createdLabel).help("Date Created")
                    } else if workspace.mediaSort.field == .dateModified {
                        Text(asset.modifiedLabel).help("Date Modified")
                    }
                    Spacer()
                    Text(asset.url.path).lineLimit(1).truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(height: 30)
                if showsFilmstrip {
                    Divider()
                    VStack(spacing: 8) {
                        HStack(spacing: 10) {
                            Label("Gallery", systemImage: "rectangle.grid.1x2")
                                .font(.caption.weight(.semibold))
                            if let index = sequence.firstIndex(where: { $0.id == asset.id }) {
                                Text("\(index + 1) of \(sequence.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            MediaSortControls()
                            Divider().frame(height: 16)
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                            Slider(value: $filmstripThumbnailSize, in: 56...180) {
                                Text("Thumbnail Size")
                            }
                                .labelsHidden()
                                .frame(width: 110)
                                .help("Resize Gallery Thumbnails")
                            Button {
                                showsFilmstrip = false
                            } label: {
                                Image(systemName: "rectangle.bottomhalf.inset.filled")
                            }
                            .buttonStyle(.borderless)
                            .help("Hide Gallery")
                        }
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 10) {
                                    ForEach(sequence) { galleryAsset in
                                        GalleryThumbnail(
                                            asset: galleryAsset,
                                            size: filmstripThumbnailSize,
                                            isSelected: galleryAsset.id == asset.id
                                        )
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .onChange(of: asset.id, initial: true) { _, id in
                                proxy.scrollTo(id, anchor: .center)
                            }
                            .onChange(of: workspace.mediaSort) {
                                proxy.scrollTo(asset.id, anchor: .center)
                            }
                        }
                        .frame(height: filmstripThumbnailSize + 30)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                } else {
                    Button("Show Gallery") {
                        showsFilmstrip = true
                    }
                    .buttonStyle(.borderless)
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(minWidth: 720, idealWidth: 1_050, minHeight: 520, idealHeight: 780)
        .onMoveCommand { direction in
            switch direction {
            case .left: workspace.stepGallery(by: -1)
            case .right: workspace.stepGallery(by: 1)
            default: break
            }
        }
        .onExitCommand {
            returnToFolderBrowser()
        }
    }

    /// Restores the browser with its current folder, filter, and file selection intact.
    private func returnToFolderBrowser() {
        workspace.viewingAssetID = nil
    }

    /// Places a full-resolution still image inside a scrollable, pannable canvas.
    /// - Parameters:
    ///   - image: Image loaded only after opening the full viewer.
    ///   - asset: Indexed dimensions used for actual-size scaling.
    /// - Returns: Scrollable preview at fit or selected zoom.
    private func zoomableBitmap(_ image: NSImage, asset: MediaAsset) -> some View {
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
    private func usesWebKit(_ asset: MediaAsset) -> Bool {
        ["GIF", "WEBP", "SVG", "APNG"].contains(asset.fileType)
    }
}

/// Selects a file from the opened gallery's resizable filmstrip.
private struct GalleryThumbnail: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let asset: MediaAsset
    let size: Double
    let isSelected: Bool

    var body: some View {
        Button {
            workspace.open(asset)
        } label: {
            VStack(spacing: 5) {
                MediaThumbnail(asset: asset, size: size)
                    .frame(width: size, height: size)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(asset.filename)
                    .font(.caption2)
                    .lineLimit(1)
                    .frame(width: size + 12)
            }
            .padding(4)
            .background(isSelected ? Color.accentColor.opacity(0.24) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(asset.url.path)
    }
}

/// Lets WebKit animate GIF, WebP, and APNG and render SVG documents.
private struct WebImagePreview: NSViewRepresentable {
    let asset: MediaAsset
    let fitsWindow: Bool
    let zoom: Double
    @Binding var loadingFailed: Bool

    /// Creates a browser without script access or remote navigation.
    /// - Parameter context: SwiftUI representation context.
    /// - Returns: Web view for a local image document.
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(context.coordinator.handler, forURLScheme: "folio-image")
        let view = WKWebView(frame: .zero, configuration: configuration)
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
        context.coordinator.handler.sourceURL = asset.url
        let failureBinding = $loadingFailed
        context.coordinator.handler.onFailure = { failureBinding.wrappedValue = true }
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
        <body><img src="folio-image://preview/current" alt="Image preview"></body></html>
        """
        view.loadHTMLString(html, baseURL: URL(string: "folio-image://preview/"))
    }

    /// Stores the last file and zoom state to avoid unnecessary animation restarts.
    /// - Returns: A new WebKit update coordinator.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Tracks changes that require WebKit to reload its local image document.
    @MainActor
    final class Coordinator {
        var lastKey = ""
        let handler = LocalImageSchemeHandler()
    }
}

/// Serves only the selected local file to WebKit without granting its process folder access.
@MainActor
private final class LocalImageSchemeHandler: NSObject, WKURLSchemeHandler {
    var sourceURL: URL?
    var onFailure: (() -> Void)?
    private var pendingTasks: [ObjectIdentifier: Bool] = [:]

    /// Reads the authorized image off the UI thread and replies with its image MIME type.
    /// - Parameters:
    ///   - webView: Browser requesting a local image resource.
    ///   - urlSchemeTask: WebKit request to fulfill or fail.
    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let sourceURL, let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(CocoaError(.fileNoSuchFile))
            onFailure?()
            return
        }
        let identity = ObjectIdentifier(urlSchemeTask)
        pendingTasks[identity] = false
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try Data(contentsOf: sourceURL, options: .mappedIfSafe) }
            await self?.complete(
                result,
                identity: identity,
                sourceURL: sourceURL,
                requestURL: requestURL,
                task: urlSchemeTask
            )
        }
    }

    /// Marks a cancelled WebKit request so the background read cannot reply to it.
    /// - Parameters:
    ///   - webView: Browser cancelling a previous load.
    ///   - urlSchemeTask: Request WebKit no longer needs.
    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        let identity = ObjectIdentifier(urlSchemeTask)
        if pendingTasks[identity] != nil { pendingTasks[identity] = true }
    }

    /// Replies to a still-active WebKit request after background file reading ends.
    /// - Parameters:
    ///   - result: File contents or a read error.
    ///   - identity: Identity used to recognize cancelled requests.
    ///   - sourceURL: File selected when the request began.
    ///   - requestURL: Custom WebKit resource URL.
    ///   - task: Request waiting for bytes or an error.
    private func complete(
        _ result: Result<Data, Error>,
        identity: ObjectIdentifier,
        sourceURL: URL,
        requestURL: URL,
        task: any WKURLSchemeTask
    ) {
        guard pendingTasks.removeValue(forKey: identity) == false,
              self.sourceURL == sourceURL else { return }
        switch result {
        case .success(let data):
            let response = URLResponse(
                url: requestURL,
                mimeType: Self.mimeType(for: sourceURL),
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        case .failure(let error):
            task.didFailWithError(error)
            onFailure?()
        }
    }

    /// Maps the animated or vector extension to the content type WebKit expects.
    /// - Parameter url: Selected local image URL.
    /// - Returns: MIME type for the custom scheme response.
    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "apng": return "image/apng"
        default: return "application/octet-stream"
        }
    }
}
