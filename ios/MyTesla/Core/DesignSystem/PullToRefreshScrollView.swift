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

/// Custom pull-to-refresh scroll container (Option B):
/// - Tracks pull distance live with a progress ring + arrow below `FloatingStickyHeader`.
/// - Docks open at `48pt` upon release so the list does not snap back before the request finishes.
/// - Displays explicit success / failure feedback inside the docked slot before spring-collapsing.
struct PullToRefreshScrollView<Content: View>: View {
    var topMargin: CGFloat = 54
    var loadingText: String = "正在刷新..."
    var isEnabled: Bool = true
    var onPullStart: (() -> Void)? = nil
    let onRefresh: () async -> RefreshOutcome
    @ViewBuilder let content: () -> Content

    private let triggerThreshold: CGFloat = 58
    private let holdHeight: CGFloat = 48
    private let minRefreshingDuration: TimeInterval = 0.65
    private let successHoldSeconds: Double = 0.95
    private let failureHoldSeconds: Double = 2.6

    @State private var phase: PullRefreshPhase = .idle
    @State private var pullDistance: CGFloat = 0
    @State private var isUserDragging: Bool = false
    @State private var didFireThresholdHaptic: Bool = false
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

    private var showsDockedSlot: Bool {
        switch phase {
        case .refreshing, .finished:
            return true
        case .idle, .pulling, .readyToRelease:
            return false
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 0) {
                    if showsDockedSlot {
                        dockedSlot
                            .padding(.bottom, 8)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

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

            if showsPullOverlay {
                pullOverlay
                    .padding(.top, topMargin)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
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
        let fade = Double(min(1, max(0, (pullDistance - 10) / 28)))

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
        .frame(maxWidth: .infinity)
        .frame(height: min(max(pullDistance, 36), 72))
        .opacity(fade)
        .animation(.easeOut(duration: 0.14), value: isReady)
    }

    @ViewBuilder
    private var dockedSlot: some View {
        switch phase {
        case .refreshing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.blue)
                Text(loadingText)
                    .appFont(size: 13, weight: .semibold)
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: holdHeight)
            .background(AppTheme.blue.opacity(0.055))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(AppTheme.blue.opacity(0.12))
                    .frame(height: 0.6)
            }

        case .finished(.success(let message)):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.darkGreen)
                Text(message)
                    .appFont(size: 13, weight: .semibold)
                    .foregroundStyle(AppTheme.darkGreen)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(AppTheme.green.opacity(0.10))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(AppTheme.green.opacity(0.16))
                    .frame(height: 0.6)
            }

        case .finished(.failure(let message)):
            Button {
                startRefresh()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.red)
                    Text(message)
                        .appFont(size: 13, weight: .semibold)
                        .foregroundStyle(AppTheme.red)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(AppTheme.red.opacity(0.09))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(AppTheme.red.opacity(0.16))
                        .frame(height: 0.6)
                }
            }
            .buttonStyle(.plain)

        case .idle, .pulling, .readyToRelease:
            EmptyView()
        }
    }

    private func startRefresh() {
        activeTask?.cancel()
        onPullStart?()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            phase = .refreshing
        }
        activeTask = Task { @MainActor in
            await performRefreshAndScheduleCollapse()
        }
    }

    /// Used by iOS 17 `.refreshable` fallback so it keeps the exact same docked result banner.
    private func runRefreshInline() async {
        activeTask?.cancel()
        onPullStart?()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            phase = .refreshing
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
            feedback.notificationOccurred(.success)
            holdSeconds = successHoldSeconds
        case .failure:
            feedback.notificationOccurred(.error)
            holdSeconds = failureHoldSeconds
        }

        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            phase = .finished(outcome)
        }

        activeTask?.cancel()
        activeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(holdSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                phase = .idle
                didFireThresholdHaptic = false
            }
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
