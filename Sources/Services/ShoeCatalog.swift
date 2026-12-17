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

    private struct BMAIProduct: Decodable {
        struct Photo: Decodable {
            let thumbnail: String?
            let src: String?
        }
        let id: Int
        let name: String
        let images: [Photo]

        var match: ShoeMatch? {
            guard let brand = name.range(of: "BMAI", options: .caseInsensitive),
                  !name.localizedCaseInsensitiveContains("relax slide") else { return nil }
            let prefix = name[..<brand.lowerBound].lowercased()
            let variant = prefix.contains("nam ") ? " · мужские" : prefix.contains("nữ ") ? " · женские" : ""
            let title = String(name[brand.lowerBound...]).replacingOccurrences(of: "Mile42", with: "Mile 42")
            let photo = [images.first?.thumbnail, images.first?.src].compactMap { value -> URL? in
                guard let value, let url = URL(string: value), url.scheme == "https",
                      url.host == "bmai.com.vn", url.path.hasPrefix("/wp-content/uploads/") else { return nil }
                return url
            }.first
            return ShoeMatch(name: title, shop: "BMAI Vietnam" + variant, image: photo, id: "bmai/\(id)")
        }
    }

    static func filterBMAI(_ rows: [ShoeMatch], query: String) -> [ShoeMatch] {
        func key(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber }.replacingOccurrences(of: "hyber", with: "hyper")
        }
        let words = query.split(whereSeparator: { $0.isWhitespace }).map { key(String($0)) }
        return rows.filter { row in
            let name = key(row.name)
            return words.allSatisfy { name.contains($0) }
        }
    }

    // WooCommerce category 70 contains running shoes and recovery slides.
    static func bmaiShoes() async -> (rows: [ShoeMatch], complete: Bool) {
        var rows: [ShoeMatch] = []
        var seen = Set<Int>()
        var page = 1
        do {
            while !Task.isCancelled {
                let endpoint = "https://bmai.com.vn/wp-json/wc/store/v1/products?category=70&per_page=100&page=\(page)&_fields=id,name,images,sku"
                guard let url = URL(string: endpoint) else { break }
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { break }
                let products = try JSONDecoder().decode([BMAIProduct].self, from: data)
                let fresh = products.filter { seen.insert($0.id).inserted }
                rows += fresh.compactMap { $0.match }
                let pages = http.value(forHTTPHeaderField: "X-WP-TotalPages").flatMap { Int($0) }
                if pages.map({ page >= $0 }) ?? (products.count < 100) { return (rows, true) }
                if fresh.isEmpty { break }
                page += 1
            }
        } catch { return (rows, false) }
        return (rows, false)
    }

    static func search(_ query: String) async -> (matches: [ShoeMatch], failures: Int) {
        async let first = fetch("www.blacktoerunning.com", "BlackToe Running", query)
        async let second = fetch("www.runninglabstore.com", "Running Lab", query)
        async let regional = bmaiShoes()
        let groups = await [first, second]
        let catalog = await regional
        var seen = Set<String>()
        let rows = filterBMAI(catalog.rows, query: query) + groups.compactMap { $0 }.flatMap { $0 }
        return (rows.filter { seen.insert($0.id).inserted }, groups.filter { $0 == nil }.count + (catalog.complete ? 0 : 1))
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
