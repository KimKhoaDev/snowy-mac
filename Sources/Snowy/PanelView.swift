import SnowCore
import SwiftUI

/// Everything Snowy shows from the menu bar. Pages push sideways inside the same panel,
/// so nothing but the scene editor needs a window of its own.
struct SnowyPanelView: View {
    @ObservedObject var model: SnowyPanelModel
    @ObservedObject var updater: SnowyUpdater
    var settings: DecorationSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            page
                .id(model.page)
                .transition(transition)
        }
        .frame(width: MenuBarPanelController.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            model.onContentHeight?(height)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.28), value: model.page)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var page: some View {
        switch model.page {
        case .home: PanelHomePage(model: model, updater: updater, settings: settings)
        case .wind: PanelWindPage(model: model)
        case .wallpapers: PanelWallpapersPage(model: model)
        case .decorations: PanelDecorationsPage(model: model, settings: settings)
        case .releaseNotes: PanelReleaseNotesPage(model: model, provider: model.releaseNotes, updater: updater)
        case .guide: PanelGuidePage(model: model)
        case .welcome: PanelWelcomePage(model: model)
        }
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .offset(x: model.movingForward ? 34 : -34).combined(with: .opacity),
                           removal: .opacity)
    }
}

// MARK: - Home

private struct PanelHomePage: View {
    @ObservedObject var model: SnowyPanelModel
    @ObservedObject var updater: SnowyUpdater
    var settings: DecorationSettings
    @State private var snowfallBounce = 0
    @State private var toolWiggle = 0
    @AppStorage("smoothMotion") private var smoothMotion = true

    var body: some View {
        VStack(spacing: 10) {
            SnowGlobe(snowfall: model.snowfall, wind: model.wind, paused: model.paused,
                      isVisible: model.isVisible, clearCount: model.clearCount,
                      pieces: globePieces, status: model.status?.text ?? model.greeting)

            if let version = updater.availableVersion {
                UpdateBanner(version: version, updater: updater) { model.navigate(to: .releaseNotes) }
            }

            Group {
                HStack(spacing: 10) {
                    PanelTile(title: "Snow", subtitle: model.paused ? "On a break" : "Falling",
                              isOn: !model.paused, action: model.togglePause) {
                        Image(systemName: model.paused ? "moon.zzz.fill" : "snowflake")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .keyboardShortcut("p")
                    .accessibilityLabel(model.paused ? "Resume snow" : "Pause snow")

                    PanelTile(title: "Clear Snow", subtitle: "Start fresh", isOn: false, action: model.clear) {
                        Image(systemName: "wind")
                            .symbolEffect(.bounce, value: model.clearCount)
                    }
                    .keyboardShortcut("k")
                    .accessibilityLabel("Clear settled snow")
                }

                PanelModule(title: "Snowfall") {
                    HStack(spacing: 4) {
                        ForEach(Snowfall.allCases, id: \.self) { amount in
                            PanelChip(title: amount.rawValue, isSelected: model.snowfall == amount) {
                                if model.snowfall != amount { snowfallBounce += 1 }
                                model.setSnowfall(amount)
                            } icon: {
                                FlakeCluster(count: amount.flakes,
                                             bounce: model.snowfall == amount ? snowfallBounce : 0)
                            }
                        }
                    }
                }

                PanelModule(title: "Sweep with") {
                    HStack(spacing: 4) {
                        ForEach(SnowTool.allCases, id: \.self) { tool in
                            PanelChip(title: tool.displayName, caption: tool.caption,
                                      isSelected: model.tool == tool) {
                                if model.tool != tool { toolWiggle += 1 }
                                model.setTool(tool)
                            } icon: {
                                ToolIcon(tool: tool, wiggle: model.tool == tool ? toolWiggle : 0)
                            }
                        }
                    }
                }

                PanelModule(title: "Play") {
                    Button("Snowball fight & snowman builder") {
                        model.onClose?()
                        SnowPlay.shared.start()
                    }
                    .frame(maxWidth: .infinity)
                }

                PanelModule(title: "Feel") {
                    TuningControls()
                }

                PanelModule {
                    VStack(spacing: 0) {
                        PanelRow(title: "Wind", detail: model.wind.moodLine,
                                 spokenDetail: model.wind.spokenDescription) {
                            model.navigate(to: .wind)
                        } icon: {
                            WindDial(wind: model.wind)
                        }
                        PanelRow(title: "Wallpaper", detail: "Pick a winter backdrop") {
                            model.navigate(to: .wallpapers)
                        } icon: {
                            Image(systemName: "photo.on.rectangle")
                        }
                        PanelRow(title: "Decorations", detail: decorationSummary) {
                            model.navigate(to: .decorations)
                        } icon: {
                            Image(systemName: "tree")
                        }
                    }
                    .padding(-4)
                }
            }
            .disabled(!model.available)

            PanelFooter(model: model)
        }
        .padding(12)
    }

    private var decorationSummary: String {
        if settings.usesCustomScenes { return "Your own scene" }
        return settings.layout == .none ? "Just the snow" : settings.layout.title
    }

    /// The globe shows what's on the desktop, or a lone snowman when nothing is.
    private var globePieces: [CGImage] {
        var ids: [String] = []
        if settings.usesCustomScenes {
            for scene in settings.scenes.values {
                for prop in scene.props where !ids.contains(prop.assetID) { ids.append(prop.assetID) }
            }
            ids.sort()
        } else {
            ids = settings.layout.pieces.map(\.id)
        }
        let images = ids.prefix(3).compactMap { DecorationCatalog.piece($0)?.image }
        if !images.isEmpty { return images }
        return [DecorationCatalog.piece("Snowman")?.image].compactMap { $0 }
    }
}

extension Snowfall {
    fileprivate var flakes: Int {
        switch self {
        case .light: 1
        case .steady: 2
        case .flurry: 3
        }
    }
}

extension SnowTool {
    var displayName: String { self == .glove ? "Mitten" : "Shovel" }
    fileprivate var caption: String { self == .glove ? "Gentle brush" : "Clear a path" }
}

private struct UpdateBanner: View {
    let version: String
    @ObservedObject var updater: SnowyUpdater
    var showNotes: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "gift.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Snowy \(version) is here")
                    .font(.system(size: 12, weight: .semibold))
                Button("See what’s new", action: showNotes)
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
            Spacer(minLength: 6)
            Button(updater.isUpdating ? "Updating…" : "Update") { updater.install() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!updater.canInstall)
                .help("Download and install Snowy \(version)")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.accentColor.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

private struct PanelFooter: View {
    @ObservedObject var model: SnowyPanelModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heartBeat = 0

