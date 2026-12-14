import GitCore
import WebKit

/// Serves `heres://app/<path>` from the files under a web root, answering 404 for anything missing or outside it.
@MainActor
final class SchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = AppIdentity.urlScheme
    static let host = "app"

    /// The URL of a page under the web root, such as `index.html` or `setup.html?reason=menu`.
    static func url(_ page: String) -> URL {
        URL(string: "\(scheme)://\(host)/\(page)")!
    }

    private static let mimeTypes = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json; charset=utf-8",
        "svg": "image/svg+xml",
        "png": "image/png",
    ]

    private let webRoot: URL

    init(webRoot: URL) {
        self.webRoot = webRoot
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        guard let file = Self.file(for: url, in: webRoot) else {
            respond(urlSchemeTask, url: url, status: 404, mimeType: "text/plain; charset=utf-8", body: Data("Not found".utf8))
            return
        }
        do {
            let body = try Data(contentsOf: file)
            let mimeType = Self.mimeTypes[file.pathExtension.lowercased()] ?? "application/octet-stream"
            respond(urlSchemeTask, url: url, status: 200, mimeType: mimeType, body: body)
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        // start answers synchronously, so no task is still running when WebKit stops one.
    }

    /// Returns the regular file a URL names under the web root, or nil when it is missing or resolves outside the root.
    static func file(for url: URL, in webRoot: URL) -> URL? {
        guard url.scheme == scheme, url.host == host else { return nil }
        let segments = url.path.split(separator: "/")
        guard !segments.isEmpty, !segments.contains(where: { $0 == ".." || $0 == "." }) else { return nil }

        let root = webRoot.resolvingSymlinksInPath().path
        let file = webRoot.appendingPathComponent(segments.joined(separator: "/")).resolvingSymlinksInPath()
        guard file.path.hasPrefix(root + "/") else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
        return file
    }

    private func respond(_ task: any WKURLSchemeTask, url: URL, status: Int, mimeType: String, body: Data) {
        let headers = ["Content-Type": mimeType, "Content-Length": String(body.count)]
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(body)
        task.didFinish()
    }
}
