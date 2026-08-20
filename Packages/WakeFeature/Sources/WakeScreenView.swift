#if canImport(SwiftUI)
import DesignSystem
import MotionScenes
import SwiftUI

public struct WakeScreenView: View {
    public let state: WakeScreenViewState
    public let onConfirmAwake: () -> Void
    public let onViewSchedule: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        state: WakeScreenViewState,
        onConfirmAwake: @escaping () -> Void,
        onViewSchedule: @escaping () -> Void
    ) {
        self.state = state
        self.onConfirmAwake = onConfirmAwake
        self.onViewSchedule = onViewSchedule
    }

    public var body: some View {
        ZStack {
            WeatherSceneView(plan: state.scene)
                .ignoresSafeArea()
            content
        }
    }

    private var content: some View {
        VStack(spacing: DesignSpacing.generous) {
            Spacer(minLength: DesignSpacing.section)
            Text(state.displayedTime, style: .time)
                .font(.system(size: 72, weight: .thin, design: .rounded))
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .accessibilityLabel("当前时间")

            VStack(spacing: DesignSpacing.compact) {
                Text(state.reasonSummary).font(.title2.weight(.semibold))
                Text(state.latestActionAt, style: .time)
                    .font(.headline)
                    .accessibilityLabel("最晚行动时间")
                if let weatherActionText = state.weatherActionText {
                    Text(weatherActionText).font(.body)
                }
            }
            .multilineTextAlignment(.center)
            .accessibleSurface(reduceTransparency: reduceTransparency)

            Spacer()

            Button("我醒了", action: onConfirmAwake)
                .buttonStyle(CompatibleTranslucentActionStyle())
                .disabled(!state.primaryActionIsEnabled)

            Button("查看日程", action: onViewSchedule)
                .frame(minHeight: DesignMetric.minimumHitTarget)
        }
        .padding(DesignSpacing.standard)
    }
}
#endif
