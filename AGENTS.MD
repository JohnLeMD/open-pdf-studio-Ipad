# Project Context: Open PDF Studio for iPadOS (`arm64` / M4)

You are assisting with building a standalone `arm64` iPadOS port of **Open PDF Studio** targeting 11-inch and 13-inch M4 iPad Air and iPad Pro devices.

## Tech Stack & Architecture
1. **Frontend (`SolidJS` inside Tauri v2 `WKWebView`):**
   - Renders bitmap viewport tiles fetched from the Rust backend (no `PDF.js` or JS-side PDF parsing).
   - Preserves Architecture & Engineering (A/E) workflows: scale calibration, imperial fractions, object snapping, filleting, and XFDF/Bluebeam-compatible markups.
   - Maps **Apple Pencil Pro** hover events to desktop `mouseover` events (for snapping/tool previews) and squeeze gestures to context menus, alongside Bluetooth mouse and touch gestures.
   - Responsive layout tailored for 11" and 13" iPad viewports.

2. **Native Rendering Backend (`Rust` + `PDFium` in `src-tauri/src/pdfium_ios.rs`):**
   - Statically links an `arm64` PDFium binary (`aarch64-apple-ios`).
   - Uses memory-mapped (`mmap`) file loading and on-demand tile rendering to handle large A/E blueprints without exceeding iPadOS memory limits.
   - Enforces an LRU eviction cap on `doc_cache` with bounded concurrency and open-file limits.

3. **iOS File Provider & Cloud Sync Bridge (`Swift` via Tauri v2 Mobile Plugin):**
   - Supports **Google Drive, OneDrive, and iCloud Drive** natively via `UIDocumentPickerViewController` (`asCopy: false`) with `LSSupportsOpeningDocumentsInPlace = YES` and `UISupportsDocumentBrowser = NO` (no third-party OAuth SDKs).
   - **Sandboxed Staging (`Application Support/ActiveDocs`):** PDFium never memory-maps live cloud URLs directly (to prevent `SIGBUS` crashes and sync locks). `CloudDocumentBridge.swift` uses `startAccessingSecurityScopedResource()`, persistent security-scoped bookmarks (`bookmarkBase64`), and `NSFileCoordinator` to copy/hydrate cloud files into `ActiveDocs/<docId>.pdf` on open.
   - **Crash-Safe Save Pipeline (`open_cloud_pdf` & `save_cloud_pdf`):**
     1. Rust saves PDFium edits via `FPDF_SaveAsCopy` to `<docId>_tmp.pdf`.
     2. The active `FPDF_DOCUMENT` handle is evicted from `doc_cache` to unmap old pages cleanly.
     3. `<docId>_tmp.pdf` atomically replaces `<docId>.pdf` and re-opens in `doc_cache`.
     4. Swift's `syncBackToCloud` uses `NSFileCoordinator` (`.forReplacing`) to push the updated file back to the cloud provider and returns a refreshed `bookmarkBase64` if `isStale == true`.
     5. Closing a tab evicts `doc_cache` and deletes `<docId>.pdf` from `ActiveDocs`.

## Coding Rules & Constraints
- Never pass external File Provider URLs directly to Rust `std::fs` or PDFium `mmap`; always route through `ActiveDocs` staging.
- Never overwrite an actively memory-mapped file in place on iPadOS; always write to a temp file, drop the PDFium handle, atomically rename, and re-open.
- Keep responses concise, production-ready, and tailored to Tauri v2 iOS (`aarch64-apple-ios`), Swift 5.9+, Rust, and SolidJS.
