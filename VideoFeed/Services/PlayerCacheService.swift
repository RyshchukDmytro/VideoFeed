//
//  PlayerCacheService.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

//
//  PlayerCacheService.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import Foundation
import AVFoundation

// MARK: - Player Cache Key

struct PlayerCacheKey: Hashable {
    let index: Int
    let url: URL
    
    init(index: Int, url: URL) {
        self.index = index
        self.url = url
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(index)
        hasher.combine(url.absoluteString)
    }
    
    static func == (lhs: PlayerCacheKey, rhs: PlayerCacheKey) -> Bool {
        return lhs.index == rhs.index && lhs.url.absoluteString == rhs.url.absoluteString
    }
}

// MARK: - Player Cache Service

final class PlayerCacheService {
    private var playerQueue: [AVQueuePlayer] = []
    private(set) var playerCache: [PlayerCacheKey: AVQueuePlayer] = [:]
    private var looperCache: [PlayerCacheKey: AVPlayerLooper] = [:]
    private(set) var activePlayers: [Int: AVQueuePlayer] = [:]
    private(set) var activeLoopers: [Int: AVPlayerLooper] = [:]
    
    private let memoryManager: IntelligentMemoryManager
    private var lastCleanupTime: Date = Date()
    private let minCleanupInterval: TimeInterval = 2.0
    
    let maxPlayers = 5
    let maxCacheSize = 10

    init(memoryManager: IntelligentMemoryManager) {
        self.memoryManager = memoryManager
        playerQueue = (0..<maxPlayers).map { _ in
            let player = AVQueuePlayer()
            player.automaticallyWaitsToMinimizeStalling = true
            return player
        }
    }

    func getPlayer(forIndex index: Int, withURL url: URL) -> AVQueuePlayer {
        let cacheKey = PlayerCacheKey(index: index, url: url)
        
        if let cachedPlayer = playerCache[cacheKey],
           cachedPlayer.currentItem != nil {
            return cachedPlayer
        }
        
        if let existingPlayer = activePlayers[index],
           existingPlayer.currentItem != nil {
            return existingPlayer
        }
        
        performIntelligentCleanupIfNeeded()
        
        guard !playerQueue.isEmpty else {
            let player = AVQueuePlayer()
            player.automaticallyWaitsToMinimizeStalling = false
            player.pause()
            player.removeAllItems()

            let asset = AVURLAsset(url: url)
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 0
            item.preferredPeakBitRate = 2_000_000

            player.replaceCurrentItem(with: item)
            
            let looper = AVPlayerLooper(player: player, templateItem: item)

            activePlayers[index] = player
            activeLoopers[index] = looper
            playerCache[cacheKey] = player
            looperCache[cacheKey] = looper
            
            memoryManager.updateMetrics(
                playerCount: activePlayers.count,
                cacheSize: playerCache.count
            )
            
            return player
        }
        
        let player = playerQueue.removeFirst()
        playerQueue.append(player)

        let indicesToRelease = activePlayers.compactMap { key, value in
            value == player ? key : nil
        }
        indicesToRelease.forEach { removePlayer(forIndex: $0) }
        
        player.pause()
        player.removeAllItems()

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 0
        item.preferredPeakBitRate = 2_000_000

        player.replaceCurrentItem(with: item)
        
        let looper = AVPlayerLooper(player: player, templateItem: item)

        activePlayers[index] = player
        activeLoopers[index] = looper
        playerCache[cacheKey] = player
        looperCache[cacheKey] = looper
        
        memoryManager.updateMetrics(
            playerCount: activePlayers.count,
            cacheSize: playerCache.count
        )
        
        return player
    }

    func removePlayer(forIndex index: Int) {
        if let player = activePlayers.removeValue(forKey: index) {
            player.pause()
            player.removeAllItems()
            
            if let keyToRemove = playerCache.first(where: { $0.value == player })?.key {
                playerCache.removeValue(forKey: keyToRemove)
                looperCache.removeValue(forKey: keyToRemove)
            }
        }
        activeLoopers[index] = nil
        
        memoryManager.updateMetrics(
            playerCount: activePlayers.count,
            cacheSize: playerCache.count
        )
    }
    
    func updateScrollBehavior(velocity: CGFloat, acceleration: CGFloat) {
        memoryManager.updateScrollBehavior(velocity, acceleration)
    }
    
    private func performIntelligentCleanupIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastCleanupTime) >= minCleanupInterval else { return }
        
        memoryManager.updateMetrics(
            playerCount: activePlayers.count,
            cacheSize: playerCache.count
        )
        
        guard memoryManager.shouldPerformCleanup() else { return }
        
        let strategy = memoryManager.getCleanupStrategy()
        performCleanupWithStrategy(strategy)
        
        lastCleanupTime = now
    }
    
    private func performCleanupWithStrategy(_ strategy: CleanupStrategy) {
        switch strategy {
        case .none:
            break
        case .gentle:
            performGentleCleanup()
        case .moderate:
            performModerateCleanup()
        case .aggressive:
            performAggressiveCleanup()
        case .emergency:
            performEmergencyCleanup()
        }
    }
    
    private func performGentleCleanup() {
        let inactiveKeys = playerCache.compactMap { key, player in
            !activePlayers.values.contains(player) ? key : nil
        }
        
        for key in inactiveKeys.prefix(2) {
            if let player = playerCache.removeValue(forKey: key) {
                player.pause()
                player.removeAllItems()
            }
            looperCache.removeValue(forKey: key)
        }
    }
    
    private func performModerateCleanup() {
        let inactiveKeys = playerCache.compactMap { key, player in
            !activePlayers.values.contains(player) ? key : nil
        }
        
        for key in inactiveKeys {
            if let player = playerCache.removeValue(forKey: key) {
                player.pause()
                player.removeAllItems()
            }
            looperCache.removeValue(forKey: key)
        }
        
        if playerCache.count > maxCacheSize {
            let oldestKeys = Array(playerCache.keys.prefix(playerCache.count - maxCacheSize))
            for key in oldestKeys {
                if let player = playerCache.removeValue(forKey: key) {
                    player.pause()
                    player.removeAllItems()
                }
                looperCache.removeValue(forKey: key)
            }
        }
    }
    
    private func performAggressiveCleanup() {
        let keepIndices = Set(activePlayers.keys)
        let keysToRemove = playerCache.compactMap { key, player in
            !keepIndices.contains(key.index) ? key : nil
        }
        
        for key in keysToRemove {
            if let player = playerCache.removeValue(forKey: key) {
                player.pause()
                player.removeAllItems()
            }
            looperCache.removeValue(forKey: key)
        }
    }
    
    private func performEmergencyCleanup() {
        let currentIndex = activePlayers.keys.first
        let keysToRemove = playerCache.compactMap { key, player in
            key.index != currentIndex ? key : nil
        }
        
        for key in keysToRemove {
            if let player = playerCache.removeValue(forKey: key) {
                player.pause()
                player.removeAllItems()
            }
            looperCache.removeValue(forKey: key)
        }
        
        for (index, player) in activePlayers {
            if index != currentIndex {
                player.pause()
                player.removeAllItems()
                activePlayers.removeValue(forKey: index)
                activeLoopers[index] = nil
            }
        }
    }
    
    func clearAllCache() {
        for (_, player) in playerCache {
            player.pause()
            player.removeAllItems()
        }
        playerCache.removeAll()
        looperCache.removeAll()
        
        for (_, player) in activePlayers {
            player.pause()
            player.removeAllItems()
        }
        activePlayers.removeAll()
        activeLoopers.removeAll()
    }
}
