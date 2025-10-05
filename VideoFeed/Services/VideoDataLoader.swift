//
//  VideoDataLoader.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import Foundation

// MARK: - Video Playlist

struct VideoPlaylist: Decodable {
    let videos: [URL]
}

enum APIEndpoint {
    case videoFeed
    
    var url: URL? {
        switch self {
        case .videoFeed:
            return URL(string: "https://cdn.dev.airxp.app/AgentVideos-HLS-Progressive/manifest.json")
        }
    }
}

enum VideoError: LocalizedError {
    case badURL
    case invalidResponse
    case badData
    
    var errorDescription: String? {
        switch self {
        case .badURL:
            return "Invalid URL provided"
        case .invalidResponse:
            return "Server returned an invalid response"
        case .badData:
            return "Unable to parse video data"
        }
    }
}

extension Collection {
    subscript (safe index: Index) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Video Data Loader

final class VideoDataLoader {
    func loadVideoPlaylist() async throws -> VideoPlaylist {
        guard let url = APIEndpoint.videoFeed.url else {
            throw VideoError.badURL
        }
        
        let (data, response) = try await URLSession.shared.data(from: url)
        
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw VideoError.invalidResponse
        }
        
        guard let playlist = try? JSONDecoder().decode(VideoPlaylist.self, from: data) else {
            throw VideoError.badData
        }
        
        return playlist
    }
}
