import Foundation
import Tauri
import UIKit
import WebKit

private struct SyncArgs: Decodable {
    let localStagedPath: String
    let bookmarkBase64: String
}

private struct ResolveArgs: Decodable {
    let bookmarkBase64: String
}

final class CloudBridgePlugin: Plugin {
    @objc public func presentOpenPicker(_ invoke: Invoke) {
        DispatchQueue.main.async {
            guard let rootVC = self.manager?.viewController else {
                invoke.reject("Missing root UIViewController")
                return
            }
            CloudDocumentBridge.shared.presentOpenPicker(from: rootVC) { result in
                switch result {
                case .success(let staged):
                    invoke.resolve([
                        "doc_id": staged.docId,
                        "local_path": staged.localPath,
                        "display_name": staged.displayName,
                        "bookmark_base64": staged.bookmarkBase64
                    ])
                case .failure(let error):
                    invoke.reject(error.localizedDescription)
                }
            }
        }
    }

    @objc public func syncBackToCloud(_ invoke: Invoke) {
        guard let args = try? invoke.parseArgs(SyncArgs.self) else {
            invoke.reject("Invalid sync arguments")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let refreshed = try CloudDocumentBridge.shared.syncBackToCloud(
                    localStagedPath: args.localStagedPath,
                    bookmarkBase64: args.bookmarkBase64
                )
                invoke.resolve(["refreshed_bookmark": refreshed as Any])
            } catch {
                invoke.reject(error.localizedDescription)
            }
        }
    }

    @objc public func resolveBookmark(_ invoke: Invoke) {
        guard let args = try? invoke.parseArgs(ResolveArgs.self) else {
            invoke.reject("Invalid bookmark argument")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                guard let data = Data(base64Encoded: args.bookmarkBase64) else {
                    throw NSError(domain: "OpenPDFStudio", code: 400, userInfo: [NSLocalizedDescriptionKey: "Corrupt base64 bookmark"])
                }
                var isStale = false
                let cloudURL = try URL(
                    resolvingBookmarkData: data,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
                let staged = try CloudDocumentBridge.shared.stageFromCloud(cloudURL: cloudURL)
                invoke.resolve([
                    "doc_id": staged.docId,
                    "local_path": staged.localPath,
                    "display_name": staged.displayName,
                    "bookmark_base64": staged.bookmarkBase64
                ])
            } catch {
                invoke.reject("Recent file unavailable: \(error.localizedDescription)")
            }
        }
    }
}

@_cdecl("init_plugin_cloud_bridge")
func initPlugin() -> Plugin {
    return CloudBridgePlugin()
}