    var body: some View {
        HStack(spacing: 2) {
            Button(action: model.openSupport) {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Color(red: 0.95, green: 0.4, blue: 0.5))
                        .symbolEffect(.bounce, value: heartBeat)
                    Text("Drop some coins")
                }
                .font(.system(size: 12))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .onHover { inside in if inside && !reduceMotion { heartBeat += 1 } }
            .help("Support Snowy on the website")

            Spacer()
            FooterIcon(symbol: "sparkles", label: "What’s New") { model.navigate(to: .releaseNotes) }
            FooterIcon(symbol: "questionmark.circle", label: "Guide") { model.navigate(to: .guide) }
            FooterIcon(symbol: "power", label: "Quit Snowy") { model.onQuit?() }
                .keyboardShortcut("q")
        }
        .padding(.horizontal, -2)
    }
}

private struct FooterIcon: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 26, height: 24)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.09 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Building blocks

/// A rounded platter, like a Control Center module.
struct PanelModule<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PanelPlatter())
    }
}

struct PanelPlatter: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
            }
    }
}

/// The accent circle Control Center uses for things that are on.
struct ToggleCircle<Icon: View>: View {
    var isOn: Bool
    var size: CGFloat = 30
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        icon()
            .font(.system(size: size * 0.45, weight: .medium))
            // A concrete label color keeps drawn icons as bright as symbols on vibrant glass.
            .foregroundStyle(isOn ? Color.white : Color(nsColor: .labelColor))
            .frame(width: size, height: size)
            .background(Circle().fill(isOn ? Color.accentColor : Color.primary.opacity(0.09)))
            .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

private struct PanelTile<Icon: View>: View {
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ToggleCircle(isOn: isOn, icon: icon)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(PanelPlatter())
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(subtitle)
    }
}

private struct PanelChip<Icon: View>: View {
    let title: String
    var caption: String?
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ToggleCircle(isOn: isSelected, size: 34, icon: icon)
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                if let caption {
                    Text(caption)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
        .accessibilityHint(caption ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct PanelRow<Icon: View>: View {
    let title: String
    var detail: String?
    var spokenDetail: String?
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon()
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.09)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if let detail {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(spokenDetail ?? detail ?? "")
    }
}

struct PanelPageHeader<Trailing: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .help("Back")
            .accessibilityLabel("Back")
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            trailing()
        }
    }
}

extension PanelPageHeader where Trailing == EmptyView {
    init(title: String, back: @escaping () -> Void) {
        self.init(title: title, back: back) { EmptyView() }
    }
}

/// A gentle press-in, like Control Center's controls.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Little drawings

private struct FlakeCluster: View {
    let count: Int
    let bounce: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: [(x: CGFloat, y: CGFloat, size: CGFloat)] {
        switch count {
        case 1: [(0, 0, 14)]
        case 2: [(-4, -3, 11), (5, 4, 9)]
        default: [(-5, -4, 10), (5, -2, 8), (-1, 6, 9)]
        }
    }

    var body: some View {
        ZStack {
            ForEach(Array(layout.enumerated()), id: \.offset) { _, flake in
                Image(systemName: "snowflake")
                    .font(.system(size: flake.size, weight: .semibold))
                    .offset(x: flake.x, y: flake.y)
            }
        }
        .symbolEffect(.bounce, value: reduceMotion ? 0 : bounce)
        .accessibilityHidden(true)
    }
}

