import Cocoa
import Foundation

enum SynologyError: LocalizedError {
    case invalidURL
    case networkError(Error)
    case invalidResponse
    case apiError(code: Int, message: String)
    case otpRequired
    case quickConnectFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "유효하지 않은 서버 주소입니다."
        case .networkError(let err):
            return "네트워크 오류: \(err.localizedDescription)"
        case .invalidResponse:
            return "서버 응답을 해석할 수 없습니다."
        case .apiError(_, let message):
            return message
        case .otpRequired:
            return "2단계 인증(OTP) 코드가 필요합니다."
        case .quickConnectFailed(let msg):
            return "QuickConnect 연결 실패: \(msg)"
        }
    }
}

final class SynologyAPI: NSObject, URLSessionDelegate {
    static let shared = SynologyAPI()

    private(set) var baseURL: String = ""
    private(set) var sid: String = ""
    private(set) var account: String = ""
    private(set) var knownAPIs: [String: ApiPathInfo] = [:]
    private(set) var serverVersionString: String = ""
    var trustSelfSigned: Bool = false

    var libraryScope: LibraryScope = KeychainHelper.loadLibraryScope() {
        didSet { KeychainHelper.saveLibraryScope(libraryScope) }
    }

    var transcodeQuality: TranscodeQuality = KeychainHelper.loadTranscodeQuality() {
        didSet { KeychainHelper.saveTranscodeQuality(transcodeQuality) }
    }

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private let imageCache = NSCache<NSString, NSImage>()

    private override init() {
        super.init()
        imageCache.countLimit = 400
    }

    // MARK: - SSL Trust Delegate
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if trustSelfSigned,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    // MARK: - Connection & Authentication

