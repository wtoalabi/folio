# Folio

Folio is a sandboxed macOS image browser written in Swift and SwiftUI. Open [Folio.xcodeproj](Folio.xcodeproj) in Xcode. The project targets macOS 14 or later and has no third-party packages.

## Browsing

- Add one or more folders with the toolbar button or **File → Add Folder…** (`⌘O`). Folio saves app-scoped security bookmarks and restores the workspace on launch. Removing a folder from the sidebar only removes it from Folio.
- Browse in Gallery, List, or Columns. Gallery thumbnails use Quick Look Thumbnailing and an in-memory cache. The List has sortable metadata columns. Columns show folder hierarchy, files, and a preview.
- Supported filename extensions: JPG, JPEG, PNG, GIF, WebP, SVG, HEIC, TIFF, TIF, BMP, AVIF, and APNG. Availability of a system decoder for a particular file still depends on macOS. Animated GIF/WebP and SVG use a WebKit preview; corrupt or unreadable still images show an error state.
- Search filenames in the current folder or entire indexed workspace. Sort by name, creation date, modification date, size, type, or dimensions.
- Double-click an image to open the resizable **Image Gallery** in the current workspace window. The folder sidebar stays visible, while the gallery keeps the opened image large, shows a horizontal filmstrip of the indexed images, and includes a thumbnail-size slider. Click **Folders** or press Escape to return to the folder browser. Click any filmstrip item or use the arrow keys to change images. Use Space for Fit/100%, `⌘+` and `⌘-` for zoom, and scroll to pan a large image. `⌘[` and `⌘]` navigate folder history.
- Right-click an image for Quick Look, Open With, Rename, Duplicate, Copy To, Move To, Trash, Reveal in Finder, and Copy File Path. Drag images between workspace folders or between Folio and Finder.

## Settings

The native Settings window stores the default view, thumbnail size, recursive scanning, filename display, last folder restoration, and Trash confirmation. Disabling recursive scanning still indexes the current nested folder when you open it; workspace-wide search then covers the images currently indexed.

## Build and manual validation

No build or runtime test has been run in this workspace. The project file and entitlements passed `plutil -lint`, and all Swift sources passed `swiftc -typecheck` for macOS 14. In Xcode, choose a signing team if requested, select the **Folio** scheme, and run **Product → Build** (`⌘B`). Then launch the app and check these flows:

1. Add a folder with each supported format, including an animated GIF/WebP and SVG. Confirm thumbnails, metadata, full previews, zoom, and a corrupt-image error state.
2. Add nested folders, switch all three views, search both scopes, sort each field, multi-select, and use every file operation. Verify conflicts are reported and that files moved to Trash can be restored in Finder.
3. Drag files from Finder into Folio, between workspace folders, and from Folio into Finder. Rename, move, add, and delete files outside Folio and confirm the UI updates without manual reload.
4. Quit and relaunch to verify bookmark restoration and the last opened folder. Remove a root from Folio and confirm its files remain on disk. Reauthorize an inaccessible root from the sidebar.
5. Try local folders containing 10,000 and 100,000 images, large-resolution images, animated images, and folders on an external or network drive. Check responsiveness, memory use, preview behavior, and filesystem updates on the actual target Mac.

Report any Xcode diagnostic or runtime failure with the file and line so it can be corrected against the real SDK and filesystem behavior.
