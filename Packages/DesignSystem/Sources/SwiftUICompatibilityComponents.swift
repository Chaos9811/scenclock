#if canImport(SwiftUI)
import SwiftUI

/// Liquid Glass 未经当前 iOS SDK 验证时使用的明确兼容层。
/// 命名不暗示原生 Liquid Glass 已接入；安装匹配 Xcode 后可在此单点替换。
public struct CompatibleTranslucentActionStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: DesignMetric.primaryActionHeight)
            .padding(.horizontal, DesignSpacing.standard)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignMetric.cornerRadius))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

public struct AccessibleSurfaceModifier: ViewModifier {
    private let reduceTransparency: Bool

    public init(reduceTransparency: Bool) {
        self.reduceTransparency = reduceTransparency
    }

    public func body(content: Content) -> some View {
        content
            .padding(DesignSpacing.standard)
            .background(
                reduceTransparency
                    ? AnyShapeStyle(Color.secondary.opacity(0.18))
                    : AnyShapeStyle(.thinMaterial),
                in: RoundedRectangle(cornerRadius: DesignMetric.cornerRadius)
            )
    }
}

public extension View {
    func accessibleSurface(reduceTransparency: Bool) -> some View {
        modifier(AccessibleSurfaceModifier(reduceTransparency: reduceTransparency))
    }
}
#endif
