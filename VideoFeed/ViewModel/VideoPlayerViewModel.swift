//
//  VideoPlayerViewModel.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

//
//  VideoPlayerViewModel.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import Foundation
import UIKit
import AVFoundation
import Combine

// MARK: - Video Player Controller

final class VideoPlayerViewModel: ObservableObject {
    enum ScrollDirection {
        case forward
        case backward
        case none
    }

    let videoDataLoader = VideoDataLoader()
    let playerCacheService: PlayerCacheService

    @Published var videoList: [URL] = []
    @Published var isCurrentlyPlaying = false
    @Published var isUserTyping = false
    @Published var canScroll: Bool = true

    private var activeVideoIndex = 0
    private var lastScrollVelocity: CGFloat = 0
    private var lastScrollAcceleration: CGFloat = 0

    private var nextItemVisible = false
    private var previousItemVisible = false
    private var previousPlayer: AVQueuePlayer?
    private var currentPlayer: AVQueuePlayer?
    private var nextPlayer: AVQueuePlayer?
    private var areNeighborPlayersUpdated = false {
        didSet {
            if !areNeighborPlayersUpdated {
                updateNeighborPlayers()
            }
        }
    }

    private var readinessTimer: Timer?
    private var readinessSubscriptions = Set<AnyCancellable>()
    private var scrollStartTime: Date?
    private var scrollDirection: ScrollDirection = .none

    init() {
        let memoryManager = IntelligentMemoryManager()
        self.playerCacheService = PlayerCacheService(memoryManager: memoryManager)
        
        Task { await loadVideos() }
    }
    
    deinit {
        readinessTimer?.invalidate()
        readinessSubscriptions.forEach { $0.cancel() }
        readinessSubscriptions.removeAll()
    }

    private func loadVideos() async {
        do {
            let playlist = try await videoDataLoader.loadVideoPlaylist()
            await MainActor.run {
                self.videoList = playlist.videos
            }
        } catch {
            print("Manifest error:", error)
        }
    }

    func handleScroll(_ scrollView: UIScrollView, cellHeight: CGFloat) {
        let now = Date()
        
        let currentVelocity = scrollView.panGestureRecognizer.velocity(in: scrollView).y
        let currentAcceleration = currentVelocity - lastScrollVelocity
        lastScrollVelocity = currentVelocity
        lastScrollAcceleration = currentAcceleration
        
        playerCacheService.updateScrollBehavior(velocity: abs(currentVelocity), acceleration: abs(currentAcceleration))
        
        let currentDirection: ScrollDirection
        if scrollView.contentOffset.y > CGFloat(activeVideoIndex) * cellHeight + 50 {
            currentDirection = .forward
        } else if scrollView.contentOffset.y < CGFloat(activeVideoIndex) * cellHeight - 50 {
            currentDirection = .backward
        } else {
            currentDirection = .none
        }
        
        if currentDirection != scrollDirection {
            scrollDirection = currentDirection
            scrollStartTime = now
        }
        
        if let startTime = scrollStartTime, now.timeIntervalSince(startTime) > 0.3 {
            switch scrollDirection {
            case .forward:
                if !nextItemVisible {
                    nextItemVisible = true
                    currentPlayer?.pause()
                    nextPlayer?.play()
                }
            case .backward:
                if !previousItemVisible {
                    previousItemVisible = true
                    currentPlayer?.pause()
                    previousPlayer?.play()
                }
            case .none:
                if nextItemVisible || previousItemVisible {
                    currentPlayer?.play()
                    previousPlayer?.pause()
                    nextPlayer?.pause()
                    nextItemVisible = false
                    previousItemVisible = false
                }
            }
        }
    }

    func scrollEnded(at index: Int, direction: ScrollDirection) {
        activeVideoIndex = index
        nextItemVisible = false
        previousItemVisible = false
        areNeighborPlayersUpdated = false
        updateNeighborPlayers()

        currentPlayer?.play()
        previousPlayer?.pause()
        nextPlayer?.pause()

        if direction == .none ||
            (direction == .forward && activeVideoIndex >= videoList.count - 1) ||
            (direction == .backward && activeVideoIndex <= 0) {
            unlockScroll()
            return
        }

        let playerToCheck: AVQueuePlayer?
        if direction == .forward {
            playerToCheck = nextPlayer
        } else {
            playerToCheck = currentPlayer
        }

        if playerToCheck == nil {
            unlockScroll()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            self.canScroll = false
            self.checkReadinessWithTimeout(direction: direction)
        }
    }

    func updateNeighborPlayers() {
        guard !areNeighborPlayersUpdated else { return }
        
        let currentIndex = activeVideoIndex
        
        if let curURL = videoList[safe: currentIndex] {
            currentPlayer = playerCacheService.getPlayer(forIndex: currentIndex, withURL: curURL)
            currentPlayer?.play()
        } else {
            currentPlayer = nil
        }
        
        if let prevURL = videoList[safe: currentIndex - 1] {
            previousPlayer = playerCacheService.getPlayer(forIndex: currentIndex - 1, withURL: prevURL)
        } else {
            previousPlayer = nil
        }
        
        if let nextURL = videoList[safe: currentIndex + 1] {
            nextPlayer = playerCacheService.getPlayer(forIndex: currentIndex + 1, withURL: nextURL)
        } else {
            nextPlayer = nil
        }

        if currentIndex == 0, !videoList.isEmpty {
            areNeighborPlayersUpdated = (currentPlayer != nil) && (nextPlayer != nil)
        } else if currentIndex > 0, currentIndex < videoList.count - 1 {
            areNeighborPlayersUpdated = (previousPlayer != nil) && (currentPlayer != nil) && (nextPlayer != nil)
        } else if currentIndex == videoList.count - 1 {
            areNeighborPlayersUpdated = (previousPlayer != nil) && (currentPlayer != nil)
        }
    }

    func playCurrentVideo() {
        currentPlayer?.play()
    }

    func pauseCurrentVideo() {
        currentPlayer?.pause()
    }

    func togglePlayback() {
        isCurrentlyPlaying ? pauseCurrentVideo() : playCurrentVideo()
        isCurrentlyPlaying.toggle()
    }

    private func checkReadinessWithTimeout(direction: ScrollDirection) {
        guard !canScroll else {
            readinessTimer?.invalidate()
            return
        }
        
        let playerToCheck: AVQueuePlayer? = (direction == .forward) ? nextPlayer : currentPlayer
        
        guard let player = playerToCheck else {
            unlockScroll()
            return
        }
        
        if player.currentItem == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self = self else { return }
                if !self.canScroll {
                    self.checkReadinessWithTimeout(direction: direction)
                }
            }
            return
        }
        
        guard let item = player.currentItem else {
            unlockScroll()
            return
        }

        readinessSubscriptions.forEach {
            $0.cancel()
        }
        readinessSubscriptions.removeAll()

        let statusPub = item.publisher(for: \.status).removeDuplicates()
        let keepUpPub = item.publisher(for: \.isPlaybackLikelyToKeepUp).removeDuplicates()

        statusPub.combineLatest(keepUpPub)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status, keepUp in
                guard let self else { return }
                if status == .readyToPlay && keepUp {
                    self.unlockScroll()
                }
            }
            .store(in: &readinessSubscriptions)
        
        readinessTimer?.invalidate()
        readinessTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            self?.unlockScroll()
        }
    }

    private func unlockScroll() {
        canScroll = true
        readinessTimer?.invalidate()
        readinessSubscriptions.forEach { $0.cancel() }
        readinessSubscriptions.removeAll()
    }
    
    func clearPlayerCache() {
        playerCacheService.clearAllCache()
    }
}
