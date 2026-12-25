import GitCore
import WebKit

/// Serves `heres-picture://`, the kept pictures of a version's pages, from the pictures' store.
@MainActor
final class PictureSchemeHandler: NSObject, WKURLSchemeHandler {
    private let client: GitClient
    private let folder: URL
    private var ledger = TaskLedger()
    // the pages last answered with a picture
    private var pictured: Set<URL> = []

    /// Serves the pictures of a client's repository from a `site-pictures` folder.
    init(client: GitClient, folder: URL) {
        self.client = client
        self.folder = folder
    }

    /// Whether a page was last answered with its picture.
    func hasPicture(at url: URL) -> Bool {
        pictured.contains(url)
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask)
        ledger.start(id)
        guard let url = urlSchemeTask.request.url else {
            if ledger.finish(id) { urlSchemeTask.didFailWithError(URLError(.badURL)) }
            return
        }
        let isServed = PictureRequest.isServed(to: urlSchemeTask.request.mainDocumentURL)
        Task {
            let response = await response(to: url, isServed: isServed)
            // WebKit raises an exception when a stopped or finished task is answered
            guard ledger.finish(id) else { return }
            if response.status == 200 { pictured.insert(url) } else { pictured.remove(url) }
            urlSchemeTask.didReceive(HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)!)
            urlSchemeTask.didReceive(response.body)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        ledger.stop(ObjectIdentifier(urlSchemeTask))
    }

    private func response(to url: URL, isServed: Bool) async -> SiteResponse {
        let addresses = PictureRequest.addresses(of: url)
        guard isServed, case .pictures(let version)? = PreviewSite(url) else { return .make(nil, address: addresses[0], method: "GET") }
        do throws(GitError) {
            let tree = try await client.tree(of: version)
            return .picture(try await Self.kept(addresses, tree: tree, commonDir: client.repo.commonDir, in: folder), address: addresses[0])
        } catch {
            return .make(.failure(error), address: addresses[0], method: "GET")
        }
    }

    // the first address's picture that is kept
    @concurrent private static func kept(
        _ addresses: [String], tree: CommitHash, commonDir: String, in folder: URL
    ) async throws(GitError) -> (SitePicture, [Int: Data])? {
        for address in addresses {
            if let kept = try SitePictures.images(address: address, tree: tree, commonDir: commonDir, in: folder) { return kept }
        }
        return nil
    }
}
