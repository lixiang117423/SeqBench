import SwiftUI

/// Apple HIG / Liquid Glass 视觉修饰符（macOS 26+ 原生 .glassEffect，低版本优雅回退毛玻璃材质）
public extension View {
    /// 悬浮功能控制条（工具栏、状态胶囊、任务浮层）
    @ViewBuilder
    func seqGlassBar(cornerRadius: CGFloat = 13) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.06), radius: 8, y: 2)
        }
        #else
        self
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 8, y: 2)
        #endif
    }

    /// 悬浮可交互液态玻璃胶囊（用于标签页与主要浮空操作组）
    @ViewBuilder
    func seqInteractiveGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            self
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.06), radius: 6, y: 1)
        }
        #else
        self
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 6, y: 1)
        #endif
    }

    /// 悬浮胶囊导航或状态徽标
    @ViewBuilder
    func seqGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self
                .glassEffect(.regular, in: .capsule)
        } else {
            self
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.05), radius: 6, y: 1)
        }
        #else
        self
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 6, y: 1)
        #endif
    }

    /// 内容层不透明分组卡片（遵循 Apple HIG：内容层不使用 Liquid Glass，保持高对比度与纯净层级）
    func seqContentCard(cornerRadius: CGFloat = 16) -> some View {
        self
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 10, y: 3)
    }

    /// 隐藏系统默认实色窗口工具栏底板，消除与侧栏交界处的台阶错位
    @ViewBuilder
    func seqTransparentWindowToolbar() -> some View {
        if #available(macOS 15.0, *) {
            self.toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            self
        }
    }

    /// 主强调按钮（macOS 26+ 使用原生 glassProminent）
    @ViewBuilder
    func seqProminentGlassButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    /// 轻量毛玻璃按钮（macOS 26+ 使用原生 glass）
    @ViewBuilder
    func seqSubtleGlassButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}

/// macOS 26+ 原生 GlassEffectContainer 包装器，使相邻液态玻璃胶囊产生折射融合效果
struct SeqGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// 应用内高精度矢量 Logo（与桌面 AppIcon.icns 视觉 1:1 统一）
struct SeqBenchLogoView: View {
    var size: CGFloat = 76

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.04, green: 0.12, blue: 0.26),
                            Color(red: 0.06, green: 0.30, blue: 0.50),
                            Color(red: 0.07, green: 0.56, blue: 0.48)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.26), lineWidth: max(1, size * 0.015))
                )
                .shadow(color: Color(red: 0.04, green: 0.24, blue: 0.36).opacity(0.32), radius: size * 0.16, y: size * 0.08)

            // 顶部液态高光
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.28), Color.clear],
                        center: .top,
                        startRadius: 2,
                        endRadius: size * 0.72
                    )
                )

            // 四色碱基对齐横条 + 极简双螺旋折线
            VStack(spacing: size * 0.075) {
                baseBar(color: Color(red: 1.0, green: 0.88, blue: 0.20), widthRatio: 0.54)
                baseBar(color: Color(red: 0.94, green: 0.26, blue: 0.30), widthRatio: 0.40)
                baseBar(color: Color(red: 0.20, green: 0.82, blue: 0.44), widthRatio: 0.46)
                baseBar(color: Color(red: 0.24, green: 0.56, blue: 0.98), widthRatio: 0.54)
            }
            .padding(.vertical, size * 0.14)
        }
        .frame(width: size, height: size)
    }

    private func baseBar(color: Color, widthRatio: CGFloat) -> some View {
        HStack(spacing: size * 0.045) {
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: size * 0.09, height: size * 0.09)
            Capsule()
                .fill(color)
                .frame(width: size * widthRatio, height: size * 0.095)
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7))
            Circle()
                .fill(Color.white.opacity(0.82))
                .frame(width: size * 0.09, height: size * 0.09)
        }
    }
}
