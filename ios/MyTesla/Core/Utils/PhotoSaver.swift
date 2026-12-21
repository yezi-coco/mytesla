import SwiftUI
import UIKit
import Photos

enum PhotoSaver {
    @MainActor
    static func renderImage<V: View>(from view: V, scale: CGFloat = 3.0) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        return renderer.uiImage
    }

    static func saveToLibrary(_ image: UIImage) async -> Result<Void, Error> {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return .failure(NSError(
                domain: "MyTesla.PhotoSaver",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: "请在系统设置中允许访问相册以保存海报"]
            ))
        }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { success, error in
                if success {
                    continuation.resume(returning: .success(()))
                } else {
                    continuation.resume(returning: .failure(error ?? NSError(
                        domain: "MyTesla.PhotoSaver",
                        code: 500,
                        userInfo: [NSLocalizedDescriptionKey: "保存图片失败"]
                    )))
                }
            }
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
