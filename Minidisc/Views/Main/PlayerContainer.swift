import SwiftUI
import SwiftSonic
import UIKit

struct PlayerArtworkSnapshot {
    let id: String
    let image: PlatformImage
}

/// AMPlayer's accessory → overlay → accessory lifecycle. Only presentation state lives here;
/// playback progress never invalidates the TabView that owns this object.
@MainActor
@Observable
final class PlayerContainerConfiguration {
    var minimisedPlayerRect: CGRect = .zero
    var minimisedPlayerIsInline = false
    var accessoryColorScheme: ColorScheme = .light
    private(set) var attachExpandedPlayer = false
    private(set) var expandPlayer = false
    var dragOffset: CGFloat = 0
    /// Where a closing swipe let the player go, until it has reached the mini player.
    private(set) var releaseOffset: CGFloat?
    @ObservationIgnored var transitionArtwork: PlayerArtworkSnapshot?

    /// `initialVelocity` is in lengths of the whole movement per second, not points.
    func animation(reduceMotion: Bool, initialVelocity: Double = 0) -> Animation? {
        reduceMotion ? nil : .interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: initialVelocity)
    }

    func present(artwork: PlayerArtworkSnapshot?) {
        guard !attachExpandedPlayer, minimisedPlayerRect.width > 0 else { return }
        transitionArtwork = artwork
        attachExpandedPlayer = true
    }

    func expand(reduceMotion: Bool) {
        guard attachExpandedPlayer, !expandPlayer else { return }
        releaseOffset = nil
        withAnimation(animation(reduceMotion: reduceMotion)) {
            expandPlayer = true
        }
    }

    /// How fast the collapse starts after a swipe, so the player keeps the finger's speed instead of
    /// stopping where it was let go. The top edge has from the drag's offset to the mini player left
    /// to travel; the cap keeps a hard flick from overshooting it.
    func collapseVelocity(releaseVelocity: CGFloat) -> Double {
        let distance = minimisedPlayerRect.minY - dragOffset
        guard distance > 0, releaseVelocity > 0 else { return 0 }
        return Double(min(releaseVelocity / distance, 12))
    }

    /// `releaseVelocity` is the finger's, in points per second, when a swipe closes the player.
    func dismiss(reduceMotion: Bool, releaseVelocity: CGFloat? = nil) {
        guard expandPlayer else { return }
        let initialVelocity = collapseVelocity(releaseVelocity: releaseVelocity ?? 0)
        releaseOffset = releaseVelocity == nil ? nil : dragOffset
        withAnimation(animation(reduceMotion: reduceMotion, initialVelocity: initialVelocity),
                      completionCriteria: .removed) {
            dragOffset = 0
            expandPlayer = false
        } completion: {
            self.finishDismissal()
        }
    }

    func finishDismissal() {
        // A tap can reopen the player while it is still settling.
        guard !expandPlayer else { return }
        // The morph has already reached the accessory. Reattaching it must not start
        // a second insertion animation in the TabView or the mini-player's content.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            attachExpandedPlayer = false
            releaseOffset = nil
        }
    }

    func reset() {
        expandPlayer = false
        attachExpandedPlayer = false
        dragOffset = 0
        releaseOffset = nil
    }
}

struct PlayerContainer: View {
    let configuration: PlayerContainerConfiguration
    @Environment(\.appContainer) private var container
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var artworkNamespace

