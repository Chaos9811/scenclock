#if canImport(SwiftUI)
import SwiftUI

/// 低频、确定性天气背景。粒子只位于下半屏，完全遵守 render plan 的静态降级。
public struct WeatherSceneView: View {
    public let plan: WeatherSceneRenderPlan

    public init(plan: WeatherSceneRenderPlan) { self.plan = plan }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: plan.motionMode == .staticGradient)) { context in
            GeometryReader { proxy in
                ZStack {
                    LinearGradient(
                        colors: gradientColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    ForEach(0..<plan.particleCount, id: \.self) { index in
                        Circle()
                            .fill(.white.opacity(plan.usesIncreasedContrast ? 0.72 : 0.42))
                            .frame(width: particleSize(index), height: particleSize(index))
                            .position(
                                x: proxy.size.width * horizontalPosition(index),
                                y: proxy.size.height * verticalPosition(index)
                            )
                            .offset(
                                x: plan.motionMode == .ambient ? ambientOffset(date: context.date, index: index) : 0
                            )
                    }
                }
                .clipped()
            }
        }
        .accessibilityHidden(true)
    }

    private var gradientColors: [Color] {
        switch plan.palette {
        case .dawn: return [Color.indigo.opacity(0.72), Color.orange.opacity(0.38)]
        case .clear: return [Color.blue.opacity(0.78), Color.cyan.opacity(0.34)]
        case .overcast: return [Color.gray.opacity(0.72), Color.blue.opacity(0.25)]
        case .rain: return [Color.indigo.opacity(0.78), Color.gray.opacity(0.48)]
        case .fog: return [Color.gray.opacity(0.62), Color.white.opacity(0.28)]
        case .wind: return [Color.teal.opacity(0.64), Color.gray.opacity(0.34)]
        case .snow: return [Color.blue.opacity(0.44), Color.white.opacity(0.52)]
        case .severe: return [Color.indigo.opacity(0.84), Color.red.opacity(0.18)]
        }
    }

    private func horizontalPosition(_ index: Int) -> Double {
        Double((index * 37 + 11) % 100) / 100.0
    }

    private func verticalPosition(_ index: Int) -> Double {
        let safeStart = max(0.5, plan.particleSafeAreaTopFraction)
        let normalized = Double((index * 53 + 7) % 100) / 100.0
        return safeStart + (1 - safeStart) * normalized
    }

    private func particleSize(_ index: Int) -> Double {
        Double(2 + (index % 4))
    }

    private func ambientOffset(date: Date, index: Int) -> Double {
        let phase = date.timeIntervalSinceReferenceDate * 0.2 + Double(index)
        return sin(phase) * 6
    }
}
#endif
