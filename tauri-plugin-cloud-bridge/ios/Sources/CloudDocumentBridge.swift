import Foundation
import UIKit
import UniformTypeIdentifiers

final class CloudDocumentBridge: NSObject, UIDocumentPickerDelegate {
    static let shared = CloudDocumentBridge()
    
    private var openCompletion: ((Result<StagedDocument, Error>) -> Void)?
    
    struct StagedDocument: Codable {
        let docId: String
        let localPath: String
        let displayName: String
        let bookmarkBase64: String
    }
    
    private var activeDocsDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("ActiveDocs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    func presentOpenPicker(from presenter: UIViewController, completion: @escaping (Result<StagedDocument, Error>) -> Void) {
        self.openCompletion = completion
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let cloudURL = urls.first else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let staged = try self.stageFromCloud(cloudURL: cloudURL)
                DispatchQueue.main.async { self.openCompletion?(.success(staged)) }
            } catch {
                DispatchQueue.main.async { self.openCompletion?(.failure(error)) }
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let cancelErr = NSError(domain: "OpenPDFStudio", code: 499, userInfo: [NSLocalizedDescriptionKey: "User cancelled picker"])
        openCompletion?(.failure(cancelErr))
    }

    func stageFromCloud(cloudURL: URL) throws -> StagedDocument {
        guard cloudURL.startAccessingSecurityScopedResource() else {
            throw NSError(domain: "OpenPDFStudio", code: 403, userInfo: [NSLocalizedDescriptionKey: "Security-scoped access denied"])
        }
        defer { cloudURL.stopAccessingSecurityScopedResource() }

        let bookmarkData = try cloudURL.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )

        let docId = UUID().uuidString
        let localDest = activeDocsDir.appendingPathComponent("\(docId).pdf")

        var coordinatorError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        
        coordinator.coordinate(readingItemAt: cloudURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                if FileManager.default.fileExists(atPath: localDest.path) {
                    try FileManager.default.removeItem(at: localDest)
                }
                try FileManager.default.copyItem(at: coordinatedURL, to: localDest)
            } catch {
                copyError = error
            }
        }

        if let err = coordinatorError ?? copyError { throw err }

        return StagedDocument(
            docId: docId,
            localPath: localDest.path,
            displayName: cloudURL.lastPathComponent,
            bookmarkBase64: bookmarkData.base64EncodedString()
        )
    }

    func syncBackToCloud(localStagedPath: String, bookmarkBase64: String) throws -> String? {
        guard let bookmarkData = Data(base64Encoded: bookmarkBase64) else {
            throw NSError(domain: "OpenPDFStudio", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid bookmark data"])
        }

        var isStale = false
        let cloudURL = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )

        guard cloudURL.startAccessingSecurityScopedResource() else {
            throw NSError(domain: "OpenPDFStudio", code: 403, userInfo: [NSLocalizedDescriptionKey: "Could not re-acquire cloud write access"])
        }
        defer { cloudURL.stopAccessingSecurityScopedResource() }

        let localURL = URL(fileURLWithPath: localStagedPath)
        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)

        coordinator.coordinate(writingItemAt: cloudURL, options: .forReplacing, error: &coordinatorError) { coordinatedDest in
            do {
                _ = try FileManager.default.replaceItemAt(coordinatedDest, withItemAt: localURL, backupItemName: nil, options: [])
                try FileManager.default.copyItem(at: coordinatedDest, to: localURL)
            } catch {
                writeError = error
            }
        }

        if let err = coordinatorError ?? writeError { throw err }

        if isStale {
            let refreshed = try cloudURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            return refreshed.base64EncodedString()
        }
        return nil
    }
}