    var body: some View {
        if configuration.attachExpandedPlayer {
            expandedContainer
        } else {
            // Measure the system's accessory proposal, not the mini-player's intrinsic
            // content height: its metadata/padding can extend beyond the glass capsule.
            Color.clear
                .overlay { miniPlayer(isAttached: false) }
                .contentShape(.rect)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("player.accessory")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                    guard !configuration.attachExpandedPlayer, rect.width > 0, rect.height > 0 else { return }
                    configuration.minimisedPlayerRect = rect
                }
                .onChange(of: placement, initial: true) {
                    guard !configuration.attachExpandedPlayer else { return }
                    configuration.minimisedPlayerIsInline = placement == .inline
                }
                .onChange(of: colorScheme, initial: true) {
                    guard !configuration.attachExpandedPlayer else { return }
                    configuration.accessoryColorScheme = colorScheme
                }
        }
    }

    private var expandedContainer: some View {
        let expanded = configuration.expandPlayer
        let rect = configuration.minimisedPlayerRect
        return GeometryReader { geometry in
            let safeArea = geometry.safeAreaInsets
            let size = CGSize(width: geometry.size.width + safeArea.leading + safeArea.trailing,
                              height: geometry.size.height + safeArea.top + safeArea.bottom)
            ZStack {
                if expanded {
                    FullPlayerView(artworkNamespace: reduceMotion ? nil : artworkNamespace,
                                   contentInsets: safeArea, initialArtwork: configuration.transitionArtwork,
                                   dismissAction: { dismiss() })
                        .toastOverlay(reservesMiniPlayerSpace: false)
                        .geometryGroup()
                        // Gone before the card lands on the accessory: fading over the whole morph
                        // left it tinting the mini-player until the overlay was swapped back.
                        .transition(.asymmetric(insertion: .opacity,
                                                removal: .opacity.animation(.easeOut(duration: 0.15))))
                }
            }
            .frame(width: expanded ? size.width : rect.width,
                   height: expanded ? size.height : rect.height)
            .overlay(alignment: .bottom) {
                if !expanded {
                    miniPlayer(isAttached: true)
                        .environment(\.colorScheme, configuration.accessoryColorScheme)
                        .frame(height: rect.height)
                        .geometryGroup()
                        .transition(.opacity)
                }
            }
            .modifier(PlayerContainerPosition(configuration: configuration, expanded: expanded,
                                              minimisedRect: rect, windowHeight: size.height))
            .gesture(PlayerDismissGesture { translation in
                guard configuration.expandPlayer else { return }
                configuration.dragOffset = max(0, translation.y)
            } onEnded: { velocity in
                let projectedOffset = configuration.dragOffset + max(velocity.y / 5, 0)
                if projectedOffset > size.height / 2 {
                    dismiss(releaseVelocity: velocity.y)
                } else {
                    restorePosition()
                }
            } onCancelled: {
                restorePosition()
            })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("player.presentation")
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { dismiss() }
            .ignoresSafeArea()
        }
        .task {
            // Mount the overlay at the measured accessory rect before animating its expansion.
            await Task.yield()
            guard !Task.isCancelled else { return }
            configuration.expand(reduceMotion: reduceMotion)
        }
    }

    private func miniPlayer(isAttached: Bool) -> some View {
        MiniPlayerAccessoryView(
            showingFullPlayer: isAttached,
            artworkNamespace: reduceMotion ? nil : artworkNamespace,
            initialArtwork: configuration.transitionArtwork,
            placementOverride: isAttached ? configuration.minimisedPlayerIsInline : nil
        ) {
            if configuration.attachExpandedPlayer {
                configuration.expand(reduceMotion: reduceMotion)
            } else {
                configuration.present(artwork: artworkSnapshot())
            }
        }
    }

    private func dismiss(releaseVelocity: CGFloat? = nil) {
        configuration.transitionArtwork = artworkSnapshot()
        configuration.dismiss(reduceMotion: reduceMotion, releaseVelocity: releaseVelocity)
    }

    // Take a snapshot in the action, not body: the cache is not observed, so a body read would
    // keep whatever was cached when the player last redrew.
    private func artworkSnapshot() -> PlayerArtworkSnapshot? {
        guard let container else { return nil }
        let state = container.playerState
        let id = state.isLiveStream ? state.currentRadio?.coverArt
            : (state.currentTrack?.coverArtId ?? state.currentTrack?.id)
        guard let id,
              let image = container.artworkImageCache.cachedImage(for: id, tier: .hero)
                ?? container.artworkImageCache.cachedImage(for: id, tier: .thumb) else { return nil }
        return PlayerArtworkSnapshot(id: id, image: image)
    }

    private func restorePosition() {
        withAnimation(configuration.animation(reduceMotion: reduceMotion)) {
            configuration.dragOffset = 0
        }
    }
}

/// Observe the drag at the rendering boundary, keeping AMPlayer's offsets in one coordinate space.
private struct PlayerContainerPosition: ViewModifier {
    let configuration: PlayerContainerConfiguration
    let expanded: Bool
    let minimisedRect: CGRect
    let windowHeight: CGFloat

