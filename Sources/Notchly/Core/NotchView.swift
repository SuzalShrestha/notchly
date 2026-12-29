import SwiftUI

struct NotchRootView: View {
    let model: NotchModel

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(bottomRadius: NotchShape.bottomRadius(height: size.height, notch: model.notchSize),
                               earRadius: NotchShape.earRadius(size: size, notch: model.notchSize))
        ZStack(alignment: .top) {
            NotchBody(shape: shape, isOpen: model.isOpen)
                .shadow(color: .black.opacity(model.isOpen ? 0.55 : 0), radius: 14, y: 6)
            if model.isOpen {
                OpenNotchContent(model: model, ear: shape.earRadius)
                    .transition(.asymmetric(
                        insertion: Motion.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.86, anchor: .top)).animation(Motion.open().delay(0.04)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                ClosedNotchContent(model: model, ear: shape.earRadius)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width + shape.earRadius * 2, height: size.height)
        .contentShape(shape)
        .onTapGesture { if !model.isOpen { model.open() } }
        .onChange(of: MessagesStore.shared.enabled) {
            if !MessagesStore.shared.enabled && model.utility == .messages { model.utility = nil }
        }
        .onChange(of: Mixer.shared.enabled) {
            if !Mixer.shared.enabled && model.utility == .mixer { model.utility = nil }
        }
        .environment(model)
        .preferredColorScheme(.dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Live activity wings beside the camera housing.
private struct ClosedNotchContent: View {
    let model: NotchModel
    let ear: CGFloat
    var body: some View {
        if !model.fullScreenApp, let a = LiveActivityCenter.shared.current {
            HStack(spacing: 0) {
                a.leading.frame(width: a.leadingWidth, alignment: .leading)
                Spacer(minLength: model.notchSize.width)
                a.trailing.frame(width: a.trailingWidth, alignment: .trailing)
            }
            .padding(.horizontal, Space.l + ear)
            .frame(height: model.notchSize.height)
            .id(a.kind)
            .transition(Motion.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
            // One VoiceOver element: what the wings say, named by the kind of activity.
            .accessibilityElement(children: .combine)
            .accessibilityHint(a.kind.title)
        }
    }
}

private struct OpenNotchContent: View {
    let model: NotchModel
    let ear: CGFloat

    var body: some View {
        let pad = Settings.general.value.contentPadding
        VStack(spacing: 0) {
            TopBar(model: model)
                .frame(height: model.topBarHeight)
            Group {
                if model.utility == .messages && MessagesStore.shared.enabled { MessagesPanel() }
                else if model.utility == .mixer && Mixer.shared.enabled { MixerPanel() }
                else { ModeContent(mode: model.mode) }
            }
                .frame(width: model.shapeSize.width - pad * 2, height: model.mode.contentSize.height)
                .padding(pad)
                .id(model.mode)
                .transition(.tab(forward: model.movesForward))
        }
        .padding(.horizontal, ear)
        .foregroundStyle(.white)
    }
}

private struct TopBar: View {
    let model: NotchModel
    private func utilityButton(_ panel: NotchUtility, _ icon: String, _ label: String) -> some View {
        let open = model.utility == panel
        return RoundButton(symbol: open ? "xmark" : icon, size: 24, label: open ? "Close " + label : label) {
            model.utility = open ? nil : panel
        }
    }
    var body: some View {
        HStack(spacing: 8) {
            NavigationDock(model: model)
            Spacer(minLength: model.hasPhysicalNotch ? model.notchSize.width + 16 : 16)
            if MessagesStore.shared.enabled { utilityButton(.messages, "message.fill", "Messages") }
            if Mixer.shared.enabled { utilityButton(.mixer, "slider.vertical.3", "App volume") }
            if model.utility == nil, model.mode == .nook, !model.editingWidgets {
                RoundButton(symbol: "slider.horizontal.3", size: 24, label: "Edit widgets") {
                    withAnimation(Motion.snappy) { model.editingWidgets = true }
                }
            }
            TopBarStatus()
            RoundButton(symbol: "gearshape.fill", size: 24) { AppDelegate.shared?.showSettings() }
        }
        .padding(.horizontal, 14)
        .padding(.top, model.hasPhysicalNotch ? 0 : 4)
    }
}

/// Tab switcher (NavigationDockSurface, styles compact / icons / dots).
private struct NavigationDock: View {
    let model: NotchModel
    @Namespace private var ns

    var body: some View {
        let style = Settings.general.value.navigationDockStyle
        let modes = NotchMode.allCases.filter { !Settings.general.value.hiddenModes.contains($0) }
        let agentAlert = AgentStore.shared.needsAttention
        HStack(spacing: style == .dots ? 6 : 2) {
            ForEach(modes) { mode in
                let selected = model.mode == mode
                let badge = mode == .agents && agentAlert && !selected
                Button { model.select(mode) } label: {
                    if style == .dots {
                        Circle().fill(badge ? Theme.warning : .white.opacity(selected ? 0.95 : 0.3)).frame(width: 6, height: 6)
                            .frame(width: 12, height: 20)
                    } else {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(selected ? 1 : 0.45))
                            .frame(width: 28, height: 22)
                            .background {
                                // One pill that slides between tabs instead of a fade per tab.
                                if selected && style == .compact {
                                    Capsule().fill(Theme.chipHover).matchedGeometryEffect(id: "selection", in: ns)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if badge { StatusDot(color: Theme.warning, size: 6, pulsing: true).offset(x: -3, y: 2) }
                            }
                    }
                }
                .buttonStyle(PressableStyle())
                .help("\(mode.title)  ⌘⌃\(mode.shortcutDigit)")
                .accessibilityLabel(badge ? "\(mode.title), needs your attention" : mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(style == .compact ? Theme.chip.opacity(0.6) : .clear, in: Capsule())
    }
}

/// Battery readout on the right of the top bar.
private struct TopBarStatus: View {
    var body: some View {
        let b = PowerMonitor.shared
        if b.hasBattery {
            HStack(spacing: 4) {
                Text("\(b.percent)%").font(Theme.caption.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText()).animation(Motion.respecting(Motion.snappy), value: b.percent)
                Image(systemName: b.symbol)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(b.isCharging ? Theme.green : (b.percent <= 20 ? .red : .white), .white.opacity(0.4))
            }
            .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// Routes the open notch to each feature's tab view.
struct ModeContent: View {
    let mode: NotchMode
    var body: some View {
        switch mode {
        case .nook: NookView()
        case .music: MusicView()
        case .calendar: CalendarTabView()
        case .tray: TrayView()
        case .prompter: PrompterView()
        case .clipboard: ClipboardView()
        case .agents: AgentsView()
        }
    }
}

/// The black notch, or glass while open when Settings › General › Look is Glass (macOS 26 and later).
private struct NotchBody: View {
    let shape: NotchShape
    let isOpen: Bool
    var body: some View {
        #if compiler(>=6.2)
        if isOpen, Settings.general.value.openLook == .glass, #available(macOS 26, *) {
            // A dark tint keeps white text readable on light wallpapers; the top stays black where it meets the housing.
            shape.fill(.clear)
                .glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 40)
                        .clipShape(shape).allowsHitTesting(false)
                }
        } else {
            shape.fill(Theme.panel)
        }
        #else
        shape.fill(Theme.panel)
        #endif
    }
}
