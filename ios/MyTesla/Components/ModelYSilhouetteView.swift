import SwiftUI

/// Renders bundled `ModelYRender.png` if supplied, otherwise draws a clean vector side-profile silhouette.
struct ModelYSilhouetteView: View {
    var height: CGFloat = 58

    var body: some View {
        if let uiImage = UIImage(named: "ModelYRender") {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .frame(height: height)
        } else {
            Canvas { context, size in
                let w = size.width
                let h = size.height
                var bodyPath = Path()
                bodyPath.move(to: CGPoint(x: w * 0.06, y: h * 0.68))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.11, y: h * 0.45), control: CGPoint(x: w * 0.05, y: h * 0.50))
                bodyPath.addLine(to: CGPoint(x: w * 0.30, y: h * 0.39))
                bodyPath.addCurve(
                    to: CGPoint(x: w * 0.68, y: h * 0.17),
                    control1: CGPoint(x: w * 0.40, y: h * 0.19),
                    control2: CGPoint(x: w * 0.54, y: h * 0.13)
                )
                bodyPath.addCurve(
                    to: CGPoint(x: w * 0.92, y: h * 0.46),
                    control1: CGPoint(x: w * 0.80, y: h * 0.21),
                    control2: CGPoint(x: w * 0.88, y: h * 0.32)
                )
                bodyPath.addLine(to: CGPoint(x: w * 0.95, y: h * 0.64))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.88, y: h * 0.72), control: CGPoint(x: w * 0.95, y: h * 0.71))
                bodyPath.addLine(to: CGPoint(x: w * 0.12, y: h * 0.72))
                bodyPath.addQuadCurve(to: CGPoint(x: w * 0.06, y: h * 0.68), control: CGPoint(x: w * 0.06, y: h * 0.72))
                bodyPath.closeSubpath()

                let bodyGrad = Gradient(colors: [
                    Color(hex: 0x64748B),
                    Color(hex: 0x334155),
                    Color(hex: 0x1E293B)
                ])
                context.fill(bodyPath, with: .linearGradient(bodyGrad, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))

                // Cabin glass silhouette
                var glassPath = Path()
                glassPath.move(to: CGPoint(x: w * 0.34, y: h * 0.38))
                glassPath.addCurve(
                    to: CGPoint(x: w * 0.67, y: h * 0.21),
                    control1: CGPoint(x: w * 0.43, y: h * 0.22),
                    control2: CGPoint(x: w * 0.54, y: h * 0.18)
                )
                glassPath.addQuadCurve(to: CGPoint(x: w * 0.81, y: h * 0.38), control: CGPoint(x: w * 0.76, y: h * 0.25))
                glassPath.closeSubpath()
                context.fill(glassPath, with: .color(Color(hex: 0xCBD5E1).opacity(0.65)))

                // Wheels
                let wheelR = h * 0.17
                for cx in [w * 0.24, w * 0.77] {
                    let cy = h * 0.73
                    let outer = CGRect(x: cx - wheelR, y: cy - wheelR, width: wheelR * 2, height: wheelR * 2)
                    context.fill(Path(ellipseIn: outer), with: .color(Color(hex: 0x0F172A)))
                    let inner = outer.insetBy(dx: wheelR * 0.34, dy: wheelR * 0.34)
                    context.fill(Path(ellipseIn: inner), with: .color(Color(hex: 0x94A3B8)))
                    let hub = outer.insetBy(dx: wheelR * 0.74, dy: wheelR * 0.74)
                    context.fill(Path(ellipseIn: hub), with: .color(Color(hex: 0x334155)))
                }
            }
            .frame(width: height * 2.55, height: height)
        }
    }
}