    func body(content: Content) -> some View {
        let dragOffset = configuration.dragOffset
        // Cover the entire window at rest. Concentric corners inherit the tab bar's
        // rounding and expose the underlying page even when the player fills its bounds.
        let radius = expanded ? min(max(dragOffset, 0), minimisedRect.height / 2)
            : minimisedRect.height / 2
        let path = PlayerCollapsePath(minimisedRect: minimisedRect, windowHeight: windowHeight,
                                      releaseOffset: configuration.releaseOffset)
        let progress: CGFloat = expanded ? 0 : 1
        let shape = PlayerCardShape(path: path, progress: progress, radius: radius)
        content
            .contentShape(shape)
            .clipShape(shape)
            .glassEffect(expanded ? .identity : .regular, in: shape)
            .modifier(PlayerCardOffset(path: path, progress: progress, dragOffset: dragOffset))
    }
}

/// Where the card's edges are while it collapses, from 0 (full screen) to 1 (the mini player).
nonisolated struct PlayerCollapsePath: Equatable {
    let minimisedRect: CGRect
    let windowHeight: CGFloat
    /// How far down the card was when a swipe let it go; nil when a button closed or opened it.
    let releaseOffset: CGFloat?

    func top(progress: CGFloat, height: CGFloat, dragOffset: CGFloat) -> CGFloat {
        guard let releaseOffset else {
            // The card keeps its bottom edge on the accessory's and shrinks down into it. Pinning
            // the top edge let the still-tall card hang over the tab bar.
            return dragOffset + progress * (minimisedRect.maxY - height)
        }
        // From under the finger straight to the mini player. The path above starts a lowered card
        // upwards, which looked like the player catching before it closed.
        return releaseOffset + (minimisedRect.minY - releaseOffset) * progress
    }

    /// How much of the card shows. After a swipe its bottom edge is raised ahead of the rest, so
    /// the still-tall card doesn't hang over the tab bar.
    func visibleHeight(progress: CGFloat, height: CGFloat) -> CGFloat {
        guard let releaseOffset else { return height }
        let remaining = 1 - min(max(progress, 0), 1)
        let bottom = minimisedRect.maxY
            + remaining * remaining * (releaseOffset + windowHeight - minimisedRect.maxY)
        let top = top(progress: progress, height: height, dragOffset: 0)
        return min(max(bottom - top, minimisedRect.height), height)
    }
}

private nonisolated struct PlayerCardShape: Shape {
    let path: PlayerCollapsePath
    var progress: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, radius) }
        set { (progress, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var card = rect
        card.size.height = path.visibleHeight(progress: progress, height: rect.height)
        return Path(roundedRect: card, cornerRadius: max(radius, 0), style: .continuous)
    }
}

private nonisolated struct PlayerCardOffset: GeometryEffect {
    let path: PlayerCollapsePath
    var progress: CGFloat
    var dragOffset: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, dragOffset) }
        set { (progress, dragOffset) = (newValue.first, newValue.second) }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            translationX: progress * path.minimisedRect.minX,
            y: path.top(progress: progress, height: size.height, dragOffset: dragOffset)))
    }
}

struct PlayerArtworkTransition: ViewModifier {
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: "playerArtwork", in: namespace)
        } else {
            content
        }
    }
}

/// Keep AMPlayer's pan-driven dismissal while letting the queue, lyrics, seek/volume sliders,
/// and horizontal track swipes own their gestures.
private struct PlayerDismissGesture: UIGestureRecognizerRepresentable {
    var onChanged: (CGPoint) -> Void
    var onEnded: (CGPoint) -> Void
    var onCancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let gesture = UIPanGestureRecognizer()
        gesture.maximumNumberOfTouches = 1
        gesture.delegate = context.coordinator
        return gesture
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChanged(recognizer.translation(in: recognizer.view))
        case .ended: onEnded(recognizer.velocity(in: recognizer.view))
        case .cancelled, .failed: onCancelled()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y > 0 && velocity.y > abs(velocity.x)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view, current !== gestureRecognizer.view {
                if current is UIScrollView || current is UIControl { return false }
                view = current.superview
            }
            return true
        }
    }
}