    func connectAndLogin(
        hostInput: String,
        portInput: String,
        useHTTPS: Bool,
        trustSelfSigned: Bool,
        account: String,
        password: String,
        otpCode: String?,
        completion: @escaping (Result<Void, SynologyError>) -> Void
    ) {
        self.trustSelfSigned = trustSelfSigned
        let trimmed = hostInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(.invalidURL))
            return
        }

        resolveBaseURL(hostInput: trimmed, portInput: portInput, useHTTPS: useHTTPS) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                DispatchQueue.main.async { completion(.failure(err)) }
            case .success(let resolvedBase):
                self.baseURL = resolvedBase
                self.queryAPIInfo { infoResult in
                    switch infoResult {
                    case .failure(let err):
                        DispatchQueue.main.async { completion(.failure(err)) }
                    case .success:
                        self.performLogin(account: account, password: password, otpCode: otpCode) { loginResult in
                            switch loginResult {
                            case .failure(let err):
                                DispatchQueue.main.async { completion(.failure(err)) }
                            case .success:
                                self.account = account
                                self.fetchAudioStationInfo { _ in
                                    DispatchQueue.main.async { completion(.success(())) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func resolveBaseURL(
        hostInput: String,
        portInput: String,
        useHTTPS: Bool,
        completion: @escaping (Result<String, SynologyError>) -> Void
    ) {
        // Explicit URL
        if hostInput.lowercased().hasPrefix("http://") || hostInput.lowercased().hasPrefix("https://") {
            var normalized = hostInput
            while normalized.hasSuffix("/") { normalized.removeLast() }
            completion(.success(normalized))
            return
        }

        // QuickConnect ID heuristic: no dots, no colons, no slashes
        if !hostInput.contains(".") && !hostInput.contains(":") && !hostInput.contains("/") && hostInput.lowercased() != "localhost" {
            resolveQuickConnect(qcId: hostInput, useHTTPS: useHTTPS, completion: completion)
            return
        }

        let scheme = useHTTPS ? "https" : "http"
        let trimmedPort = portInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultPort = useHTTPS ? "5001" : "5000"
        let portPart: String
        if hostInput.contains(":") {
            portPart = ""
        } else {
            portPart = ":\(trimmedPort.isEmpty ? defaultPort : trimmedPort)"
        }
        completion(.success("\(scheme)://\(hostInput)\(portPart)"))
    }

    private func resolveQuickConnect(
        qcId: String,
        useHTTPS: Bool,
        completion: @escaping (Result<String, SynologyError>) -> Void
    ) {
        guard let url = URL(string: "https://global.quickconnect.to/Serv.php") else {
            completion(.failure(.invalidURL))
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "version": 1,
            "command": "get_server_info",
            "id": "dsm_portal_https",
            "serverID": qcId,
            "stop_when_error": false,
            "platform": "android"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload, options: [])

        session.dataTask(with: req) { data, _, error in
            if let error = error {
                completion(.failure(.networkError(error)))
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(.quickConnectFailed("서버 정보를 가져오지 못했습니다.")))
                return
            }
            if let errno = json["errno"] as? Int, errno != 0 {
                completion(.failure(.quickConnectFailed("QuickConnect ID를 찾을 수 없습니다 (코드 \(errno)).")))
                return
            }

            var candidates: [String] = []
            let scheme = useHTTPS ? "https" : "http"
            let port = (json["service"] as? [String: Any])?["port"] as? Int ?? (useHTTPS ? 5001 : 5000)

            if let server = json["server"] as? [String: Any] {
                if let fqdn = server["fqdn"] as? String, !fqdn.isEmpty, fqdn != "NULL" {
                    candidates.append("\(scheme)://\(fqdn):\(port)")
                }
                if let ddns = server["ddns"] as? String, !ddns.isEmpty, ddns != "NULL" {
                    candidates.append("\(scheme)://\(ddns):\(port)")
                }
                if let ext = server["external"] as? [String: Any], let ip = ext["ip"] as? String, !ip.isEmpty {
                    let extPort = (json["service"] as? [String: Any])?["ext_port"] as? Int ?? port
                    candidates.append("\(scheme)://\(ip):\(extPort)")
                }
                if let ifaces = server["interface"] as? [[String: Any]] {
                    for iface in ifaces {
                        if let ip = iface["ip"] as? String, !ip.isEmpty {
                            candidates.append("\(scheme)://\(ip):\(port)")
                        }
                    }
                }
            }
            if let relay = (json["service"] as? [String: Any])?["relay_dn"] as? String, !relay.isEmpty {
                let relayPort = (json["service"] as? [String: Any])?["relay_port"] as? Int ?? 443
                candidates.append("https://\(relay):\(relayPort)")
            }

            guard let first = candidates.first else {
                completion(.failure(.quickConnectFailed("연결 가능한 주소를 찾지 못했습니다.")))
                return
            }
            self.pickFirstReachableURL(candidates: candidates, index: 0, fallback: first, completion: completion)
        }.resume()
    }

    private func pickFirstReachableURL(
        candidates: [String],
        index: Int,
        fallback: String,
        completion: @escaping (Result<String, SynologyError>) -> Void
    ) {
        if index >= candidates.count {
            completion(.success(fallback))
            return
        }
        let candidate = candidates[index]
        guard let url = URL(string: "\(candidate)/webapi/query.cgi?api=SYNO.API.Info&method=query&version=1&query=SYNO.API.Auth") else {
            pickFirstReachableURL(candidates: candidates, index: index + 1, fallback: fallback, completion: completion)
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.5
        session.dataTask(with: req) { data, _, error in
            if error == nil, let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (json["success"] as? Bool) == true {
                completion(.success(candidate))
            } else {
                self.pickFirstReachableURL(candidates: candidates, index: index + 1, fallback: fallback, completion: completion)
            }
        }.resume()
    }

    private func queryAPIInfo(completion: @escaping (Result<Void, SynologyError>) -> Void) {
        let params: [String: String] = [
            "api": "SYNO.API.Info",
            "method": "query",
            "version": "1",
            "query": "all"
        ]
        requestJSON(path: "query.cgi", params: params) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                completion(.failure(err))
            case .success(let json):
                guard let data = json["data"] as? [String: [String: Any]] else {
                    completion(.failure(.invalidResponse))
                    return
                }
                var apis: [String: ApiPathInfo] = [:]
                for (name, dict) in data {
                    if let path = dict["path"] as? String {
                        let minV = dict["minVersion"] as? Int ?? 1
                        let maxV = dict["maxVersion"] as? Int ?? 1
                        apis[name] = ApiPathInfo(path: path, minVersion: minV, maxVersion: maxV)
                    }
                }
                self.knownAPIs = apis
                if apis["SYNO.AudioStation.Info"] == nil {
                    completion(.failure(.apiError(code: -1, message: "NAS에 Audio Station 패키지가 설치되어 있지 않거나 비활성화되어 있습니다.")))
                    return
                }
                completion(.success(()))
            }
        }
    }

    private func performLogin(
        account: String,
        password: String,
        otpCode: String?,
        completion: @escaping (Result<Void, SynologyError>) -> Void
    ) {
        let authInfo = knownAPIs["SYNO.API.Auth"] ?? ApiPathInfo(path: "auth.cgi", minVersion: 1, maxVersion: 3)
        let version = min(max(authInfo.minVersion, 3), authInfo.maxVersion)
        var params: [String: String] = [
            "api": "SYNO.API.Auth",
            "method": "login",
            "version": "\(version)",
            "account": account,
            "passwd": password,
            "session": "AudioStation",
            "format": "sid"
        ]
        if let otp = otpCode, !otp.isEmpty {
            params["otp_code"] = otp
        }
        requestJSON(path: authInfo.path, params: params, method: "POST") { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                if case .apiError(let code, _) = err, (code == 403 || code == 406) {
                    completion(.failure(.otpRequired))
                } else {
                    completion(.failure(err))
                }
            case .success(let json):
                guard let data = json["data"] as? [String: Any],
                      let sid = data["sid"] as? String, !sid.isEmpty else {
                    completion(.failure(.invalidResponse))
                    return
                }
                self.sid = sid
                completion(.success(()))
            }
        }
    }

    func logout(completion: (() -> Void)? = nil) {
        guard !sid.isEmpty, let authInfo = knownAPIs["SYNO.API.Auth"] else {
            sid = ""
            completion?()
            return
        }
        let params: [String: String] = [
            "api": "SYNO.API.Auth",
            "method": "logout",
            "version": "1",
            "session": "AudioStation",
            "_sid": sid
        ]
        requestJSON(path: authInfo.path, params: params) { [weak self] _ in
            self?.sid = ""
            DispatchQueue.main.async { completion?() }
        }
    }

    private func fetchAudioStationInfo(completion: @escaping (Result<Void, SynologyError>) -> Void) {
        guard let info = knownAPIs["SYNO.AudioStation.Info"] else {
            completion(.success(()))
            return
        }
        let ver = min(info.maxVersion, 2)
        requestJSON(path: info.path, params: [
            "api": "SYNO.AudioStation.Info",
            "method": "getinfo",
            "version": "\(ver)",
            "_sid": sid
        ]) { [weak self] result in
            if case .success(let json) = result,
               let data = json["data"] as? [String: Any],
               let vs = data["version_string"] as? String {
                self?.serverVersionString = vs
            }
            completion(.success(()))
        }
    }

    // MARK: - AudioStation Browsing APIs

    func fetchPins(completion: @escaping (Result<[PinItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Pin"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Pin",
            "method": "list",
            "version": "1",
            "offset": "0",
            "limit": "-1",
            "_sid": sid
        ]) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let list = ((json["data"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
                    let items: [PinItem] = list.compactMap { d in
                        guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
                        let type = d["type"] as? String ?? ""
                        var criteria: [String: String] = [:]
                        if let crit = d["criteria"] as? [String: Any] {
                            for (k, v) in crit { criteria[k] = "\(v)" }
                        }
                        return PinItem(id: id, name: name, type: type, criteria: criteria)
                    }
                    completion(.success(items))
                }
            }
        }
    }

    func fetchAlbums(
        offset: Int = 0,
        limit: Int = 500,
        sortBy: String? = nil,
        sortDirection: String? = nil,
        artist: String? = nil,
        genre: String? = nil,
        composer: String? = nil,
        filter: String? = nil,
        completion: @escaping (Result<[AlbumItem], SynologyError>) -> Void
    ) {
        guard let api = knownAPIs["SYNO.AudioStation.Album"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        var params: [String: String] = [
            "api": "SYNO.AudioStation.Album",
            "method": "list",
            "version": "\(min(api.maxVersion, 3))",
            "offset": "\(offset)",
            "limit": "\(limit)",
            "library": libraryScope.rawValue,
            "additional": "avg_rating",
            "_sid": sid
        ]
        if let sb = sortBy { params["sort_by"] = sb }
        if let sd = sortDirection { params["sort_direction"] = sd }
        if let a = artist { params["artist"] = a }
        if let g = genre { params["genre"] = g }
        if let c = composer { params["composer"] = c }
        if let f = filter, !f.isEmpty { params["filter"] = f }

        requestJSON(path: api.path, params: params) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let albums = ((json["data"] as? [String: Any])?["albums"] as? [[String: Any]]) ?? []
                    let mapped = albums.map { d -> AlbumItem in
                        let name = d["name"] as? String ?? "알 수 없는 앨범"
                        let albumArtist = d["album_artist"] as? String ?? ""
                        let displayArtist = d["display_artist"] as? String ?? (albumArtist.isEmpty ? "알 수 없는 아티스트" : albumArtist)
                        let year = d["year"] as? Int ?? 0
                        let rating = (d["additional"] as? [String: Any])?["avg_rating"] as? Double ?? 0
                        return AlbumItem(name: name, albumArtist: albumArtist, displayArtist: displayArtist, year: year, avgRating: rating)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchArtists(offset: Int = 0, limit: Int = 500, genre: String? = nil, completion: @escaping (Result<[ArtistItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Artist"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        var params: [String: String] = [
            "api": "SYNO.AudioStation.Artist",
            "method": "list",
            "version": "\(min(api.maxVersion, 4))",
            "offset": "\(offset)",
            "limit": "\(limit)",
            "library": libraryScope.rawValue,
            "additional": "avg_rating",
            "_sid": sid
        ]
        if let g = genre { params["genre"] = g }

        requestJSON(path: api.path, params: params) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let list = ((json["data"] as? [String: Any])?["artists"] as? [[String: Any]]) ?? []
                    let mapped = list.compactMap { d -> ArtistItem? in
                        guard let name = d["name"] as? String else { return nil }
                        let rating = (d["additional"] as? [String: Any])?["avg_rating"] as? Double ?? 0
                        return ArtistItem(name: name, avgRating: rating)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchComposers(offset: Int = 0, limit: Int = 500, completion: @escaping (Result<[ComposerItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Composer"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Composer",
            "method": "list",
            "version": "\(min(api.maxVersion, 2))",
            "offset": "\(offset)",
            "limit": "\(limit)",
            "library": libraryScope.rawValue,
            "additional": "avg_rating",
            "_sid": sid
        ]) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let list = ((json["data"] as? [String: Any])?["composers"] as? [[String: Any]]) ?? []
                    let mapped = list.compactMap { d -> ComposerItem? in
                        guard let name = d["name"] as? String else { return nil }
                        let rating = (d["additional"] as? [String: Any])?["avg_rating"] as? Double ?? 0
                        return ComposerItem(name: name, avgRating: rating)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchGenres(offset: Int = 0, limit: Int = 500, completion: @escaping (Result<[GenreItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Genre"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Genre",
            "method": "list",
            "version": "\(min(api.maxVersion, 3))",
            "offset": "\(offset)",
            "limit": "\(limit)",
            "library": libraryScope.rawValue,
            "additional": "avg_rating",
            "_sid": sid
        ]) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let list = ((json["data"] as? [String: Any])?["genres"] as? [[String: Any]]) ?? []
                    let mapped = list.compactMap { d -> GenreItem? in
                        guard let name = d["name"] as? String else { return nil }
                        let rating = (d["additional"] as? [String: Any])?["avg_rating"] as? Double ?? 0
                        return GenreItem(name: name, avgRating: rating)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchSongs(
        offset: Int = 0,
        limit: Int = 500,
        album: String? = nil,
        albumArtist: String? = nil,
        artist: String? = nil,
        genre: String? = nil,
        composer: String? = nil,
        sortBy: String? = nil,
        sortDirection: String? = nil,
        completion: @escaping (Result<[SongItem], SynologyError>) -> Void
    ) {
        guard let api = knownAPIs["SYNO.AudioStation.Song"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        var params: [String: String] = [
            "api": "SYNO.AudioStation.Song",
            "method": "list",
            "version": "\(min(api.maxVersion, 3))",
            "offset": "\(offset)",
            "limit": "\(limit)",
            "library": libraryScope.rawValue,
            "additional": "song_tag,song_audio,song_rating",
            "_sid": sid
        ]
        if let al = album { params["album"] = al }
        if let aa = albumArtist, !aa.isEmpty { params["album_artist"] = aa }
        if let ar = artist { params["artist"] = ar }
        if let g = genre { params["genre"] = g }
        if let c = composer { params["composer"] = c }
        if let sb = sortBy { params["sort_by"] = sb }
        if let sd = sortDirection { params["sort_direction"] = sd }

        requestJSON(path: api.path, params: params) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let songs = ((json["data"] as? [String: Any])?["songs"] as? [[String: Any]]) ?? []
                    completion(.success(songs.compactMap { self?.parseSong($0) }))
                }
            }
        }
    }

    func fetchRandom100(completion: @escaping (Result<[SongItem], SynologyError>) -> Void) {
        fetchSongs(offset: 0, limit: 100, sortBy: "random", completion: completion)
    }

    func searchSongs(query: String, completion: @escaping (Result<[SongItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Song"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        let params: [String: String] = [
            "api": "SYNO.AudioStation.Song",
            "method": "search",
            "version": "1",
            "offset": "0",
            "limit": "300",
            "library": libraryScope.rawValue,
            "title": query,
            "album": query,
            "artist": query,
            "genre": query,
            "composer": query,
            "additional": "song_tag,song_audio,song_rating",
            "_sid": sid
        ]
        requestJSON(path: api.path, params: params) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let songs = ((json["data"] as? [String: Any])?["songs"] as? [[String: Any]]) ?? []
                    completion(.success(songs.compactMap { self?.parseSong($0) }))
                }
            }
        }
    }

    func fetchFolderItems(folderId: String? = nil, completion: @escaping (Result<[FolderItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Folder"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        var params: [String: String] = [
            "api": "SYNO.AudioStation.Folder",
            "method": "list",
            "version": "\(min(api.maxVersion, 3))",
            "offset": "0",
            "limit": "1000",
            "library": libraryScope.rawValue,
            "additional": "song_tag,song_audio,song_rating",
            "_sid": sid
        ]
        if let fid = folderId, !fid.isEmpty {
            params["id"] = fid
        }
        if api.maxVersion >= 3 {
            params["recursive"] = "false"
        }

        requestJSON(path: api.path, params: params) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let items = ((json["data"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
                    let mapped: [FolderItem] = items.compactMap { d in
                        guard let id = d["id"] as? String else { return nil }
                        let title = d["title"] as? String ?? (d["name"] as? String ?? id)
                        let path = d["path"] as? String ?? ""
                        let isDir = (d["is_dir"] as? Bool) ?? ((d["type"] as? String) == "folder")
                        let song = isDir ? nil : self?.parseSong(d)
                        return FolderItem(id: id, name: title, path: path, isDir: isDir, song: song)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchPlaylists(completion: @escaping (Result<[PlaylistItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Playlist"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Playlist",
            "method": "list",
            "version": "\(min(api.maxVersion, 3))",
            "offset": "0",
            "limit": "500",
            "library": libraryScope.rawValue,
            "_sid": sid
        ]) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let lists = ((json["data"] as? [String: Any])?["playlists"] as? [[String: Any]]) ?? []
                    let mapped = lists.compactMap { d -> PlaylistItem? in
                        guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
                        let lib = d["library"] as? String ?? "personal"
                        let type = d["type"] as? String ?? "normal"
                        return PlaylistItem(id: id, name: name, library: lib, type: type)
                    }
                    completion(.success(mapped))
                }
            }
        }
    }

    func fetchPlaylistSongs(playlistId: String, completion: @escaping (Result<[SongItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Playlist"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Playlist",
            "method": "getinfo",
            "version": "\(min(api.maxVersion, 3))",
            "id": playlistId,
            "songs_offset": "0",
            "songs_limit": "1000",
            "library": libraryScope.rawValue,
            "additional": "songs,songs_song_tag,songs_song_audio,songs_song_rating",
            "_sid": sid
        ]) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let playlists = ((json["data"] as? [String: Any])?["playlists"] as? [[String: Any]]) ?? []
                    let songs = ((playlists.first?["additional"] as? [String: Any])?["songs"] as? [[String: Any]]) ?? []
                    completion(.success(songs.compactMap { self?.parseSong($0) }))
                }
            }
        }
    }

    func fetchRadios(container: String? = nil, completion: @escaping (Result<[SongItem], SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Radio"] else {
            DispatchQueue.main.async { completion(.success([])) }
            return
        }
        var params: [String: String] = [
            "api": "SYNO.AudioStation.Radio",
            "method": "list",
            "version": "\(min(api.maxVersion, 2))",
            "offset": "0",
            "limit": "200",
            "library": libraryScope.rawValue,
            "additional": "song_tag,song_audio",
            "_sid": sid
        ]
        if let c = container, !c.isEmpty {
            params["container"] = c
        }
        requestJSON(path: api.path, params: params) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success(let json):
                    let radios = ((json["data"] as? [String: Any])?["radios"] as? [[String: Any]]) ?? []
                    let mapped: [SongItem] = radios.compactMap { d in
                        guard let id = d["id"] as? String else { return nil }
                        let title = d["title"] as? String ?? "라디오"
                        let desc = d["desc"] as? String ?? ""
                        let urlStr = d["url"] as? String ?? ""
                        return SongItem(
                            id: id,
                            title: title,
                            type: "radio",
                            path: urlStr,
                            artist: desc.isEmpty ? "인터넷 라디오" : desc,
                            album: "라디오",
                            albumArtist: "",
                            composer: "",
                            genre: "Radio",
                            year: 0,
                            track: 0,
                            disc: 0,
                            duration: 0,
                            bitrate: 0,
                            frequency: 0,
                            channel: 2,
                            fileSize: 0,
                            rating: 0,
                            streamUrl: urlStr,
                            isRadio: true
                        )
                    }
                    _ = self
                    completion(.success(mapped))
                }
            }
        }
    }

    func setRating(songId: String, rating: Int, completion: @escaping (Result<Void, SynologyError>) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.Song"] else {
            DispatchQueue.main.async { completion(.success(())) }
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.Song",
            "method": "setrating",
            "version": "2",
            "id": songId,
            "rating": "\(max(0, min(5, rating)))",
            "_sid": sid
        ], method: "POST") { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let err): completion(.failure(err))
                case .success: completion(.success(()))
                }
            }
        }
    }

    func fetchLyrics(song: SongItem, completion: @escaping (LyricsResult?) -> Void) {
        if let api = knownAPIs["SYNO.AudioStation.Lyrics"] {
            requestJSON(path: api.path, params: [
                "api": "SYNO.AudioStation.Lyrics",
                "method": "getlyrics",
                "version": "1",
                "id": song.id,
                "_sid": sid
            ]) { [weak self] result in
                if case .success(let json) = result,
                   let data = json["data"] as? [String: Any],
                   let lyrics = data["lyrics"] as? String,
                   !lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let parsed = LyricsParser.parse(lyrics, source: "NAS 가사")
                    DispatchQueue.main.async { completion(parsed) }
                    return
                }
                self?.searchOnlineLyrics(song: song, completion: completion)
            }
        } else {
            searchOnlineLyrics(song: song, completion: completion)
        }
    }

    private func searchOnlineLyrics(song: SongItem, completion: @escaping (LyricsResult?) -> Void) {
        guard let api = knownAPIs["SYNO.AudioStation.LyricsSearch"] else {
            fetchLrclibLyrics(song: song, completion: completion)
            return
        }
        requestJSON(path: api.path, params: [
            "api": "SYNO.AudioStation.LyricsSearch",
            "method": "searchlyrics",
            "version": "1",
            "artist": song.artist,
            "title": song.title,
            "limit": "1",
            "additional": "full_lyrics",
            "_sid": sid
        ]) { [weak self] result in
            if case .success(let json) = result,
               let data = json["data"] as? [String: Any],
               let list = data["lyrics"] as? [[String: Any]],
               let first = list.first,
               let text = first["additional"] as? [String: Any],
               let full = text["full_lyrics"] as? String,
               !full.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let parsed = LyricsParser.parse(full, source: "Audio Station 검색")
                DispatchQueue.main.async { completion(parsed) }
                return
            }
            self?.fetchLrclibLyrics(song: song, completion: completion)
        }
    }

    private func fetchLrclibLyrics(song: SongItem, completion: @escaping (LyricsResult?) -> Void) {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "artist_name", value: song.artist),
            URLQueryItem(name: "track_name", value: song.title)
        ]
        if !song.album.isEmpty && song.album != "알 수 없는 앨범" {
            items.append(URLQueryItem(name: "album_name", value: song.album))
        }
        if song.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: "\(song.duration)"))
        }
        comps?.queryItems = items

        guard let url = comps?.url else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        var req = URLRequest(url: url)
        req.setValue("DSAudioMac/3.15.4", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200,
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let parsed = self?.parseLrclibItem(json) {
                DispatchQueue.main.async { completion(parsed) }
                return
            }
            self?.searchLrclibLyrics(song: song, completion: completion)
        }.resume()
    }

    private func searchLrclibLyrics(song: SongItem, completion: @escaping (LyricsResult?) -> Void) {
        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: "\(song.artist) \(song.title)")
        ]
        guard let url = comps?.url else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue("DSAudioMac/3.15.4", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = arr.first,
                  let parsed = self?.parseLrclibItem(first) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(parsed) }
        }.resume()
    }

    private func parseLrclibItem(_ dict: [String: Any]) -> LyricsResult? {
        if let synced = dict["syncedLyrics"] as? String,
           !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LyricsParser.parse(synced, source: "LRCLIB 싱크 가사")
        }
        if let plain = dict["plainLyrics"] as? String,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LyricsParser.parse(plain, source: "LRCLIB 가사")
        }
        return nil
    }

    // MARK: - Stream & Cover URLs

    func streamURL(for song: SongItem) -> URL? {
        if song.isRadio, let raw = song.streamUrl, !raw.isEmpty {
            if let direct = URL(string: raw), direct.scheme?.hasPrefix("http") == true {
                return direct
            }
        }
        guard let api = knownAPIs["SYNO.AudioStation.Stream"] else { return nil }
        var comps = URLComponents(string: "\(baseURL)/webapi/\(api.path)")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "api", value: "SYNO.AudioStation.Stream"),
            URLQueryItem(name: "version", value: "1"),
            URLQueryItem(name: "id", value: song.id),
            URLQueryItem(name: "_sid", value: sid)
        ]

        // AVPlayer on macOS 10.15 natively plays MP3, AAC/M4A, ALAC, WAV, AIFF, FLAC.
        // Transcode when user selects MP3 bitrate or when format is unsupported natively (e.g. OGG/WMA/APE/DSD).
        let nativeFormats: Set<String> = ["mp3", "m4a", "aac", "alac", "wav", "aiff", "aif", "flac", "mp4"]
        let needsTranscode = !nativeFormats.contains(song.fileExtension) || transcodeQuality.bitrate != nil

        if needsTranscode {
            let bitrate = transcodeQuality.bitrate ?? 320000
            items.append(URLQueryItem(name: "method", value: "transcode"))
            items.append(URLQueryItem(name: "format", value: "mp3"))
            items.append(URLQueryItem(name: "bitrate", value: "\(bitrate)"))
            items.append(URLQueryItem(name: "ext", value: ".mp3"))
        } else {
            items.append(URLQueryItem(name: "method", value: "stream"))
            items.append(URLQueryItem(name: "ext", value: ".\(song.fileExtension)"))
        }

        comps?.queryItems = items
        return comps?.url
    }

    func songCoverURL(songId: String) -> URL? {
        guard !songId.isEmpty, let api = knownAPIs["SYNO.AudioStation.Cover"] else { return nil }
        var comps = URLComponents(string: "\(baseURL)/webapi/\(api.path)")
        comps?.queryItems = [
            URLQueryItem(name: "api", value: "SYNO.AudioStation.Cover"),
            URLQueryItem(name: "method", value: "getsongcover"),
            URLQueryItem(name: "version", value: "1"),
            URLQueryItem(name: "id", value: songId),
            URLQueryItem(name: "_sid", value: sid)
        ]
        return comps?.url
    }

    func albumCoverURL(albumName: String, albumArtist: String) -> URL? {
        guard !albumName.isEmpty, let api = knownAPIs["SYNO.AudioStation.Cover"] else { return nil }
        var comps = URLComponents(string: "\(baseURL)/webapi/\(api.path)")
        var items = [
            URLQueryItem(name: "api", value: "SYNO.AudioStation.Cover"),
            URLQueryItem(name: "method", value: "getcover"),
            URLQueryItem(name: "version", value: "\(min(api.maxVersion, 3))"),
            URLQueryItem(name: "album_name", value: albumName),
            URLQueryItem(name: "library", value: libraryScope.rawValue),
            URLQueryItem(name: "_sid", value: sid)
        ]
        if !albumArtist.isEmpty {
            items.append(URLQueryItem(name: "album_artist_name", value: albumArtist))
        }
        comps?.queryItems = items
        return comps?.url
    }

    func loadImage(url: URL?, completion: @escaping (NSImage?) -> Void) {
        guard let url = url else {
            completion(nil)
            return
        }
        let cacheKey = url.absoluteString as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            completion(cached)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let data = data,
                  let mime = (response as? HTTPURLResponse)?.mimeType,
                  mime.hasPrefix("image"),
                  let img = NSImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self?.imageCache.setObject(img, forKey: cacheKey)
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }

    // MARK: - Helpers

    private func parseSong(_ d: [String: Any]) -> SongItem? {
        guard let id = d["id"] as? String else { return nil }
        let title = d["title"] as? String ?? "제목 없음"
        let type = d["type"] as? String ?? "file"
        let path = d["path"] as? String ?? ""
        let add = d["additional"] as? [String: Any] ?? [:]
        let tag = add["song_tag"] as? [String: Any] ?? [:]
        let audio = add["song_audio"] as? [String: Any] ?? [:]
        let ratingDict = add["song_rating"] as? [String: Any] ?? [:]

        return SongItem(
            id: id,
            title: title,
            type: type,
            path: path,
            artist: (tag["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "알 수 없는 아티스트",
            album: (tag["album"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "알 수 없는 앨범",
            albumArtist: tag["album_artist"] as? String ?? "",
            composer: tag["composer"] as? String ?? "",
            genre: tag["genre"] as? String ?? "",
            year: tag["year"] as? Int ?? 0,
            track: tag["track"] as? Int ?? 0,
            disc: tag["disc"] as? Int ?? 0,
            duration: audio["duration"] as? Int ?? 0,
            bitrate: audio["bitrate"] as? Int ?? 0,
            frequency: audio["frequency"] as? Int ?? 0,
            channel: audio["channel"] as? Int ?? 2,
            fileSize: (audio["filesize"] as? NSNumber)?.int64Value ?? 0,
            rating: ratingDict["rating"] as? Int ?? 0,
            streamUrl: nil,
            isRadio: false
        )
    }

    private func requestJSON(
        path: String,
        params: [String: String],
        method: String = "GET",
        completion: @escaping (Result<[String: Any], SynologyError>) -> Void
    ) {
        let endpoint = "\(baseURL)/webapi/\(path)"
        var request: URLRequest

        if method == "POST" {
            guard let url = URL(string: endpoint) else {
                completion(.failure(.invalidURL))
                return
            }
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            var comps = URLComponents()
            comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
            request.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        } else {
            var comps = URLComponents(string: endpoint)
            comps?.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
            guard let url = comps?.url else {
                completion(.failure(.invalidURL))
                return
            }
            request = URLRequest(url: url)
            request.httpMethod = "GET"
        }

        session.dataTask(with: request) { data, _, error in
            if let error = error {
                completion(.failure(.networkError(error)))
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(.invalidResponse))
                return
            }
            let success = json["success"] as? Bool ?? false
            if !success {
                let errObj = json["error"] as? [String: Any]
                let code = errObj?["code"] as? Int ?? -1
                completion(.failure(.apiError(code: code, message: Self.errorMessage(for: code))))
                return
            }
            completion(.success(json))
        }.resume()
    }

    private static func errorMessage(for code: Int) -> String {
        switch code {
        case 105: return "Audio Station 사용 권한이 없습니다 (105)."
        case 400: return "계정 또는 비밀번호가 올바르지 않습니다 (400)."
        case 401: return "계정이 비활성화되었습니다 (401)."
        case 402: return "권한이 거부되었습니다 (402)."
        case 403: return "2단계 인증(OTP) 코드가 필요합니다 (403)."
        case 404: return "2단계 인증(OTP) 코드가 올바르지 않습니다 (404)."
        case 406: return "2단계 인증이 강제되어 있습니다 (406)."
        case 407: return "로그인 시도 횟수 초과로 IP가 차단되었습니다 (407)."
        case 408, 409, 410: return "비밀번호가 만료되었거나 변경이 필요합니다 (\(code))."
        case 411: return "계정이 잠겨 있습니다 (411)."
        default: return "Synology API 오류 (코드 \(code))."
        }
    }
}
