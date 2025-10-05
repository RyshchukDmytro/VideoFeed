//
//  MemoryManagementService.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import Foundation
import Combine

// MARK: - Memory Management Types

enum MemoryPressureLevel {
    case low
    case medium
    case high
    case critical
}

enum UserScrollBehavior {
    case slow
    case normal
    case rapid
    case erratic
}

struct MemoryMetrics {
    let usedMemory: UInt64
    let availableMemory: UInt64
    let playerCount: Int
    let cacheSize: Int
    let pressureLevel: MemoryPressureLevel
}

// MARK: - Intelligent Memory Manager

final class IntelligentMemoryManager: ObservableObject {
    @Published var currentMemoryPressure: MemoryPressureLevel = .low
    @Published var userScrollBehavior: UserScrollBehavior = .normal
    
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var scrollBehaviorAnalyzer: ScrollBehaviorAnalyzer
    private var memoryMetrics: MemoryMetrics?
    private let metricsUpdateQueue = DispatchQueue(label: "metrics.update", qos: .utility)
    private var lastMetricsUpdate: Date = Date()
    private let minMetricsUpdateInterval: TimeInterval = 0.5
    
    init() {
        self.scrollBehaviorAnalyzer = ScrollBehaviorAnalyzer()
        setupMemoryPressureMonitoring()
    }
    
    deinit {
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
    }
    
    private func setupMemoryPressureMonitoring() {
        memoryPressureSource = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .main)
        memoryPressureSource?.setEventHandler { [weak self] in
            Task { @MainActor in
                await self?.handleMemoryPressure()
            }
        }
        memoryPressureSource?.resume()
    }
    
    @MainActor
    private func handleMemoryPressure() async {
        await updateMemoryMetrics()
    }
    
    private func updateMemoryMetrics() async {
        let memoryInfo = getMemoryInfo()
        let pressureLevel = calculateMemoryPressureLevel(memoryInfo)
        
        memoryMetrics = MemoryMetrics(
            usedMemory: memoryInfo.used,
            availableMemory: memoryInfo.available,
            playerCount: memoryMetrics?.playerCount ?? 0,
            cacheSize: memoryMetrics?.cacheSize ?? 0,
            pressureLevel: pressureLevel
        )
        
        currentMemoryPressure = pressureLevel
    }
    
    func updateMetrics(playerCount: Int, cacheSize: Int) {
        let now = Date()
        guard now.timeIntervalSince(lastMetricsUpdate) >= minMetricsUpdateInterval else { return }
        
        metricsUpdateQueue.async { [weak self] in
            guard let self = self else { return }
            
            self.lastMetricsUpdate = now
            self.memoryMetrics = MemoryMetrics(
                usedMemory: self.memoryMetrics?.usedMemory ?? 0,
                availableMemory: self.memoryMetrics?.availableMemory ?? 0,
                playerCount: playerCount,
                cacheSize: cacheSize,
                pressureLevel: self.currentMemoryPressure
            )
        }
    }
    
    private func getMemoryInfo() -> (used: UInt64, available: UInt64) {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size)/4
        
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        if kerr == KERN_SUCCESS {
            let usedMemory = UInt64(info.resident_size)
            let totalMemory = ProcessInfo.processInfo.physicalMemory
            let availableMemory = totalMemory - usedMemory
            return (used: usedMemory, available: availableMemory)
        }
        
        return (used: 0, available: ProcessInfo.processInfo.physicalMemory)
    }
    
    private func calculateMemoryPressureLevel(_ memoryInfo: (used: UInt64, available: UInt64)) -> MemoryPressureLevel {
        let totalMemory = ProcessInfo.processInfo.physicalMemory
        let usedPercentage = Double(memoryInfo.used) / Double(totalMemory)
        
        switch usedPercentage {
        case 0..<0.4:
            return .low
        case 0.4..<0.7:
            return .medium
        case 0.7..<0.9:
            return .high
        default:
            return .critical
        }
    }
    
    func updateScrollBehavior(_ scrollVelocity: CGFloat, _ scrollAcceleration: CGFloat) {
        userScrollBehavior = scrollBehaviorAnalyzer.analyzeScrollBehavior(
            velocity: scrollVelocity,
            acceleration: scrollAcceleration
        )
    }
    
    func shouldPerformCleanup() -> Bool {
        guard let metrics = memoryMetrics else { return false }
        
        let isMemoryCritical = metrics.usedMemory > metrics.availableMemory * 2
        let isCacheTooLarge = metrics.cacheSize > 50
        
        switch currentMemoryPressure {
        case .low:
            return isCacheTooLarge
        case .medium:
            return userScrollBehavior == .rapid || userScrollBehavior == .erratic || isMemoryCritical
        case .high:
            return true
        case .critical:
            return true
        }
    }

    func getCleanupStrategy() -> CleanupStrategy {
        guard let metrics = memoryMetrics else { return .gentle }
        
        let isMemoryCritical = metrics.usedMemory > metrics.availableMemory * 2
        let isCacheTooLarge = metrics.cacheSize > 50
        
        switch (currentMemoryPressure, userScrollBehavior) {
        case (.low, _):
            return isCacheTooLarge ? .gentle : .none
        case (.medium, .slow), (.medium, .normal):
            return isMemoryCritical ? .moderate : .gentle
        case (.medium, .rapid), (.medium, .erratic):
            return .moderate
        case (.high, .slow):
            return isMemoryCritical ? .aggressive : .moderate
        case (.high, _):
            return .aggressive
        case (.critical, _):
            return .emergency
        }
    }
}

// MARK: - Scroll Behavior Analyzer

final class ScrollBehaviorAnalyzer {
    private var velocityHistory: [CGFloat] = []
    private var accelerationHistory: [CGFloat] = []
    private let maxHistorySize = 10
    
    func analyzeScrollBehavior(velocity: CGFloat, acceleration: CGFloat) -> UserScrollBehavior {
        updateHistory(velocity: velocity, acceleration: acceleration)
        
        let avgVelocity = velocityHistory.reduce(0, +) / CGFloat(velocityHistory.count)
        let avgAcceleration = accelerationHistory.reduce(0, +) / CGFloat(accelerationHistory.count)
        let velocityVariance = calculateVariance(velocityHistory)
        let accelerationVariance = calculateVariance(accelerationHistory)
        
        if avgVelocity < 50 && velocityVariance < 100 && avgAcceleration < 20 {
            return .slow
        } else if avgVelocity > 200 && velocityVariance > 500 && avgAcceleration > 100 {
            return .rapid
        } else if velocityVariance > 1000 || accelerationVariance > 2000 {
            return .erratic
        } else {
            return .normal
        }
    }
    
    private func updateHistory(velocity: CGFloat, acceleration: CGFloat) {
        velocityHistory.append(abs(velocity))
        accelerationHistory.append(abs(acceleration))
        
        if velocityHistory.count > maxHistorySize {
            velocityHistory.removeFirst()
            accelerationHistory.removeFirst()
        }
    }
    
    private func calculateVariance(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / CGFloat(values.count)
        let squaredDiffs = values.map { pow($0 - mean, 2) }
        return squaredDiffs.reduce(0, +) / CGFloat(values.count)
    }
}

// MARK: - Cleanup Strategy

enum CleanupStrategy {
    case none
    case gentle
    case moderate
    case aggressive
    case emergency
}
