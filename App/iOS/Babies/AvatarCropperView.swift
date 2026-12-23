import SwiftUI
import UIKit

struct AvatarCropperView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onChoose: (Data) -> Void

    @State private var scale: CGFloat = 1
    @State private var settledScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var settledOffset: CGSize = .zero

    private static let maximumScale: CGFloat = 4
    private static let outputSide: CGFloat = 512
    private static let maximumBytes = 150_000

    var body: some View {
        GeometryReader { geometry in
            let diameter = max(1, min(geometry.size.width, geometry.size.height) - 48)
            let fitted = fittedSize(covering: diameter)
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: fitted.width * scale, height: fitted.height * scale)
                    .offset(offset)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                Rectangle()
                    .fill(.black.opacity(0.6))
                    .reverseMask { Circle().frame(width: diameter, height: diameter) }
                    .allowsHitTesting(false)
                Circle()
                    .stroke(.white.opacity(0.8), lineWidth: 1)
                    .frame(width: diameter, height: diameter)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = clamped(settledOffset + value.translation, fitted: fitted, scale: scale, diameter: diameter)
                    }
                    .onEnded { _ in settledOffset = offset }
                    .simultaneously(
                        with: MagnifyGesture()
                            .onChanged { value in
                                scale = min(max(settledScale * value.magnification, 1), Self.maximumScale)
                                offset = clamped(offset, fitted: fitted, scale: scale, diameter: diameter)
                            }
                            .onEnded { _ in
                                settledScale = scale
                                settledOffset = offset
                            }
                    )
            )
            .overlay(alignment: .bottom) {
                HStack {
                    Button("Cancel", role: .cancel, action: onCancel)
                    Spacer()
                    Button("Choose") {
                        if let jpeg = render(fitted: fitted, diameter: diameter) { onChoose(jpeg) }
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("avatar.cropper.choose")
                }
                .font(.body)
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .overlay(alignment: .top) {
                Text("Move and Scale")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.top, 16)
            }
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func fittedSize(covering diameter: CGFloat) -> CGSize {
        let shorter = max(1, min(image.size.width, image.size.height))
        let factor = diameter / shorter
        return CGSize(width: image.size.width * factor, height: image.size.height * factor)
    }

    private func clamped(_ offset: CGSize, fitted: CGSize, scale: CGFloat, diameter: CGFloat) -> CGSize {
        let limitX = max(0, (fitted.width * scale - diameter) / 2)
        let limitY = max(0, (fitted.height * scale - diameter) / 2)
        return CGSize(width: min(max(offset.width, -limitX), limitX), height: min(max(offset.height, -limitY), limitY))
    }

    private func render(fitted: CGSize, diameter: CGFloat) -> Data? {
        let side = Self.outputSide
        let factor = side / diameter
        let drawn = CGSize(width: fitted.width * scale * factor, height: fitted.height * scale * factor)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(
                in: CGRect(
                    x: side / 2 + offset.width * factor - drawn.width / 2,
                    y: side / 2 + offset.height * factor - drawn.height / 2,
                    width: drawn.width,
                    height: drawn.height
                ))
        }
        let qualities: [CGFloat] = [0.8, 0.65, 0.5, 0.35]
        for quality in qualities {
            if let jpeg = square.jpegData(compressionQuality: quality), jpeg.count <= Self.maximumBytes || quality == qualities.last {
                return jpeg
            }
        }
        return nil
    }
}

extension CGSize {
    fileprivate static func + (lhs: CGSize, rhs: CGSize) -> CGSize {
        CGSize(width: lhs.width + rhs.width, height: lhs.height + rhs.height)
    }
}

extension View {
    fileprivate func reverseMask(@ViewBuilder _ hole: () -> some View) -> some View {
        mask {
            Rectangle()
                .overlay { hole().blendMode(.destinationOut) }
                .compositingGroup()
        }
    }
}
