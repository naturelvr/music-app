import SwiftUI
import UIKit

/// A tab's page stack (0.17.0 for Library; 0.18.0: every tab, so artist and album pages open in
/// the tab they were opened from), a UIKit navigation controller with the bar hidden, in place of
/// SwiftUI's `NavigationStack`.
///
/// Why: every page a `NavigationStack` pushes gets its own hosting container whose safe area
/// includes the keyboard, and it centres the 874 pt page in that area. b45's debug log: page y 14
/// at rest (centred in the 778 pt safe area from y 62) and -119.5 with the keyboard open (centred
/// in 778 - 267), so the find bar left the screen. The root's fix (`RootHostingController`,
/// `safeAreaRegions = .container`) does not reach those containers and no SwiftUI modifier
/// undoes it (b30). Here every page gets a `PageHostingController` with the same setting, so the
/// keyboard changes no layout and pages start at y 0, as on the root.
///
/// `path` stays the one source of truth: pushes and pops follow it (animated), and a back swipe
/// writes the shorter path back. The native edge swipe stays on although the bar is hidden.
struct PageNavigation: UIViewControllerRepresentable {
    @Binding var path: [AppRoute]
    let root: AnyView
    let page: (AppRoute) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(path: $path) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let nav = UINavigationController(rootViewController: PageHostingController(rootView: Self.fill(root)))
        nav.setNavigationBarHidden(true, animated: false)
        nav.view.backgroundColor = UIColor.black
        nav.delegate = context.coordinator
        nav.interactivePopGestureRecognizer?.delegate = context.coordinator
        context.coordinator.nav = nav
        sync(nav, coordinator: context.coordinator, animated: false)
        return nav
    }

    func updateUIViewController(_ nav: UINavigationController, context: Context) {
        context.coordinator.path = $path
        (nav.viewControllers.first as? PageHostingController)?.rootView = Self.fill(root)
        sync(nav, coordinator: context.coordinator, animated: true)
    }

    /// Makes the controllers match `path`: keeps the common prefix (their views get the new
    /// values), replaces the rest.
    private func sync(_ nav: UINavigationController, coordinator: Coordinator, animated: Bool) {
        let shown = coordinator.routes
        var common = 0
        while common < min(shown.count, path.count), shown[common] == path[common] { common += 1 }
        let pages = nav.viewControllers.dropFirst()
        for (index, controller) in pages.prefix(common).enumerated() {
            (controller as? PageHostingController)?.rootView = Self.fill(page(path[index]))
        }
        guard common != shown.count || common != path.count else { return }
        var controllers: [UIViewController] = [nav.viewControllers[0]]
        controllers += pages.prefix(common)
        controllers += path.dropFirst(common).map { PageHostingController(rootView: Self.fill(page($0))) as UIViewController }
        coordinator.routes = path
        nav.setViewControllers(controllers, animated: animated)
    }

    /// As `AppRoot`: fills the host and ignores its safe area; the accent is set again because
    /// environment values do not cross into a new hosting controller.
    private static func fill(_ view: AnyView) -> AnyView {
        AnyView(view
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            .tint(AppAccent.color))
    }

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
        var path: Binding<[AppRoute]>
        /// The routes of the pushed controllers, in order (the root page has none).
        var routes: [AppRoute] = []
        weak var nav: UINavigationController?

        init(path: Binding<[AppRoute]>) { self.path = path }

        /// After a back swipe (or any pop the path didn't ask for): write the shorter path back.
        func navigationController(_ navigationController: UINavigationController,
                                  didShow viewController: UIViewController, animated: Bool) {
            Keyboard.pageArrived()
            let depth = navigationController.viewControllers.count - 1
            guard depth < routes.count else { return }
            routes = Array(routes.prefix(depth))
            let shorter = routes
            Task { @MainActor in
                if self.path.wrappedValue != shorter { self.path.wrappedValue = shorter }
            }
        }

        /// The edge swipe works with the bar hidden, but never on the root page.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (nav?.viewControllers.count ?? 0) > 1
        }
    }
}

/// A page's host. Its safe area is empty: pages place everything from the screen's top-left
/// themselves (402 x 874 canvas), so no inset may change their layout.
/// - Keyboard: never part of it (0.17.0), so opening the keyboard changes no layout.
/// - 0.22.1: no container inset either. Under the native tab bar the host's bottom 77 pt (the bar)
///   came in as container safe area, and the 874 pt page was centred in the 797 pt left above it:
///   b62's log, "page y -38.5 h 874.0 | safe bottom 38.5", every page 38.5 pt too high.
final class PageHostingController: UIHostingController<AnyView> {
    override init(rootView: AnyView) {
        super.init(rootView: rootView)
        safeAreaRegions = []
        view.backgroundColor = UIColor.black
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}
