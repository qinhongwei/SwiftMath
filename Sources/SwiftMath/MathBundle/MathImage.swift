//
//  MathImage.swift
//  
//
//  Created by Peter Tang on 15/9/2023.
//

import Foundation

#if os(iOS) || os(visionOS) || os(watchOS) || os(tvOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

public struct MathImage {
    public var font: MathFont = .latinModernFont
    public var fontSize: CGFloat
    public var textColor: MTColor

    public var labelMode: MTMathUILabelMode
    public var textAlignment: MTTextAlignment

    public var contentInsets: MTEdgeInsets = MTEdgeInsetsZero
    
    public let latex: String
    
    private(set) var intrinsicContentSize = CGSize.zero

    public init(latex: String, fontSize: CGFloat, textColor: MTColor, labelMode: MTMathUILabelMode = .display, textAlignment: MTTextAlignment = .center) {
        self.latex = latex
        self.fontSize = fontSize
        self.textColor = textColor
        self.labelMode = labelMode
        self.textAlignment = textAlignment
    }
}
extension MathImage {
    public var currentStyle: MTLineStyle {
        switch labelMode {
            case .display: return .display
            case .text: return .text
        }
    }
    private func intrinsicContentSize(_ displayList: MTMathListDisplay) -> CGSize {
        CGSize(width: displayList.width + contentInsets.left + contentInsets.right,
               height: displayList.ascent + displayList.descent + contentInsets.top + contentInsets.bottom)
    }
    public struct LayoutInfo {
        public var ascent: CGFloat = 0
        public var descent: CGFloat = 0

        public init(ascent: CGFloat, descent: CGFloat) {
            self.ascent = ascent
            self.descent = descent
        }
    }
    public mutating func asImage() -> (NSError?, MTImage?, LayoutInfo?) {
        renderImage(maxSize: nil, maxPixelCount: nil, scale: nil)
    }

    /// Renders the formula only if its typeset logical size and raster pixel area stay
    /// within `maxSize` and `maxPixelCount`, validating bounds BEFORE constructing any
    /// bitmap graphics context or allocating backing pixels.
    public mutating func asImage(
        maxSize: CGSize,
        maxPixelCount: Int,
        scale: CGFloat = 0
    ) -> (NSError?, MTImage?, LayoutInfo?) {
        renderImage(
            maxSize: maxSize,
            maxPixelCount: maxPixelCount,
            scale: scale > 0 ? scale : nil
        )
    }

    private mutating func renderImage(
        maxSize: CGSize?,
        maxPixelCount: Int?,
        scale: CGFloat?
    ) -> (NSError?, MTImage?, LayoutInfo?) {
        func layoutImage(size: CGSize, displayList: MTMathListDisplay) {
            var textX = CGFloat(0)
            switch self.textAlignment {
                case .left:   textX = contentInsets.left
                case .center: textX = (size.width - contentInsets.left - contentInsets.right - displayList.width) / 2 + contentInsets.left
                case .right:  textX = size.width - displayList.width - contentInsets.right
            }
            let availableHeight = size.height - contentInsets.bottom - contentInsets.top

            // center things vertically
            var height = displayList.ascent + displayList.descent
            if height < fontSize/2 {
                height = fontSize/2  // set height to half the font size
            }
            let textY = (availableHeight - height) / 2 + displayList.descent + contentInsets.bottom
            displayList.position = CGPoint(x: textX, y: textY)
        }
        var error: NSError?
        let mtfont: MTFont? = font.mtfont(size: fontSize)

        guard let mathList = MTMathListBuilder.build(fromString: latex, error: &error), error == nil,
              let displayList = MTTypesetter.createLineForMathList(mathList, font: mtfont, style: currentStyle) else {
            return (error, nil, nil)
        }

        let rawSize = intrinsicContentSize(displayList)
        intrinsicContentSize = rawSize
        displayList.textColor = textColor

        let size = rawSize.regularized

        // Enforce finite positive logical size and raster pixel budget BEFORE constructing
        // any bitmap context when bounded rendering is requested.
        if maxSize != nil || maxPixelCount != nil {
            guard rawSize.width.isFinite, rawSize.height.isFinite,
                  size.width > 0, size.height > 0 else {
                return (nil, nil, nil)
            }
        }
        if let maxSize {
            guard maxSize.width > 0, maxSize.height > 0,
                  size.width <= maxSize.width,
                  size.height <= maxSize.height else {
                return (nil, nil, nil)
            }
        }
        #if os(iOS) || os(visionOS)
        let effectiveScale: CGFloat
        if let scale, scale.isFinite, scale > 0 {
            effectiveScale = scale
        } else {
            effectiveScale = UIGraphicsImageRendererFormat.default().scale
        }
        #else
        let effectiveScale: CGFloat = (scale != nil && scale!.isFinite && scale! > 0) ? scale! : 2.0
        #endif
        if let maxPixelCount {
            guard maxPixelCount > 0 else { return (nil, nil, nil) }
            let pixelWidth = ceil(Double(size.width) * Double(effectiveScale))
            let pixelHeight = ceil(Double(size.height) * Double(effectiveScale))
            guard pixelWidth.isFinite, pixelHeight.isFinite,
                  pixelWidth > 0, pixelHeight > 0,
                  pixelWidth <= Double(maxPixelCount),
                  pixelHeight <= Double(maxPixelCount),
                  (pixelWidth * pixelHeight) <= Double(maxPixelCount) else {
                return (nil, nil, nil)
            }
        }

        layoutImage(size: size, displayList: displayList)

        #if os(iOS) || os(visionOS)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = effectiveScale
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let image = renderer.image { rendererContext in
                rendererContext.cgContext.saveGState()
                rendererContext.cgContext.concatenate(.flippedVertically(size.height))
                displayList.draw(rendererContext.cgContext)
                rendererContext.cgContext.restoreGState()
            }
            return (nil, image, LayoutInfo(ascent: displayList.ascent, descent: displayList.descent))
        #endif
        #if os(macOS)
            let image = NSImage(size: size, flipped: false) { bounds in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.saveGState()
                displayList.draw(context)
                context.restoreGState()
                return true
            }
            return (nil, image, LayoutInfo(ascent: displayList.ascent, descent: displayList.descent))
        #endif
    }
}
private extension CGAffineTransform {
    static func flippedVertically(_ height: CGFloat) -> CGAffineTransform {
        var transform = CGAffineTransform(scaleX: 1, y: -1)
        transform = transform.translatedBy(x: 0, y: -height)
        return transform
    }
}
extension CGSize {
    fileprivate var regularized: CGSize {
        CGSize(width: ceil(width), height: ceil(height))
    }
}
