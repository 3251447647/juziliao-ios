import UIKit
import ImageIO

final class ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 360
        cache.totalCostLimit = 80 * 1024 * 1024
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    /// 按显示尺寸下采样后再入内存缓存：maxPixelSize 为目标像素（显示 pt × scale），
    /// 传 0 表示保留原始尺寸（图片查看器/封面等大图场景）。
    func image(for url: URL?, maxPixelSize: CGFloat = 0) async -> UIImage? {
        guard let url else { return nil }
        let pixels = max(0, maxPixelSize.rounded())
        let key = "\(url.absoluteString)#\(Int(pixels))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        do {
            let (data, _) = try await session.data(from: url)
            let image: UIImage?
            if pixels > 0 {
                image = Self.downsample(data: data, maxPixelSize: pixels)
            } else {
                image = UIImage(data: data)
            }
            guard let image else { return nil }
            cache.setObject(image, forKey: key, cost: Self.cost(of: image))
            return image
        } catch {
            return nil
        }
    }

    func clear() {
        cache.removeAllObjects()
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(1, maxPixelSize.rounded()))
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            options as CFDictionary
        ) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }

    private static func cost(of image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }
}
