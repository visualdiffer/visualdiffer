//
//  DiffLine+Color.swift
//  VisualDiffer
//
//  Created by davide ficano on 27/06/15.
//  Copyright (c) 2015 visualdiffer.com
//

import AppKit

extension DiffLine {
    var colors: ColorSet? {
        let color: FileColorAttribute = mode == .merged ? .merged : type.color
        return CommonPrefs.shared.fileColor(color)
    }

    // a color file without the changedInline entry falls back to the swapped line colors,
    // so the highlight keeps working instead of silently disappearing, the swap contrasts
    // by construction because the two colors already contrast
    var inlineColors: ColorSet? {
        if let inlineColors = CommonPrefs.shared.fileColor(.changedInline) {
            return inlineColors
        }
        guard let colors else {
            return nil
        }

        return ColorSet(text: colors.background, background: colors.text)
    }

    func color(for colorKey: ColorSet.Key, isSelected: Bool) -> NSColor {
        var color: NSColor?

        if isSelected {
            if colorKey == .text {
                color = colors?.text
            } else if colorKey == .background {
                color = CommonPrefs.shared.fileColor(.selectedRow)?.background
            }
        } else {
            if colorKey == .text {
                color = colors?.text
            } else if colorKey == .background {
                color = colors?.background
            }
        }

        return color ?? NSColor.black
    }
}
