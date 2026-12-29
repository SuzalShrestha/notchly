import SwiftUI

/// `Notchly --snapshot <dir>`: renders notch states to PNGs for visual checks without screen capture.
@MainActor
enum Snapshot {
    static func run(to dir: String) {
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let notch = CGSize(width: 185, height: 32)   // 14" MacBook Pro camera housing

        /// AppKit render: unlike ImageRenderer it draws ScrollView content (the agents checklist and grid).
        func renderHosted(_ name: String, _ model: NotchModel) {
            let size = CGSize(width: 900, height: model.shapeSize.height + 30)
            let host = NSHostingView(rootView: ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: 0x3B1278), Color(hex: 0x12061F)], startPoint: .top, endPoint: .bottom)
                NotchRootView(model: model)
            }.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("fail", name); return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
            print("wrote", name)
        }

        func render(_ name: String, _ model: NotchModel, wallpaper: Bool = true) {
            let size = CGSize(width: 900, height: model.isOpen ? model.shapeSize.height + 30 : 70)
            let view = ZStack(alignment: .top) {
                if wallpaper {
                    LinearGradient(colors: [Color(hex: 0x3B1278), Color(hex: 0x12061F)], startPoint: .top, endPoint: .bottom)
                }
                NotchRootView(model: model)
            }
            .frame(width: size.width, height: size.height)
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let img = r.nsImage, let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { print("fail", name); return }
            try? png.write(to: out.appendingPathComponent("\(name).png"))
            print("wrote", name)
        }

        let closed = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
        render("closed", closed)
        let pill = NotchModel(screenID: 0, notchSize: CGSize(width: 200, height: 24), hasPhysicalNotch: false)
        render("closed-notchless", pill)

        LiveActivityCenter.shared.show(LiveActivity(
            kind: .batteryVisualizer, priority: 50, leadingWidth: 64, trailingWidth: 44,
            leading: AnyView(Text("Charging").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.green)),
            trailing: AnyView(Text("82%").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.green))))
        render("closed-activity", closed)
        LiveActivityCenter.shared.remove(.batteryVisualizer)

        let center = LiveActivityCenter.shared
        center.show(BluetoothMonitor.activity(BluetoothDevice(name: "AirPods", kind: "Headphones", batteries: [("Left", 74)])))
        render("closed-bluetooth", closed)
        center.remove(.bluetooth)
        center.show(Downloads.activity([3_000_000, 1_500_000]))
        render("closed-downloads", closed)
        center.remove(.fileDownloading)
        VolumeService.shared.showLevel()
        render("closed-volume", closed)
        center.remove(.hud)

        // The open notch in the Glass look (macOS 26).
        if NotchLook.glassAvailable {
            Settings.general.value.openLook = .glass
            let g = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
            g.isOpen = true
            renderHosted("open-nook-glass", g)
            Settings.general.value.openLook = .black
        }

        let editor = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
        editor.isOpen = true
        editor.editingWidgets = true
        renderHosted("edit-widgets", editor)

        // Drag Shelf, empty and holding files; drawn by AppKit (its drop target is an AppKit view).
        func hosted(_ name: String, size: CGSize = CGSize(width: 260, height: 174), view: AnyView? = nil) {
            let view = view ?? AnyView(DragShelfView().frame(width: 236, height: 150))
            let host = NSHostingView(rootView: view.padding(12)
                .frame(width: size.width, height: size.height).background(Color(hex: 0x2A1650)).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("fail", name); return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
            print("wrote", name)
        }
        hosted("organization-usage", size: CGSize(width: 176, height: 184), view: AnyView(WidgetCard {
            VStack(alignment: .leading, spacing: Space.s) {
                WidgetHeader(symbol: "sparkles", title: "AI Usage")
                OrganizationSummary(provider: .anthropic, report: OrganizationReport(tokens: 23100, dollars: 3.72, rate: "Demo · 50 requests/min", asOf: Date(timeIntervalSince1970: 1735732800)),
                                    local: AIProviderStatus(provider: .codex, detected: true, tokenCost: .init(todayTokens: 2300, last30DaysTokens: 64000)))
            }.foregroundStyle(.white)
        }.background(Color.black)))
        hosted("organization-connect", size: CGSize(width: 550, height: 238), view: AnyView(OrganizationCard()))
        hosted("video-download", size: CGSize(width: 712, height: 176), view: AnyView(VideoForm()))
        hosted("app-mixer", size: CGSize(width: 712, height: 184), view: AnyView(MixerPanel(preview: [
            MixChannel(id: 1, name: "Music", gain: 0.64), MixChannel(id: 2, name: "Safari", gain: 0.35),
            MixChannel(id: 3, name: "Podcasts", gain: 1)])))
        hosted("messages", size: CGSize(width: 712, height: 184), view: AnyView(MessagesPanel(preview: [
            ChatLine(id: 1, chat: "a", name: "Alex", text: "See you at six!", mine: false),
            ChatLine(id: 2, chat: "a", name: "Alex", text: "Meet at the gallery?", mine: true),
            ChatLine(id: 3, chat: "b", name: "Studio", text: "Hello", mine: false)])))
        hosted("drag-shelf-empty")
        DragShelfStore.shared.add([URL(fileURLWithPath: "/System/Applications/Notes.app"), URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")])
        hosted("drag-shelf-files")
        DragShelfStore.shared.close()

        // A permission request in the notch (hand-made Claude Code PermissionRequest input).
        let request = ApprovalRequest(json: Data(#"{"notchly":{"agent":"-","event":"approve","wait":"90"},"payload":{"session_id":"demo","cwd":"/Users/demo/notchly","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf build && swift build -c release","description":"Clean and build the release app"}}}"#.utf8))!
        hosted("approval-card", size: CGSize(width: 460, height: 230), view: AnyView(ApprovalCard(request: request).frame(width: 436).background(Color.black)))

        // Calendar before access is granted, then the agenda with sample events (the widgets below use them too).
        let access = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
        access.mode = .calendar
        access.isOpen = true
        renderHosted("open-calendar-access", access)
        CalendarService.shared.seedDemo()
        ClipboardStore.shared.seedDemo()

        for mode in NotchMode.allCases {
            let m = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
            m.mode = mode
            m.isOpen = true
            renderHosted("open-\(mode.rawValue)", m)
        }
        for w in NookWidget.allCases {
            let r = ImageRenderer(content: NookWidgetView(widget: w)
                .frame(width: w.units * 40, height: 156).padding(10).background(.black)
                .environment(NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true))
                .preferredColorScheme(.dark))
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: out.appendingPathComponent("widget-\(w.rawValue).png"))
            }
        }
        func save<V: View>(_ name: String, _ view: V) {
            let r = ImageRenderer(content: view.preferredColorScheme(.dark))
            r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: out.appendingPathComponent("\(name).png"))
                print("wrote", name)
            } else { print("fail", name) }
        }

        // Closed notch while an agent needs you (pet wing).
        AgentStore.shared.refreshActivities()
        render("closed-agent-alert", NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true))

        // Agents tab in the Grid layout (restored afterwards so a local run keeps the user's choice).
        let layout = AgentsFeature.settings.value.layout
        AgentsFeature.settings.value.layout = .grid
        let grid = NotchModel(screenID: 0, notchSize: notch, hasPhysicalNotch: true)
        grid.mode = .agents
        grid.isOpen = true
        renderHosted("open-agents-grid", grid)
        AgentsFeature.settings.value.layout = .focus
        renderHosted("open-agents-focus", grid)
        AgentsFeature.settings.value.layout = layout

        // Contact sheets: every mood for every mascot, and every act for Claude (posed mid-motion, not animated).
        func tile(_ h: Harness, _ mood: PetMood, _ label: String, t: Double = 0.6, age: Double = 99) -> some View {
            VStack(spacing: 4) {
                Canvas { g, sz in PetPainter(mood: mood, sprite: .of(h), t: t, age: age).draw(&g, sz) }.frame(width: 110, height: 110)
                Text(label).font(Theme.caption).foregroundStyle(.white).lineLimit(1)
            }
            .frame(width: 118)
        }
        let moods: [(String, PetMood)] = [("sleeping", .sleeping), ("idle", .idle), ("thinking", .thinking), ("reading", .working(.read)),
                                          ("building", .working(.build)), ("alert", .alert), ("celebrating", .celebrating),
                                          ("oops", .oops), ("stopped", .stopped)]
        save("pet-moods", VStack(alignment: .leading, spacing: 8) {
            ForEach(Harness.allCases, id: \.self) { h in
                HStack(spacing: 4) { ForEach(moods.indices, id: \.self) { i in tile(h, moods[i].1, "\(h.short) \(moods[i].0)") } }
            }
        }.padding(16).background(.black))
        save("pet-acts", VStack(alignment: .leading, spacing: 8) {
            ForEach([Array(PetAct.allCases.prefix(9)), Array(PetAct.allCases.dropFirst(9))], id: \.self) { row in
                HStack(spacing: 4) { ForEach(row, id: \.self) { a in tile(.claude, .working(a), a.rawValue, t: 1.15) } }
            }
        }.padding(16).background(.black))

        // Settings panes, drawn by AppKit like the real window.
        for section in SettingsSection.allCases {
            SettingsRouter.shared.section = section
            let size = CGSize(width: 820, height: 600)
            let host = NSHostingView(rootView: SettingsRootView().frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("settings-\(section.rawValue).png"))
                print("wrote settings-\(section.rawValue)")
            }
        }
        SettingsRouter.shared.section = .general

        for page in OnboardingPage.allCases {
            save("onboarding-\(page.rawValue + 1)", OnboardingView(page: page) { _ in })
        }
        print("snapshot: done")
    }

    /// `Notchly --pet-reel <dir>`: a storyboard of every mascot through each mood and act, one PNG per
    /// frame at 30 fps, for an animator's frame-by-frame review (verify.sh encodes it with ffmpeg).
    static func reel(to dir: String) {
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let story: [(String, PetMood, Double)] = [
            ("sleeping", .sleeping, 1.6), ("wakes up, thinking", .thinking, 1.8), ("reading", .working(.read), 1.6),
            ("editing", .working(.edit), 1.3), ("running a command", .working(.terminal), 1.3), ("building", .working(.build), 1.4),
            ("running tests", .working(.test), 1.4), ("a step failed", .oops, 1.6), ("searching", .working(.search), 1.4),
            ("researching", .working(.web), 1.4), ("asking a helper", .working(.helper), 1.4), ("installing", .working(.install), 1.4),
            ("shipping", .working(.ship), 1.6), ("needs you", .alert, 2.0), ("you stopped it", .stopped, 2.0),
            ("thinking again", .thinking, 1.0), ("done!", .celebrating, 2.4), ("idle", .idle, 3.0),
        ]
        let fps = 30.0
        var frame = 0, start = 0.0
        var previous: PetMood?
        for (label, mood, length) in story {
            for i in 0..<Int(length * fps) {
                let age = Double(i) / fps, t = 1000 + start + age
                let view = VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        ForEach(Harness.allCases, id: \.self) { h in
                            Canvas { g, sz in PetPainter(mood: mood, sprite: .of(h), t: t, from: previous, age: age).draw(&g, sz) }
                                .frame(width: 150, height: 150)
                        }
                    }
                    Text("\(label)  ·  \(String(format: "%.2f", start + age)) s").font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .frame(width: 900, height: 200).background(Color(hex: 0x0B0B0D))
                let r = ImageRenderer(content: view.preferredColorScheme(.dark))
                r.scale = 1
                if let tiff = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: out.appendingPathComponent(String(format: "f%04d.png", frame)))
                }
                frame += 1
            }
            start += length
            previous = mood
        }
        print("reel: \(frame) frames")
    }
}
