import SwiftUI

@MainActor @Observable final class Selection {
    var music = true
}

private struct SliderBackground: View {
    let selection: Selection
    @Namespace private var slider
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            forPage(true)
            forPage(false)
        }
        .padding(2)
        .background(.white.opacity(0.06), in: Capsule())
        .animation(reduceMotion ? nil : .timingCurve(0.22, 1.04, 0.36, 1, duration: 0.28), value: selection.music)
    }

    private func forPage(_ music: Bool) -> some View {
        Color.clear.frame(width: 34, height: 22)
            .overlay {
                if selection.music == music {
                    Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: "selection", in: slider)
                }
            }
    }
}

@MainActor final class PageSwitch: Canvas {
    private let selection = Selection()
    let musicButton: Control
    let tasksButton: Control
    private let pip = CALayer()

    init(select: @escaping (Bool) -> Void) {
        musicButton = Control(CGRect(x: 2, y: 2, width: 34, height: 22), "音乐", hover: 0.06) { select(true) }
        tasksButton = Control(CGRect(x: 36, y: 2, width: 34, height: 22), "任务", hover: 0.06) { select(false) }
        super.init(frame: CGRect(x: 20, y: 10, width: 72, height: 26))
        wantsLayer = true
        let background = NSHostingView(rootView: SliderBackground(selection: selection))
        background.frame = bounds
        addSubview(background)
        addSubview(musicButton)
        addSubview(tasksButton)
        pip.frame = CGRect(x: 59, y: 5, width: 4.5, height: 4.5)
        pip.cornerRadius = 2.25
        pip.backgroundColor = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1).cgColor
        layer?.addSublayer(pip)
    }

    required init?(coder: NSCoder) { nil }

    func show(music: Bool, available: Bool, urgent: Bool) {
        selection.music = music
        musicButton.isEnabled = available
        musicButton.icon("music.note", size: 12, color: ink(music ? 1 : 0.44))
        tasksButton.icon("text.alignleft", size: 12, color: ink(music ? 0.44 : 1))
        musicButton.setAccessibilitySelected(music)
        tasksButton.setAccessibilitySelected(!music)
        pip.isHidden = !music || !urgent
    }
}
