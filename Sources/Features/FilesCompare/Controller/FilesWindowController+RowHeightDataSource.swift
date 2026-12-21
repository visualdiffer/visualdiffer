//
//  FilesWindowController+RowHeightDataSource.swift
//  VisualDiffer
//
//  Created by davide ficano on 28/11/25.
//  Copyright (c) 2025 visualdiffer.com
//

import AppKit

extension FilesWindowController: RowHeightDataSource {
    var tableFont: NSFont {
        currentFont
    }

    func columnWidth(at side: DisplaySide) -> CGFloat {
        let panel = side == .left ? leftPanelView : rightPanelView

        return if let column = panel.treeView.tableColumns.first {
            column.width
        } else {
            max(panel.scrollView.bounds.width, 100)
        }
    }

    func line(at row: Int, side: DisplaySide) -> DiffLine? {
        guard let currentDiffResult else {
            return nil
        }

        let diffSide = side == .left ? currentDiffResult.leftSide : currentDiffResult.rightSide

        // row may be stale during a SynchroScrollView cascade while reloadData updates the row-count cache
        guard row < diffSide.lines.count else {
            return nil
        }

        return diffSide.lines[row]
    }

    func reloadTableData() {
        // reloadData clears the selection and the last restored one
        // drives the detail lines, so the panel in use must be reloaded last
        lastUsedView.linkedView?.reloadData(restoreSelection: true)
        lastUsedView.reloadData(restoreSelection: true)
    }

    func reloadRowHeights() {
        updateRowHeights()

        rowHeightCalculator.reloadData()
    }

    private func calculateLineNumberWidth() -> CGFloat {
        // count is indentical on left and right so we can use only the left lines count
        // no matters if the missing lines increase the count
        let maxLineCount = diffResult?.leftSide.lines.count ?? 0

        var attributes = [NSAttributedString.Key: Any]()
        attributes[.font] = currentFont

        let str = String(format: "%lld", max(maxLineCount, 100))

        return str.size(withAttributes: attributes).width
    }

    func updateRowHeights(clearCache: Bool = true) {
        lineNumberWidth = calculateLineNumberWidth()
        if clearCache {
            rowHeightCalculator.clearCache()
        }
    }

    // MARK: - Helper methods

    func setupHeightSynchronizer() {
        rowHeightCalculator.dataSource = self

        updateRowHeights()
    }

    func setWordWrap(enabled: Bool) {
        // reset the slider position before reloading data to prevent display issues
        leftPanelView.columnSlider.isHidden = enabled
        leftPanelView.columnSlider.doubleValue = 0

        rightPanelView.columnSlider.isHidden = enabled
        rightPanelView.columnSlider.doubleValue = 0

        rowHeightCalculator.isWordWrapEnabled = enabled

        let row = lastUsedView.firstVisibleRow

        leftPanelView.reloadTreeData()
        rightPanelView.reloadTreeData()

        lastUsedView.scrollTo(row: row, center: false)

        updateToolbar()
    }
}
