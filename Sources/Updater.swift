import Cocoa
import CryptoKit

// In-app updates from GitHub Releases: checks the latest release, downloads its
// DMG, verifies the SHA-256 digest GitHub reports, swaps the app bundle and relaunches.
final class Updater {
    static let shared = Updater()

    private let latestReleaseURL = URL(string: "https://api.github.com/repos/mantovanellimatteo/WAYD/releases/latest")!
    private let checkInterval: TimeInterval = 24 * 3600
    private var timer: Timer?
    private var isBusy = false

    struct Release {
        let version: String
        let notes: String
        let pageURL: URL
        let dmgURL: URL
        let sha256: String?
    }

    enum UpdateError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            if case .message(let text) = self { return text }
            return nil
        }
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: - Checking

    func startAutomaticChecks() {
        // First check a little after launch, so it doesn't overlap the first prompt
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.checkForUpdates(userInitiated: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            self?.checkForUpdates(userInitiated: false)
        }
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !isBusy else { return }
        isBusy = true

        fetchLatestRelease { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isBusy = false
                switch result {
                case .success(let release):
                    if Updater.isVersion(release.version, newerThan: self.currentVersion) {
                        self.askToInstall(release)
                    } else if userInitiated {
                        self.showMessage("Nessun aggiornamento disponibile",
                                         "Stai usando l'ultima versione di WAYD (\(self.currentVersion)).")
                    }
                case .failure(let error):
                    // Automatic checks fail silently (e.g. offline)
                    if userInitiated {
                        self.showMessage("Impossibile controllare gli aggiornamenti", error.localizedDescription)
                    }
                }
            }
        }
    }

    func fetchLatestRelease(completion: @escaping (Result<Release, Error>) -> Void) {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("WAYD-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, let data = data else {
                completion(.failure(UpdateError.message("Risposta non valida da GitHub.")))
                return
            }
            do {
                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                guard let asset = release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }),
                      let dmgURL = URL(string: asset.browser_download_url),
                      let pageURL = URL(string: release.html_url) else {
                    completion(.failure(UpdateError.message("L'ultima release non contiene un file .dmg.")))
                    return
                }
                var version = release.tag_name
                if version.lowercased().hasPrefix("v") { version.removeFirst() }

                // GitHub reports asset digests as "sha256:<hex>"
                var sha256: String? = nil
                if let digest = asset.digest, digest.hasPrefix("sha256:") {
                    sha256 = String(digest.dropFirst("sha256:".count)).lowercased()
                }

                completion(.success(Release(version: version, notes: release.body ?? "",
                                            pageURL: pageURL, dmgURL: dmgURL, sha256: sha256)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // "2.10" > "2.9", "2.1" == "2.1.0"
    static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: - UI

    private func askToInstall(_ release: Release) {
        NSApp.activate(ignoringOtherApps: true)

        // Release notes are Markdown: show them as plain text, shortened
        var notes = release.notes
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "## ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if notes.count > 600 { notes = String(notes.prefix(600)) + "…" }

        let alert = NSAlert()
        alert.messageText = "È disponibile WAYD \(release.version)"
        alert.informativeText = "Hai la versione \(currentVersion).\n\n\(notes)"
        alert.addButton(withTitle: "Aggiorna e riavvia")
        alert.addButton(withTitle: "Più tardi")
        alert.addButton(withTitle: "Apri pagina release")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            install(release)
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    private func showMessage(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Installing

    private func install(_ release: Release) {
        let appURL = Bundle.main.bundleURL

        // The bundle must live in a folder we can write to (not the DMG itself,
        // not a translocated copy): otherwise send the user to the release page
        let parent = appURL.deletingLastPathComponent().path
        guard !appURL.path.hasPrefix("/Volumes/"),
              !appURL.path.contains("/AppTranslocation/"),
              FileManager.default.isWritableFile(atPath: parent) else {
            showMessage("Aggiornamento manuale necessario",
                        "WAYD non può aggiornarsi da sola nella posizione attuale (\(parent)). Scarica il DMG dalla pagina della release e trascina l'app in Applicazioni.")
            NSWorkspace.shared.open(release.pageURL)
            return
        }

        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let newApp = try self.downloadAndExtract(release)
                try self.launchReplacement(newApp: newApp, destination: appURL)
                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.showMessage("Aggiornamento non riuscito", error.localizedDescription)
                }
            }
        }
    }

    // Downloads the DMG, verifies it and copies WAYD.app out of it. Returns the new app's URL.
    func downloadAndExtract(_ release: Release) throws -> URL {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("WAYD-update-\(UUID().uuidString)")
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        // Download (synchronously, we are on a background queue)
        let dmgPath = workDir.appendingPathComponent("WAYD.dmg")
        var downloadError: Error?
        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.downloadTask(with: release.dmgURL) { location, response, error in
            defer { semaphore.signal() }
            if let error = error { downloadError = error; return }
            guard let location = location, (response as? HTTPURLResponse)?.statusCode == 200 else {
                downloadError = UpdateError.message("Download del DMG non riuscito.")
                return
            }
            do { try fm.moveItem(at: location, to: dmgPath) } catch { downloadError = error }
        }.resume()
        semaphore.wait()
        if let error = downloadError { throw error }

        // Integrity check against the digest GitHub computed at upload time
        if let expected = release.sha256 {
            let data = try Data(contentsOf: dmgPath)
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw UpdateError.message("Il file scaricato è danneggiato (checksum non corrispondente).")
            }
        }

        // Mount, copy the app out, unmount
        let mountPoint = workDir.appendingPathComponent("mnt")
        try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen",
                                     "-mountpoint", mountPoint.path, dmgPath.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", "-force", mountPoint.path]) }

        let mountedApp = mountPoint.appendingPathComponent("WAYD.app")
        guard fm.fileExists(atPath: mountedApp.path) else {
            throw UpdateError.message("Il DMG non contiene WAYD.app.")
        }
        let newApp = workDir.appendingPathComponent("WAYD.app")
        try run("/usr/bin/ditto", [mountedApp.path, newApp.path])

        // Must be WAYD, and its signature intact
        guard Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.message("Il DMG non contiene una versione valida di WAYD.")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])

        return newApp
    }

    // A helper script waits for WAYD to quit, swaps the bundle (restoring the old
    // one if the copy fails) and relaunches the app.
    func launchReplacement(newApp: URL, destination: URL) throws {
        let script = """
        #!/bin/bash
        PID="$1"; NEW="$2"; DEST="$3"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
        BACKUP="$DEST.old-$$"
        mv "$DEST" "$BACKUP" || exit 1
        if ditto "$NEW" "$DEST"; then
            rm -rf "$BACKUP"
        else
            rm -rf "$DEST"
            mv "$BACKUP" "$DEST"
        fi
        open "$DEST"
        rm -rf "$(dirname "$NEW")"
        """
        let scriptURL = newApp.deletingLastPathComponent().appendingPathComponent("install.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptURL.path, String(ProcessInfo.processInfo.processIdentifier),
                             newApp.path, destination.path]
        try process.run()
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.message("\((tool as NSString).lastPathComponent) non riuscito: \(output)")
        }
        return output
    }
}

private struct GitHubRelease: Decodable {
    let tag_name: String
    let html_url: String
    let body: String?
    let assets: [GitHubAsset]
}

private struct GitHubAsset: Decodable {
    let name: String
    let browser_download_url: String
    let digest: String?
}
