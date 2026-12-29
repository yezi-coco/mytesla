import SwiftUI
import UIKit

enum RefreshOutcome: Equatable {
    case success(String)
    case failure(String)
}

private enum PullRefreshPhase: Equatable {
    case idle
    case pulling(CGFloat)
    case readyToRelease
    case refreshing
    case finished(RefreshOutcome)
}

private struct SoftBlurModifier: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

private extension AnyTransition {
    static var softDissolve: AnyTransition {
        .opacity
            .combined(with: .scale(scale: 0.92))
            .combined(with: .modifier(
                active: SoftBlurModifier(radius: 2.5),
                identity: SoftBlurModifier(radius: 0)
            ))
    }
}

/// Custom pull-to-refresh scroll container (Style 1 · Soft Docked Pill):
/// - Tracks pull distance live with a progress ring + arrow below `FloatingStickyHeader`.
/// - Keeps a permanent slot container whose height glides smoothly between `0` and `54pt` (no `if` jump).
/// - Renders a centered translucent capsule whose state transitions use soft cross-dissolve
///   (`opacity + scale(0.92) + blur(2.5)`) and smooth tint interpolation.
/// - Collapses in two gentle stages: fade out the pill first, then glide height back to `0`.
struct PullToRefreshScrollView<Content: View>: View {
    var topMargin: CGFloat = 54
    var loadingText: String = "正在刷新..."
    var initialRefreshID: Int? = nil
    var initialLoadingText: String? = nil
    var isEnabled: Bool = true
    var onPullStart: (() -> Void)? = nil
    let onRefresh: () async -> RefreshOutcome
    @ViewBuilder let content: () -> Content

    private let triggerThreshold: CGFloat = 58
    private let dockHeight: CGFloat = 54
    private let minRefreshingDuration: TimeInterval = 0.65
    private let successHoldSeconds: Double = 0.95
    private let failureHoldSeconds: Double = 2.6

    @State private var phase: PullRefreshPhase = .idle
    @State private var pullDistance: CGFloat = 0
    @State private var isUserDragging: Bool = false
    @State private var didFireThresholdHaptic: Bool = false
    @State private var slotHeight: CGFloat = 0
    @State private var pillVisible: Bool = false
    @State private var activeLoadingText: String = ""
    @State private var lastAutoRefreshedID: Int? = nil
    @State private var isAutomaticRefresh: Bool = false
    @State private var activeTask: Task<Void, Never>? = nil

    private var showsPullOverlay: Bool {
        guard isEnabled, pullDistance > 8 else { return false }
        switch phase {
        case .pulling, .readyToRelease:
            return true
        case .idle, .refreshing, .finished:
            return false
        }
    }

    private var pillFill: Color {
        switch phase {
        case .refreshing:
            return Color.white.opacity(0.90)
        case .finished(.success):
            return Color(hex: 0xEBFAF0).opacity(0.96)
        case .finished(.failure):
            return Color(hex: 0xFEEEEF).opacity(0.98)
        default:
            return Color.white.opacity(0.88)
        }
    }

    private var pillBorder: Color {
        switch phase {
        case .refreshing:
            return Color.white.opacity(0.96)
        case .finished(.success):
            return AppTheme.green.opacity(0.28)
        case .finished(.failure):
            return AppTheme.red.opacity(0.28)
        default:
            return Color.white.opacity(0.92)
        }
    }

    private var pillShadow: Color {
        switch phase {
        case .refreshing:
            return Color.black.opacity(0.08)
        case .finished(.success):
            return AppTheme.darkGreen.opacity(0.12)
        case .finished(.failure):
            return AppTheme.red.opacity(0.12)
        default:
            return Color.black.opacity(0.05)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 0) {
                    // Permanent height container (zero structural jump)
                    dockedSlotContainer
                        .frame(maxWidth: .infinity)
                        .frame(height: slotHeight)
                        .clipped()

                    content()
                }
            }
            .contentMargins(.top, topMargin, for: .scrollContent)
            .contentMargins(.top, topMargin, for: .scrollIndicators)
            .modifier(
                PullRefreshScrollTracker(
                    isEnabled: isEnabled,
                    triggerThreshold: triggerThreshold,
                    phase: $phase,
                    pullDistance: $pullDistance,
                    isUserDragging: $isUserDragging,
                    didFireThresholdHaptic: $didFireThresholdHaptic,
                    onTriggerRefresh: { startRefresh() },
                    onLegacyRefresh: { await runRefreshInline() }
                )
            )

