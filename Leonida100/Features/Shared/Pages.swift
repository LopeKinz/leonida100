import SwiftUI

/// First page of a tab: night water behind it, back to the top when the tab is tapped again.
/// The content sits in a lazy stack, so long lists can go straight into it.
struct RootPage<Content: View>: View {
    let tab: AppTab
    /// The first element is a map or photo that runs up behind the status bar.
    var hasHero = false
    @ViewBuilder let content: Content
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heroIsGone = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("top")
                    content
                }
                .padding(.bottom, 32)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < -120 } action: { heroIsGone = $0 }
            }
            .ignoresSafeArea(edges: hasHero ? .top : [])
            .pageBackground()
            .overlay(alignment: .bottom) { TabBarBacking() }
            .safeAreaInset(edge: .bottom, spacing: 0) { UndoToast() }
            .calmMotion()
            // Without a navigation bar the text would scroll through the clock.
            .overlay(alignment: .top) {
                if tab != .search {
                    Color.clear.frame(height: 0).background(Color.page, ignoresSafeAreaEdges: .top)
                        .opacity(heroIsGone || !hasHero ? 1 : 0)
                        .animation(.easeInOut(duration: 0.2), value: heroIsGone)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: router.scrollToTop[tab]) { withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo("top", anchor: .top) } }
        }
    }
}

/// Pushed screen: a header that may run behind the clear navigation bar, the name moving into
/// the bar once the header has scrolled away, and the main actions pinned in thumb reach.
struct DetailPage<Header: View, Content: View, Actions: View, Tools: View>: View {
    let title: String
    /// The header starts with a map or photo.
    var hasHero = false
    /// Hundreds of rows. Every other page is laid out at once: a lazy stack froze some of them in the middle of a swipe.
    var isLong = false
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions
    /// Button or menu at the top right.
    @ViewBuilder let tools: Tools
    @State private var headerIsGone = false

    private var hasActions: Bool { Actions.self != EmptyView.self }

    @ViewBuilder private var rows: some View {
        header
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < 100 } action: { headerIsGone = $0 }
        content
    }

    var body: some View {
        ScrollView {
            Group {
                if isLong { LazyVStack(alignment: .leading, spacing: 0) { rows } } else { VStack(alignment: .leading, spacing: 0) { rows } }
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: hasHero ? .top : [])
        .pageBackground()
        .overlay(alignment: .bottom) { if !hasActions { TabBarBacking() } }
        .calmMotion()
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoToast() }
        .safeAreaInset(edge: .bottom, spacing: 0) { if hasActions { ActionBar { actions } } }
        .toolbar(hasActions ? .hidden : .automatic, for: .tabBar)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(.headline).foregroundStyle(.ink).lineLimit(1)
                    .opacity(headerIsGone ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: headerIsGone)
            }
            ToolbarItem(placement: .topBarTrailing) { tools }
        }
        .modifier(ClearBar(isClear: hasHero && !headerIsGone))
    }
}

/// Keep scrolling rows out of the floating tab labels, including under Reduce Transparency.
private struct TabBarBacking: View {
    var body: some View {
        LinearGradient(colors: [.clear, .page], startPoint: .top, endPoint: .bottom)
            .frame(height: 10)
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: 0).background(Color.page, ignoresSafeAreaEdges: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension DetailPage where Actions == EmptyView {
    init(title: String, hasHero: Bool = false, isLong: Bool = false, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content, @ViewBuilder tools: () -> Tools) {
        self.init(title: title, hasHero: hasHero, isLong: isLong, header: header, content: content, actions: { EmptyView() }, tools: tools)
    }
}

/// With Reduce Motion every animated change on a page becomes a short fade: rows close up at once instead of sliding.
private struct CalmMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { if reduceMotion, $0.animation != nil { $0.animation = .easeInOut(duration: 0.15) } }
    }
}

private extension View {
    func calmMotion() -> some View { modifier(CalmMotion()) }
}

/// iOS 26 bars are clear by themselves; before that the background is switched off over a hero.
private struct ClearBar: ViewModifier {
    let isClear: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .toolbarBackground(Color.page, for: .navigationBar)
                .toolbarBackground(isClear ? .hidden : .visible, for: .navigationBar)
        }
    }
}

/// Blends a map or photo into the page: darker under the status bar, dissolved at the bottom.
struct HeroScrim: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .page.opacity(0), location: 0.52), .init(color: .page.opacity(0.9), location: 0.84),
                                   .init(color: .page, location: 1)], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [.init(color: .page.opacity(0.78), location: 0), .init(color: .page.opacity(0), location: 0.32)],
                           startPoint: .top, endPoint: .bottom)
                .staysOnPull()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// Pulling a page down past its top. The view has to be as tall as the hero, at the top of the page.
extension View {
    /// Stays under the status bar while everything else moves down.
    func staysOnPull() -> some View {
        visualEffect { content, proxy in content.offset(y: -max(0, proxy.frame(in: .scrollView).minY)) }
    }

    /// Fills the gap by growing. For photos; a map would blow up its names.
    func growsOnPull() -> some View {
        visualEffect { content, proxy in
            content.scaleEffect(1 + max(0, proxy.frame(in: .scrollView).minY) / max(1, proxy.size.height), anchor: .bottom)
        }
    }
}

/// Clips at the sides and at the bottom, but lets a map go on above the page.
struct OpenTop: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - Space.pull, width: rect.width, height: rect.height + Space.pull))
    }
}

/// Heading plus content with the standard distance above it.
struct PageSection<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: Content

    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title, detail: detail)
            content
        }
        .padding(.top, Space.section)
    }
}

/// "…" menu of a detail screen.
struct ReportMenu: View {
    let name: String
    let id: String

    var body: some View {
        Menu {
            Link(destination: Feedback.wrongData(name, id: id)) { Label("Report a mistake", systemImage: "exclamationmark.bubble") }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
    }
}
