import Foundation

struct ApiPathInfo: Codable {
    let path: String
    let minVersion: Int
    let maxVersion: Int
}

enum LibraryScope: String, CaseIterable {
    case all = "all"
    case personal = "personal"

    var displayName: String {
        switch self {
        case .all: return "전체 라이브러리"
        case .personal: return "개인 라이브러리"
        }
    }
}

enum TranscodeQuality: String, CaseIterable {
    case original = "original"
    case high = "320"
    case medium = "192"
    case low = "128"

    var displayName: String {
        switch self {
        case .original: return "원본 (무손실/직접 스트림)"
        case .high: return "높음 (MP3 320 kbps)"
        case .medium: return "중간 (MP3 192 kbps)"
        case .low: return "낮음 (MP3 128 kbps)"
        }
    }

    var bitrate: Int? {
        switch self {
        case .original: return nil
        case .high: return 320000
        case .medium: return 192000
        case .low: return 128000
        }
    }
}

enum RepeatMode: Int, CaseIterable {
    case off = 0
    case all = 1
    case one = 2

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var label: String {
        switch self {
        case .off: return "반복 끔"
        case .all: return "전체 반복"
        case .one: return "한 곡 반복"
        }
    }
}

struct SongItem: Identifiable, Equatable {
    let id: String
    let title: String
    let type: String
    let path: String
    let artist: String
    let album: String
    let albumArtist: String
    let composer: String
    let genre: String
    let year: Int
    let track: Int
    let disc: Int
    let duration: Int
    let bitrate: Int
    let frequency: Int
    let channel: Int
    let fileSize: Int64
    var rating: Int
    let streamUrl: String?
    let isRadio: Bool

    var formattedDuration: String {
        guard duration > 0 else { return "--:--" }
        let mins = duration / 60
        let secs = duration % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var fileExtension: String {
        let ext = (path as NSString).pathExtension.lowercased()
        return ext.isEmpty ? "mp3" : ext
    }

    static func == (lhs: SongItem, rhs: SongItem) -> Bool {
        return lhs.id == rhs.id && lhs.title == rhs.title && lhs.streamUrl == rhs.streamUrl
    }
}

struct AlbumItem: Identifiable {
    var id: String { "\(name)|\(albumArtist)|\(year)" }
    let name: String
    let albumArtist: String
    let displayArtist: String
    let year: Int
    let avgRating: Double
}

struct ArtistItem: Identifiable {
    var id: String { name }
    let name: String
    let avgRating: Double
}

struct ComposerItem: Identifiable {
    var id: String { name }
    let name: String
    let avgRating: Double
}

struct GenreItem: Identifiable {
    var id: String { name }
    let name: String
    let avgRating: Double
}

struct FolderItem: Identifiable {
    let id: String
    let name: String
    let path: String
    let isDir: Bool
    let song: SongItem?
}

struct PlaylistItem: Identifiable {
    let id: String
    let name: String
    let library: String
    let type: String

    var isSmart: Bool {
        return type.lowercased() != "normal"
    }

    var isPersonal: Bool {
        return library.lowercased() == "personal"
    }
}

struct PinItem: Identifiable {
    let id: String
    let name: String
    let type: String
    let criteria: [String: String]
}

enum SidebarSection: Hashable {
    case home
    case random100
    case songs
    case albums
    case recentAlbums
    case artists
    case composers
    case genres
    case folders
    case playlists
    case radio
    case search(String)

    var title: String {
        switch self {
        case .home: return "홈 (내 핀)"
        case .random100: return "무작위 100곡"
        case .songs: return "모든 곡"
        case .albums: return "앨범"
        case .recentAlbums: return "최근 추가된 앨범"
        case .artists: return "아티스트"
        case .composers: return "작곡가"
        case .genres: return "장르"
        case .folders: return "폴더"
        case .playlists: return "재생목록"
        case .radio: return "라디오"
        case .search(let q): return "검색: \(q)"
        }
    }
}
