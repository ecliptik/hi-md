#if os(iOS)
import SwiftUI

/// The iOS 27 looks being compared on a device (docs/plans/ios27.md, phase 4), switched in
/// Settings > Application. Temporary: keep the chosen behaviours and delete this file, so its
/// text is verbatim and never reaches the string catalogs. Each default is what ships today.
@Observable
@MainActor
final class InterfaceTrial {
    static let shared = InterfaceTrial(defaults: .standard)

    enum PlayerOpening: String, CaseIterable {
        case grow, crossFade

        var title: String {
            switch self {
            case .grow: "Grow from mini player"
            case .crossFade: "Cross-fade"
            }
        }
    }

    /// What gets out of the way when a page scrolls down.
    enum ScrollHiding: String, CaseIterable {
        case tabBar, both, titleBar

        var title: String {
            switch self {
            case .tabBar: "Tab bar"
            case .both: "Tab bar and title bar"
            case .titleBar: "Title bar only"
            }
        }
    }

    enum ProminentTab: String, CaseIterable {
        case none, library

        var title: String {
            switch self {
            case .none: "None"
            case .library: "Library"
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    var playerOpening: PlayerOpening {
        didSet { defaults.set(playerOpening.rawValue, forKey: "minidisc.trial.playerOpening") }
    }
    var scrollHiding: ScrollHiding {
        didSet { defaults.set(scrollHiding.rawValue, forKey: "minidisc.trial.scrollHiding") }
    }
    var prominentTab: ProminentTab {
        didSet { defaults.set(prominentTab.rawValue, forKey: "minidisc.trial.prominentTab") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        playerOpening = defaults.string(forKey: "minidisc.trial.playerOpening").flatMap(PlayerOpening.init) ?? .grow
        scrollHiding = defaults.string(forKey: "minidisc.trial.scrollHiding").flatMap(ScrollHiding.init) ?? .tabBar
        prominentTab = defaults.string(forKey: "minidisc.trial.prominentTab").flatMap(ProminentTab.init) ?? .none
    }
}

struct InterfaceTrialSection: View {
    @Bindable private var trial = InterfaceTrial.shared

    var body: some View {
        Section {
            Picker(selection: $trial.playerOpening) {
                ForEach(InterfaceTrial.PlayerOpening.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
            } label: { Text(verbatim: "Opening the player") }
            Picker(selection: $trial.scrollHiding) {
                ForEach(InterfaceTrial.ScrollHiding.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
            } label: { Text(verbatim: "Hide when scrolling") }
            Picker(selection: $trial.prominentTab) {
                ForEach(InterfaceTrial.ProminentTab.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
            } label: { Text(verbatim: "Tab that stands out") }
        } header: {
            Text(verbatim: "iOS 27 trial")
        } footer: {
            Text(verbatim: "The first choice in each list is how Hi-MD works today.")
        }
        .tint(.primary)
    }
}

extension View {
    /// Applies the trial's scrolling choice to one page. It has to be on the page, inside the
    /// NavigationStack: around the stack it does nothing.
    func trialTitleBarHiding() -> some View {
        modifier(TrialTitleBarHiding())
    }
}

private struct TrialTitleBarHiding: ViewModifier {
    func body(content: Content) -> some View {
        let hidesTitleBar = InterfaceTrial.shared.scrollHiding != .tabBar
        let bar = content
            .toolbarMinimizationBehavior(hidesTitleBar ? .onScrollDown : .automatic, for: .navigationBar)
        if #available(iOS 27.1, *) {
            // In landscape, keep the tab bar and the mini player over a page's own buttons.
            bar.toolbarVerticalCompressionBehavior(hidesTitleBar ? .prefersTabBar : .automatic)
        } else {
            bar
        }
    }
}
#endif
