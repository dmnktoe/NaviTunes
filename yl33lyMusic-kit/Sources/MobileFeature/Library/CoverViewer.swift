#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct CoverViewer: View {
    let coverID: String?
    let title: String
    let subtitle: String
    let covers: CoverArtCache

    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var scale: CGFloat = 1
    @State private var restingScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var restingOffset: CGSize = .zero
    @State private var showsChrome = true
    @State private var zoomTaps = 0

    private var isZoomed: Bool { restingScale > 1 }

    var body: some View {
        GeometryReader { proxy in
            artwork
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(.rect)
                .gesture(magnify(in: proxy.size))
                .simultaneousGesture(pan(in: proxy.size), including: isZoomed ? .all : .subviews)
                .onTapGesture(count: 2) { location in toggleZoom(at: location, in: proxy.size) }
                .onTapGesture { withAnimation(Motion.quick) { showsChrome.toggle() } }
        }
        .ignoresSafeArea()
        .background(.black)
        .overlay(alignment: .top) {
            if showsChrome { topBar }
        }
        .overlay(alignment: .bottom) {
            if showsChrome { caption }
        }
        .statusBarHidden(!showsChrome)
        .sensoryFeedback(.impact(weight: .light), trigger: zoomTaps)
        .environment(\.colorScheme, .dark)
        .task(id: coverID) { await load() }
    }

    private var artwork: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                CoverView(id: coverID, size: .large, covers: covers)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(.isImage)
    }

    private var topBar: some View {
        HStack {
            Button("Close", systemImage: "xmark") { dismiss() }
            Spacer()
            if let image {
                let shared = Image(decorative: image, scale: 1)
                ShareLink(item: shared, preview: SharePreview(title, image: shared))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.s)
        .transition(.opacity)
    }

    private var caption: some View {
        VStack(spacing: Spacing.xxs) {
            Text(verbatim: title)
                .font(.headline)
            if !subtitle.isEmpty {
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .padding(.horizontal, Spacing.xl)
        .padding(.bottom, Spacing.l)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func load() async {
        guard let coverID else { return }
        image = covers.cachedImage(id: coverID, size: .original) ?? covers.cachedImage(id: coverID, size: .large)
        if image == nil, let large = try? await covers.image(id: coverID, size: .large) {
            guard !Task.isCancelled else { return }
            image = large
        }
        guard let original = try? await covers.image(id: coverID, size: .original), !Task.isCancelled else { return }
        image = original
    }

    // MARK: - Zoom

    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let next = min(max(restingScale * value.magnification, Self.minimumPinch), Self.maximumZoom)
                if next == Self.maximumZoom, scale < Self.maximumZoom { zoomTaps += 1 }
                scale = next
            }
            .onEnded { _ in
                withAnimation(Motion.standard) {
                    if scale < Self.snapBack {
                        reset()
                    } else {
                        restingScale = scale
                        offset = clamped(offset, in: size)
                        restingOffset = offset
                    }
                }
            }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(
                    width: restingOffset.width + value.translation.width,
                    height: restingOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                let settled = clamped(offset, in: size)
                withAnimation(Motion.standard) { offset = settled }
                restingOffset = settled
            }
    }

    private func toggleZoom(at location: CGPoint, in size: CGSize) {
        zoomTaps += 1
        withAnimation(Motion.standard) {
            if isZoomed {
                reset()
            } else {
                scale = Self.doubleTapZoom
                restingScale = scale
                let target = CGSize(
                    width: (size.width / 2 - location.x) * (scale - 1),
                    height: (size.height / 2 - location.y) * (scale - 1)
                )
                offset = clamped(target, in: size)
                restingOffset = offset
            }
        }
    }

    private func reset() {
        scale = 1
        restingScale = 1
        offset = .zero
        restingOffset = .zero
    }

    private func clamped(_ proposed: CGSize, in size: CGSize) -> CGSize {
        let fitted = fittedSize(in: size)
        let limitX = max(0, (fitted.width * scale - size.width) / 2)
        let limitY = max(0, (fitted.height * scale - size.height) / 2)
        return CGSize(
            width: min(max(proposed.width, -limitX), limitX),
            height: min(max(proposed.height, -limitY), limitY)
        )
    }

    private func fittedSize(in size: CGSize) -> CGSize {
        let aspect = image.map { CGFloat($0.width) / CGFloat(max($0.height, 1)) } ?? 1
        guard size.height > 0 else { return size }
        return aspect > size.width / size.height
            ? CGSize(width: size.width, height: size.width / aspect)
            : CGSize(width: size.height * aspect, height: size.height)
    }

    private static let maximumZoom: CGFloat = 4
    private static let doubleTapZoom: CGFloat = 2.5
    private static let minimumPinch: CGFloat = 0.8
    private static let snapBack: CGFloat = 1.05
}
#endif
