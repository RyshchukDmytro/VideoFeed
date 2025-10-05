//
//  VideoScrollViewController.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

//
//  VideoScrollViewController.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import UIKit
import SwiftUI
import AVFoundation
import Combine

// MARK: - Video Scroll View Controller

final class VideoScrollViewController: UIViewController {
    @ObservedObject var viewModel: VideoPlayerViewModel
    private var cancellables = Set<AnyCancellable>()

    var collectionView: UICollectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewLayout())
    private var cellHeight: CGFloat?
    private var currentIndex: Int = 0
    private var lastIndex: Int = 0

    init(videoController: VideoPlayerViewModel) {
        self.viewModel = videoController
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupCollectionView()
        viewModel.updateNeighborPlayers()
        setupViewModelPublishers()
    }

    private func setupCollectionView() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 0
        layout.itemSize = CGSize(width: view.frame.size.width, height: view.frame.size.height)
        cellHeight = layout.itemSize.height
        layout.sectionInset = .zero

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.isPagingEnabled = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.prefetchDataSource = self
        collectionView.delegate = self
        collectionView.register(VideoPlayerCell.self, forCellWithReuseIdentifier: VideoPlayerCell.identifier)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .black

        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func setupViewModelPublishers() {
        viewModel.$isCurrentlyPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isCurrentlyPlaying in
                if isCurrentlyPlaying {
                    self?.viewModel.playCurrentVideo()
                } else {
                    self?.viewModel.pauseCurrentVideo()
                }
            }
            .store(in: &cancellables)

        viewModel.$videoList
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.collectionView.reloadData()
            }
            .store(in: &cancellables)

        viewModel.$isUserTyping
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isUserTyping in
                if isUserTyping {
                    self?.viewModel.pauseCurrentVideo()
                    self?.collectionView.isScrollEnabled = false
                } else {
                    self?.viewModel.playCurrentVideo()
                    self?.collectionView.isScrollEnabled = true
                }
            }
            .store(in: &cancellables)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            let newSize = view.bounds.size
            if layout.itemSize != newSize {
                layout.itemSize = newSize
                cellHeight = newSize.height
                layout.invalidateLayout()
            }
        }
    }

    deinit {
        cancellables.forEach { $0.cancel() }
    }
}

// MARK: - Collection View Data Source

extension VideoScrollViewController: UICollectionViewDelegate, UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        viewModel.videoList.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: VideoPlayerCell.identifier, for: indexPath) as? VideoPlayerCell else {
            return UICollectionViewCell()
        }
        
        cell.contentView.backgroundColor = .black
        cell.backgroundColor = .black
        
        cell.configure(for: indexPath.row) { [weak self] in
            guard let self = self,
                  let url = self.viewModel.videoList[safe: indexPath.row] else {
                return AVQueuePlayer()
            }
            
            return self.viewModel.playerCacheService.getPlayer(forIndex: indexPath.row, withURL: url)
        }
        
        return cell
    }
}

// MARK: - Scroll View Delegate

extension VideoScrollViewController: UIScrollViewDelegate {
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if viewModel.canScroll {
            collectionView.isScrollEnabled = true
        } else {
            collectionView.isScrollEnabled = false
            showScrollBlockedFeedback(in: view)
        }
    }

    private func showScrollBlockedFeedback(in parentView: UIView) {
        let containerView = UIView()
        containerView.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        containerView.layer.cornerRadius = 15
        containerView.translatesAutoresizingMaskIntoConstraints = false
        parentView.addSubview(containerView)
        
        let progressView = UIActivityIndicatorView(style: .large)
        progressView.color = .white
        progressView.startAnimating()
        progressView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(progressView)
        
        let label = UILabel()
        label.text = "Buffering..."
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(label)
        
        NSLayoutConstraint.activate([
            containerView.centerXAnchor.constraint(equalTo: parentView.centerXAnchor),
            containerView.centerYAnchor.constraint(equalTo: parentView.centerYAnchor),
            containerView.widthAnchor.constraint(equalToConstant: 120),
            containerView.heightAnchor.constraint(equalToConstant: 80),
            
            progressView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            progressView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 15),
            
            label.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -15)
        ])
        
        containerView.alpha = 0
        UIView.animate(withDuration: 0.2) {
            containerView.alpha = 1
        } completion: { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                UIView.animate(withDuration: 0.2) {
                    containerView.alpha = 0
                } completion: { _ in
                    containerView.removeFromSuperview()
                    self.collectionView.isScrollEnabled = true
                }
            }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let cellHeight else { return }
        viewModel.handleScroll(scrollView, cellHeight: cellHeight)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard let cellHeight else { return }
        let idx = Int(CGFloat(scrollView.contentOffset.y) / cellHeight)
        let direction: VideoPlayerViewModel.ScrollDirection = idx > lastIndex ? .forward : (idx < lastIndex ? .backward : .none)
        
        lastIndex = idx
        currentIndex = idx
        viewModel.scrollEnded(at: currentIndex, direction: direction)
    }
}

// MARK: - Collection View Prefetch

extension VideoScrollViewController: UICollectionViewDataSourcePrefetching {
    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            let index = indexPath.row
            guard let video = viewModel.videoList[safe: index] else { return }
            Task.detached {
                let asset = AVURLAsset(url: video)
                _ = try? await asset.load(.isPlayable)
            }
            _ = viewModel.playerCacheService.getPlayer(forIndex: index, withURL: video)
        }
    }
}
