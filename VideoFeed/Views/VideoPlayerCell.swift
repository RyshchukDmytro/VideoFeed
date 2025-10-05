//
//  VideoPlayerCell.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import UIKit
import AVFoundation

// MARK: - Video Player Cell

final class VideoPlayerCell: UICollectionViewCell {
    static let identifier = String(describing: VideoPlayerCell.self)

    private var playerLayer: AVPlayerLayer?
    var player: AVQueuePlayer?
    var playerLooper: AVPlayerLooper?

    private var reuseToken = UUID()
    private var currentIndex: Int = -1

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = contentView.bounds
    }

    func setupPlayer(_ player: AVQueuePlayer, for index: Int) {
        guard index == currentIndex else { return }
        
        if playerLayer == nil {
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            layer.frame = contentView.bounds
            contentView.layer.addSublayer(layer)
            playerLayer = layer
        } else {
            playerLayer?.player = player
        }
        self.player = player
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        reuseToken = UUID()
        currentIndex = -1
        
        player?.pause()
        playerLayer?.player = nil
        contentView.backgroundColor = .black
        backgroundColor = .black
    }

    func configure(for index: Int, load: @escaping () -> AVQueuePlayer) {
        currentIndex = index
        let token = reuseToken
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  token == self.reuseToken,
                  index == self.currentIndex else { return }
            
            let player = load()
            self.setupPlayer(player, for: index)
            player.play()
        }
    }
}
