import GitCore
import WebKit

/// Serves `heres-site://` from a worktree's git client.
@MainActor
final class SiteSchemeHandler: NSObject, WKURLSchemeHandler {
    private let client: GitClient
    private var ledger = TaskLedger()
    /// The file served for each recent main page.
    private(set) var served = ServedFiles()

    init(client: GitClient) {
        self.client = client
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask)
        ledger.start(id)
        guard let url = urlSchemeTask.request.url else {
            if ledger.finish(id) { urlSchemeTask.didFailWithError(URLError(.badURL)) }
            return
        }
        let method = urlSchemeTask.request.httpMethod ?? "GET", address = PreviewAddress.of(url)
        let mainDocument = urlSchemeTask.request.mainDocumentURL
        let isPage = ServedFiles.isPage(url, mainDocument: mainDocument)
        let location = ServedFiles.serves(mainDocument: mainDocument) ? try? SiteLocation(host: url.host ?? "") : nil
        let client = client
        Task {
            var result: Result<SiteFile, GitError>?
            if let location, SiteResponse.methods.contains(method) {
                do throws(GitError) {
                    result = .success(try await client.siteFile(location, address: address))
                } catch {
                    result = .failure(error)
                }
            }
            if isPage, method == "GET" {
                let file = if case .success(let site)? = result { ServedFiles.path(of: site, root: location?.root) } else { String?.none }
                served.record(url, file: file)
            }
            // WebKit raises an exception when a stopped or finished task is answered
            guard ledger.finish(id) else { return }
            let response = SiteResponse.make(result, address: address, method: method)
            urlSchemeTask.didReceive(HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)!)
            if !response.body.isEmpty { urlSchemeTask.didReceive(response.body) }
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        ledger.stop(ObjectIdentifier(urlSchemeTask))
    }
}