            // Kept mounted so fading out on release hands off smoothly into the docked pill
            pullOverlay
                .padding(.top, topMargin)
                .allowsHitTesting(false)
        }
        .task(id: initialRefreshID) {
            guard let refreshID = initialRefreshID, lastAutoRefreshedID != refreshID else { return }
            lastAutoRefreshedID = refreshID
            startRefresh(isAutomatic: true, customLoadingText: initialLoadingText ?? loadingText)
        }
        .onDisappear {
            activeTask?.cancel()
            activeTask = nil
        }
    }

    private var pullOverlay: some View {
        let progress: CGFloat
        let isReady: Bool
        switch phase {
        case .readyToRelease:
            progress = 1.0
            isReady = true
        case .pulling(let p):
            progress = p
            isReady = false
        default:
            progress = 0
            isReady = false
        }
        let dragFade = Double(min(1, max(0, (pullDistance - 10) / 28)))
        let visibleOpacity = showsPullOverlay ? dragFade : 0

        return HStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(AppTheme.blue.opacity(0.18), lineWidth: 2.2)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AppTheme.blue, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isReady ? AppTheme.blue : AppTheme.textSecondary)
                    .rotationEffect(.degrees(isReady ? 180 : 0))
            }
            .frame(width: 19, height: 19)

            Text(isReady ? "松手立即刷新" : "下拉刷新")
                .appFont(size: 13, weight: .semibold)
                .foregroundStyle(isReady ? AppTheme.blue : AppTheme.textSecondary)
        }
        .scaleEffect(0.92 + 0.08 * progress)
        .frame(maxWidth: .infinity)
        .frame(height: min(max(pullDistance, 36), 72))
        .opacity(visibleOpacity)
        .animation(.easeOut(duration: 0.16), value: isReady)
        .animation(.easeOut(duration: 0.20), value: showsPullOverlay)
    }

    private var dockedSlotContainer: some View {
        ZStack {
            ZStack {
                switch phase {
                case .refreshing:
                    loadingPillContent
                        .transition(.softDissolve)
                case .finished(.success(let message)):
                    successPillContent(message)
                        .transition(.softDissolve)
                case .finished(.failure(let message)):
                    failurePillContent(message)
                        .transition(.softDissolve)
                case .idle, .pulling, .readyToRelease:
                    Color.clear
                        .frame(width: 1, height: 18)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(pillFill))
            }
            .overlay(Capsule().stroke(pillBorder, lineWidth: 1))
            .shadow(color: pillShadow, radius: 10, x: 0, y: 4)
            .animation(.easeInOut(duration: 0.30), value: phase)
            .opacity(pillVisible ? 1 : 0)
            .scaleEffect(pillVisible ? 1 : 0.92)
            .blur(radius: pillVisible ? 0 : 2.5)
            .contentShape(Capsule())
            .onTapGesture {
                if case .finished(.failure) = phase {
                    startRefresh()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 2)
    }

    private var loadingPillContent: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(AppTheme.blue)
            Text(activeLoadingText.isEmpty ? loadingText : activeLoadingText)
                .appFont(size: 13, weight: .semibold)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
        }
    }

    private func successPillContent(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.darkGreen)
            Text(message)
                .appFont(size: 13, weight: .semibold)
                .foregroundStyle(AppTheme.darkGreen)
                .lineLimit(1)
        }
    }

    private func failurePillContent(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.red)
            Text(message)
                .appFont(size: 13, weight: .semibold)
                .foregroundStyle(AppTheme.red)
                .lineLimit(1)
        }
    }

    private func startRefresh(isAutomatic: Bool = false, customLoadingText: String? = nil) {
        activeTask?.cancel()
        isAutomaticRefresh = isAutomatic
        activeLoadingText = customLoadingText ?? loadingText
        onPullStart?()
        withAnimation(.easeInOut(duration: 0.26)) {
            phase = .refreshing
        }
        withAnimation(.spring(duration: 0.40, bounce: 0.06)) {
            slotHeight = dockHeight
        }
        withAnimation(.easeOut(duration: 0.26)) {
            pillVisible = true
        }
        activeTask = Task { @MainActor in
            await performRefreshAndScheduleCollapse()
        }
    }

    /// Used by iOS 17 `.refreshable` fallback so it keeps the exact same soft docked pill.
    private func runRefreshInline() async {
        activeTask?.cancel()
        isAutomaticRefresh = false
        activeLoadingText = loadingText
        onPullStart?()
        withAnimation(.easeInOut(duration: 0.26)) {
            phase = .refreshing
        }
        withAnimation(.spring(duration: 0.40, bounce: 0.06)) {
            slotHeight = dockHeight
        }
        withAnimation(.easeOut(duration: 0.26)) {
            pillVisible = true
        }
        let outcome = await executeWithMinimumDuration()
        guard !Task.isCancelled else { return }
        showFinishedAndScheduleCollapse(outcome)
    }

    private func performRefreshAndScheduleCollapse() async {
        let outcome = await executeWithMinimumDuration()
        guard !Task.isCancelled else { return }
        showFinishedAndScheduleCollapse(outcome)
    }

    private func executeWithMinimumDuration() async -> RefreshOutcome {
        let start = Date()
        let outcome = await Task { @MainActor in
            await onRefresh()
        }.value

        let elapsed = Date().timeIntervalSince(start)
        if elapsed < minRefreshingDuration {
            let remainingNs = UInt64((minRefreshingDuration - elapsed) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: remainingNs)
        }
        return outcome
    }

    private func showFinishedAndScheduleCollapse(_ outcome: RefreshOutcome) {
        let feedback = UINotificationFeedbackGenerator()
        let holdSeconds: Double
        switch outcome {
        case .success:
            if !isAutomaticRefresh {
                feedback.notificationOccurred(.success)
            }
            holdSeconds = successHoldSeconds
        case .failure:
            feedback.notificationOccurred(.error)
            holdSeconds = failureHoldSeconds
        }

        withAnimation(.easeInOut(duration: 0.34)) {
            phase = .finished(outcome)
            pillVisible = true
        }

        activeTask?.cancel()
        activeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(holdSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }

            // Stage 1: fade out the pill content first so nothing gets squished
            withAnimation(.easeOut(duration: 0.24)) {
                pillVisible = false
            }
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }

            // Stage 2: smoothly collapse the container height back to zero
            withAnimation(.easeInOut(duration: 0.38)) {
                slotHeight = 0
            }
            try? await Task.sleep(nanoseconds: 390_000_000)
            guard !Task.isCancelled else { return }

            phase = .idle
            didFireThresholdHaptic = false
            isAutomaticRefresh = false
        }
    }
}

