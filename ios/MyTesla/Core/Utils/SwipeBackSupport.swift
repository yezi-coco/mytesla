import SwiftUI
import UIKit

/// Enables native iOS left-edge swipe-back gesture on a specific `NavigationStack`
/// using `.toolbar(.hidden, for: .navigationBar)` without globally overriding `UINavigationController`.
extension View {
    func enableSwipeBack() -> some View {
        background(SwipeBackEnabler().frame(width: 0, height: 0))
    }
}

private struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> EnablerViewController {
        let vc = EnablerViewController()
        vc.coordinator = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: EnablerViewController, context: Context) {
        uiViewController.coordinator = context.coordinator
        uiViewController.attachDelegateIfNeeded()
    }

    final class EnablerViewController: UIViewController {
        weak var coordinator: Coordinator?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachDelegateIfNeeded()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachDelegateIfNeeded()
        }

        func attachDelegateIfNeeded() {
            guard let nav = navigationController, let coord = coordinator else { return }
            coord.navigationController = nav
            nav.interactivePopGestureRecognizer?.delegate = coord
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Prevent horizontal map panning from competing with left-edge swipe-back
            false
        }
    }
}
