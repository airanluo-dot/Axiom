#if os(macOS)
import Foundation
import AxiomVersion

enum UpdateChecker {
    private struct GitHubRelease: Decodable {
        var tag_name: String
        var draft: Bool
        var prerelease: Bool
        var html_url: URL
    }

    static func check(channel: UpdateChannel) async throws -> ReleaseCandidate? {
        var candidates: [ReleaseCandidate] = []
        var next: URL? = URL(string: "https://api.github.com/repos/airanluo-dot/Axiom/releases?per_page=100")
        while let url = next {
            try Task.checkCancellation()
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Axiom/\(ReleaseVersion.current.semver)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
            candidates.append(contentsOf: releases.filter { !$0.draft }.map {
                ReleaseCandidate(tag: $0.tag_name, prerelease: $0.prerelease, url: $0.html_url)
            })
            next = nil
            if let links = http.value(forHTTPHeaderField: "Link") {
                for link in links.split(separator: ",") where link.contains("rel=\"next\"") {
                    if let start = link.firstIndex(of: "<"), let end = link.firstIndex(of: ">"), start < end {
                        let candidate = URL(string: String(link[link.index(after: start)..<end]))
                        if candidate?.host == "api.github.com", candidate?.path == "/repos/airanluo-dot/Axiom/releases" { next = candidate }
                    }
                }
            }
        }
        return UpdateSelector.newest(candidates, installed: ReleaseVersion.current.semanticVersion, channel: channel)
    }
}
#endif