private struct PullRefreshScrollTracker: ViewModifier {
    let isEnabled: Bool
    let triggerThreshold: CGFloat
    @Binding var phase: PullRefreshPhase
    @Binding var pullDistance: CGFloat
    @Binding var isUserDragging: Bool
    @Binding var didFireThresholdHaptic: Bool
    let onTriggerRefresh: () -> Void
    let onLegacyRefresh: () async -> Void

    private var isLockedInLifecycle: Bool {
        switch phase {
        case .refreshing, .finished:
            return true
        case .idle, .pulling, .readyToRelease:
            return false
        }
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { oldPhase, newPhase in
                    isUserDragging = (newPhase == .interacting)
                    if oldPhase == .interacting && newPhase != .interacting {
                        if isEnabled && phase == .readyToRelease {
                            onTriggerRefresh()
                        } else if case .pulling = phase {
                            phase = .idle
                            didFireThresholdHaptic = false
                        }
                    }
                }
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    max(0, -(geo.contentOffset.y + geo.contentInsets.top))
                } action: { _, newPull in
                    pullDistance = newPull
                    guard isEnabled, !isLockedInLifecycle else { return }

                    if isUserDragging {
                        if newPull >= triggerThreshold {
                            if !didFireThresholdHaptic {
                                didFireThresholdHaptic = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            if phase != .readyToRelease {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    phase = .readyToRelease
                                }
                            }
                        } else if newPull > 4 {
                            if newPull < triggerThreshold - 14 {
                                didFireThresholdHaptic = false
                            }
                            phase = .pulling(min(1, newPull / triggerThreshold))
                        } else {
                            didFireThresholdHaptic = false
                            if phase != .idle { phase = .idle }
                        }
                    } else if newPull <= 2 && phase != .idle {
                        didFireThresholdHaptic = false
                        phase = .idle
                    }
                }
        } else {
            content
                .refreshable {
                    guard isEnabled else { return }
                    await onLegacyRefresh()
                }
        }
    }
}