private struct ToolIcon: View {
    let tool: SnowTool
    let wiggle: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if tool == .glove { MittenIcon() } else { ShovelIcon() }
        }
        .frame(width: 17, height: 17)
        .phaseAnimator([0.0, -16, 11, 0], trigger: reduceMotion ? 0 : wiggle) { content, angle in
            content.rotationEffect(.degrees(angle), anchor: .bottom)
        } animation: { _ in .spring(duration: 0.16, bounce: 0.3) }
        .accessibilityHidden(true)
    }
}

/// A knit mitten: Snowy's gentle glove.
private struct MittenIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height) / 20
            ZStack(alignment: .topLeading) {
                Capsule()
                    .frame(width: 5 * s, height: 9 * s)
                    .rotationEffect(.degrees(-32))
                    .offset(x: 2.2 * s, y: 5.5 * s)
                UnevenRoundedRectangle(topLeadingRadius: 5 * s, bottomLeadingRadius: 1 * s,
                                       bottomTrailingRadius: 1 * s, topTrailingRadius: 5 * s)
                    .frame(width: 10 * s, height: 13 * s)
                    .offset(x: 6 * s, y: 1 * s)
                RoundedRectangle(cornerRadius: 1.4 * s)
                    .frame(width: 12 * s, height: 5 * s)
                    .offset(x: 5 * s, y: 14.5 * s)
            }
        }
    }
}

private struct ShovelIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height) / 20
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 1 * s)
                    .frame(width: 7 * s, height: 2.2 * s)
                    .offset(x: 6.5 * s, y: 0)
                Rectangle()
                    .frame(width: 2 * s, height: 10 * s)
                    .offset(x: 9 * s, y: 1.5 * s)
                ShovelBlade()
                    .frame(width: 10 * s, height: 9 * s)
                    .offset(x: 5 * s, y: 10.5 * s)
            }
            .rotationEffect(.degrees(28))
        }
    }
}

private struct ShovelBlade: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY * 0.55))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                          control: CGPoint(x: rect.maxX, y: rect.maxY * 0.92))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY * 0.55),
                          control: CGPoint(x: rect.minX, y: rect.maxY * 0.92))
        path.closeSubpath()
        return path
    }
}

/// A tiny compass: the arrow points where the wind blows and grows with its strength.
struct WindDial: View {
    let wind: WindSettings

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                .frame(width: 20, height: 20)
            if wind.speedFraction < 0.01 {
                Circle().fill(Color.accentColor).frame(width: 4, height: 4)
            } else {
                Image(systemName: "arrow.up")
                    .font(.system(size: 7 + 5 * CGFloat(wind.speedFraction), weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .rotationEffect(.degrees(Double(wind.headingDegrees)))
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.35), value: wind)
        .accessibilityHidden(true)
    }
}

extension Notification.Name {
    static let snowyTuningChanged = Notification.Name("snowyTuningChanged")
}

private struct TuningControls: View {
    @AppStorage("smoothMotion") private var smoothMotion = true
    @AppStorage("toolScale") private var toolScale = 1.0
    @AppStorage("toolStrength") private var toolStrength = 1.0
    @AppStorage("shovelScale") private var shovelScale = 1.0
    @AppStorage("fallSpeed") private var fallSpeed = 1.0
    @AppStorage("flakeAmount") private var flakeAmount = 1.0
    @AppStorage("flakeSize") private var flakeSize = 1.0
    @AppStorage("pileSpeed") private var pileSpeed = 1.0
    @AppStorage("gustStrength") private var gustStrength = 1.0
    @AppStorage("snowOpacity") private var snowOpacity = 1.0
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Smooth motion (60 fps)", isOn: $smoothMotion)
            DisclosureGroup("More settings", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 2) {
                    row("Mitten size", $toolScale, 0.5...2)
                    row("Mitten strength", $toolStrength, 0.5...2.5)
                    row("Shovel size", $shovelScale, 0.5...2)
                    row("Fall speed", $fallSpeed, 0.25...2)
                    row("Flake amount", $flakeAmount, 0.1...1)
                    row("Flake size", $flakeSize, 0.5...2.5)
                    row("Piling speed", $pileSpeed, 0...4)
                    row("Gusts", $gustStrength, 0...4)
                    row("Snow opacity", $snowOpacity, 0.2...1)
                    Button("Reset to defaults", action: reset)
                }
            }
        }
        .font(.system(size: 12))
        .onChange(of: [smoothMotion ? 1 : 0, toolScale, toolStrength, shovelScale, fallSpeed,
                       flakeAmount, flakeSize, pileSpeed, gustStrength, snowOpacity]) {
            NotificationCenter.default.post(name: .snowyTuningChanged, object: nil)
        }
    }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 100, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }

    private func reset() {
        smoothMotion = true
        toolScale = 1; toolStrength = 1; shovelScale = 1; fallSpeed = 1
        flakeAmount = 1; flakeSize = 1; pileSpeed = 1; gustStrength = 1; snowOpacity = 1
    }
}
