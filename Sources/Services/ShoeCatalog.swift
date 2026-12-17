import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ShoeMatch: Identifiable, Sendable {
    let name: String
    let shop: String
    let image: URL?
    let id: String
}

enum ShoeCatalog {
    private struct Response: Decodable {
        struct Resources: Decodable {
            struct Results: Decodable { let products: [Product] }
            let results: Results
        }
        let resources: Resources
    }
    private struct Product: Decodable {
        let title: String
        let vendor: String?
        let type: String?
        let image: String?
        let handle: String
    }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    static func search(_ query: String) async -> (matches: [ShoeMatch], failures: Int) {
        async let first = fetch("www.blacktoerunning.com", "BlackToe Running", query)
        async let second = fetch("www.runninglabstore.com", "Running Lab", query)
        let groups = await [first, second]
        var seen = Set<String>()
        let rows = groups.compactMap { $0 }.flatMap { $0 }
        return (rows.filter { seen.insert($0.id).inserted }, groups.filter { $0 == nil }.count)
    }

    private static func fetch(_ host: String, _ shop: String, _ query: String) async -> [ShoeMatch]? {
        var url = URLComponents()
        url.scheme = "https"
        url.host = host
        url.path = "/search/suggest.json"
        url.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "resources[type]", value: "product"),
            URLQueryItem(name: "resources[options][fields]", value: "title,vendor,product_type"),
            URLQueryItem(name: "resources[options][unavailable_products]", value: "show")
        ]
        guard let endpoint = url.url else { return nil }
        do {
            let (data, response) = try await session.data(from: endpoint)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let products = try JSONDecoder().decode(Response.self, from: data).resources.results.products
            return products.compactMap { item in
                let kind = item.type?.lowercased() ?? ""
                guard kind.contains("shoe") || kind.contains("footwear") else { return nil }
                let brand = item.vendor ?? ""
                let name = item.title.localizedCaseInsensitiveContains(brand) ? item.title : "\(brand) \(item.title)"
                var image: URL?
                if let path = item.image, var link = URLComponents(string: path),
                   link.scheme == "https", link.host == "cdn.shopify.com" {
                    link.queryItems = (link.queryItems ?? []) + [URLQueryItem(name: "width", value: "480")]
                    image = link.url
                }
                return ShoeMatch(name: name, shop: shop, image: image, id: host + "/" + item.handle)
            }
        } catch { return nil }
    }

    static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try await thumbnail(data)
    }

    static func thumbnail(_ data: Data) async throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ]
        guard let bytes = CFDataCreateMutable(nil, 0),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw URLError(.cannotDecodeContentData) }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw URLError(.cannotDecodeContentData) }
        return bytes as Data
    }
}

enum ShoePictures {
    static func url(_ id: UUID) -> URL {
        URL.applicationSupportDirectory.appendingPathComponent("Shoes").appendingPathComponent(id.uuidString + ".png")
    }
    static func save(_ data: Data, id: UUID) throws {
        let path = url(id)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: path, options: .atomic)
    }
    static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }
}
