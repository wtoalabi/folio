# Folio

Folio is a sandboxed macOS image, video and audio browser written in Swift and SwiftUI. Open [Folio.xcodeproj](Folio.xcodeproj) in Xcode. The project targets macOS 14 or later and has no third-party packages.

## Browsing

- Add one or more folders with the toolbar button or **File → Add Folder…** (`⌘O`). Folio saves app-scoped security bookmarks and restores the workspace on launch. Removing a folder from the sidebar only removes it from Folio.
- Browse in Gallery, List, or Columns. Gallery uses Quick Look for images and videos and draws waveforms for audio. The List has sortable metadata columns. Columns show folder hierarchy, files, and a preview.
- Select **Videos**, **Images**, **Audio**, or **All**. Folio remembers the choice for each folder. **Include Subfolders** is on by default and applies across the workspace. Nested results show their source folders.
- Search filenames in the current folder or the entire indexed workspace. Use **Sort by** above the results or in the gallery filmstrip to order files by name, date modified, date created, file size, duration, dimensions, file type, or folder. Choose the direction in the adjacent menu. Folio remembers the order across launches.
- Dates use the file's creation or modification timestamp, including the time of day. Dimensions use total pixel count. Files missing the chosen metadata appear last. In List view, click a column header to sort and click it again to reverse the order.
- Click an audio tile to play the recording. Click or drag on the waveform to seek. The volume slider controls Folio playback. Waveforms load on demand and use samples from across the timeline for long recordings.
- Click a video once to play it in the current window with native playback controls. For audio and video, Space pauses, resumes, or replays. Press ← or → to move between clips of the same kind in the current sort order, wrapping at either end.
- Double-click an image to open the image gallery. Use Space for Fit/100%, `⌘+` and `⌘-` for zoom, and scroll to pan a large image.
- In the gallery, click a thumbnail or use the arrow keys to switch files. Click **Folders** or press Escape to stop playback and return to the browser. `⌘[` and `⌘]` navigate folder history.
- Use Command-click and Shift-click to select files. Right-click for Quick Look, Open With, Rename, Duplicate, Copy To, Move To, Trash, Reveal in Finder, and Copy File Path. Drag files between workspace folders or between Folio and Finder.

## Formats

Audio files include MP3, M4A, M4B, M4R, AAC, WAV, WAVE, AIFF, AIF, AIFC, FLAC, CAF, AU, SND, AMR, AC3, EAC3, OGG, OGA, Opus and WMA. Audio playback and waveform availability depend on the decoders on your Mac.

Folio lists MP4, MOV, M4V, QT, MPG, MPEG, M2V, 3GP, 3G2, AVI, MKV, WebM, MTS, M2TS, WMV, and FLV files. In-place playback depends on macOS support for the container and its codecs. If playback fails, use **Open in Default App** or right-click the file in the browser and select **Open With**.

Image formats include JPG, JPEG, PNG, GIF, WebP, SVG, HEIC, TIFF, TIF, BMP, AVIF, and APNG. Animated GIF/WebP, APNG, and SVG use WebKit.

## Settings

The native Settings window stores the default view, thumbnail size, recursive scanning, filename display, last folder restoration, and Trash confirmation. Disabling recursive scanning still indexes the current nested folder when you open it. Workspace-wide search covers the files currently indexed.

## Build and manual validation

In Xcode, choose a signing team if requested, select the **Folio** scheme, and run **Product → Build** (`⌘B`). Launch the app to check the following workflows.

1. Add a folder with each supported format, including an animated GIF/WebP and SVG. Confirm thumbnails, metadata, full previews, zoom, and a corrupt-image error state.
2. Add nested folders, switch all three views, search both scopes, sort each field, multi-select, and use every file operation. Verify conflicts are reported and that files moved to Trash can be restored in Finder.
3. Drag files from Finder into Folio, between workspace folders, and from Folio into Finder. Rename, move, add, and delete files outside Folio and confirm the UI updates without manual reload.
4. Quit and relaunch to verify bookmark restoration and the last opened folder. Remove a root from Folio and confirm its files remain on disk. Reauthorize an inaccessible root from the sidebar.
5. Try local folders containing 10,000 and 100,000 images, large-resolution images, animated images, and folders on an external or network drive. Check responsiveness, memory use, preview behavior, and filesystem updates on the actual target Mac.

Report any Xcode diagnostic or runtime failure with the file and line so it can be corrected against the real SDK and filesystem behavior.
