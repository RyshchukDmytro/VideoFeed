//
//  Views.swift
//  VideoFeed
//
//  Created by Dmytro Ryshchuk on 10/4/25.
//

import SwiftUI
import UIKit

// MARK: - Video Feed View

struct VideoFeedView: UIViewControllerRepresentable {
    let videoList: [URL]
    @Binding var currentIndex: Int
    let videoController: VideoPlayerViewModel

    func makeUIViewController(context: Context) -> VideoScrollViewController {
        let vc = VideoScrollViewController(videoController: videoController)
        vc.view.isUserInteractionEnabled = true
        return vc
    }

    func updateUIViewController(_ uiViewController: VideoScrollViewController, context: Context) {}
}

// MARK: - Message Input View

struct MessageInputView: View {
    enum ButtonType: String {
        case heart
        case paperplane
    }
    
    @State private var messageText: String = ""
    @FocusState private var isFocused: Bool
    @State private var isTextEmpty = true
    @Binding var isUserTyping: Bool
    
    func displayButton(_ type: ButtonType) -> some View {
        Button {
            
        } label: {
            Image(systemName: type.rawValue)
                .resizable()
                .frame(width: 30, height: 30)
        }
    }

    var body: some View {
        HStack(alignment: .bottom) {
            ExpandableTextEditor(text: $messageText, isFocused: $isFocused, placeholder: "Send message")

            if !isUserTyping {
                displayButton(.heart)
                displayButton(.paperplane)
            } else if !isTextEmpty {
                displayButton(.paperplane)
            }
        }
        .onChange(of: isFocused) { _, newValue in
            withAnimation { isUserTyping = newValue }
        }
        .onChange(of: messageText) { _, _ in
            withAnimation { isTextEmpty = messageText.isEmpty }
        }
        .foregroundStyle(.white)
        .font(.title2)
    }
}

// MARK: - Expandable Text Editor

struct ExpandableTextEditor: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let placeholder: String
    @State private var textHeight: CGFloat?
    @State private var singleLineHeight: CGFloat = 0

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text.isEmpty ? placeholder : text)
                .lineLimit(5)
                .font(.body)
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .opacity(0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                if text.isEmpty { self.singleLineHeight = geo.size.height * 0.7 }
                                self.textHeight = geo.size.height
                            }.onChange(of: text) { _, _ in
                                withAnimation(.easeInOut(duration: 0.5)) {
                                    self.textHeight = geo.size.height
                                }
                            }
                    }
                )
            
            TextEditor(text: $text)
                .font(.body)
                .focused($isFocused)
                .frame(height: min(textHeight ?? singleLineHeight, singleLineHeight * 3))
                .padding(.leading, 10)
                .background(.clear)
                .scrollContentBackground(.hidden)
                .background(
                    RoundedRectangle(cornerRadius: 30)
                        .stroke(lineWidth: 1)
                        .foregroundStyle(.white)
                )
                .overlay(alignment: .leading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.5))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                }
        }
    }
}

// MARK: - Main View

struct MainView: View {
    @StateObject var videoController = VideoPlayerViewModel()
    @State var currentIndex: Int = 0

    var body: some View {
        VideoFeedView(videoList: videoController.videoList, currentIndex: $currentIndex, videoController: videoController)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack {
                    MessageInputView(isUserTyping: $videoController.isUserTyping).padding()
                }
            }
            .onTapGesture {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                videoController.togglePlayback()
                videoController.isUserTyping = false
            }
    }
}
