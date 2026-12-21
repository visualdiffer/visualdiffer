//
//  FilesWindowController+MenuDelegate.swift
//  VisualDiffer
//
//  Created by davide ficano on 24/06/25.
//  Copyright (c) 2025 visualdiffer.com
//

import AppKit

extension FilesWindowController: NSMenuDelegate, NSMenuItemValidation {
    public func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.identifier == .Files.openWithToolbarMenu {
            // preserve root item
            let root = menu.item(at: 0)
            menu.removeAllItems()

            if let root {
                menu.addItem(root)
            }

            if let path = lastUsedView.side == .left ? resolvedLeftPath : resolvedRightPath {
                menu.addMenuItemsForFile(
                    path,
                    openAppAction: #selector(openWithApp),
                    openOtherAppAction: #selector(openWithOther)
                )
            }
        }
    }

    // called for menu bar items
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // the titles, the hidden flags and the submenus are refreshed even while a
        // comparison runs, only the action is refused
        let isValid = validateMenuItemState(item)

        return isComparing ? false : isValid
    }

    private func validateMenuItemState(_ item: NSMenuItem) -> Bool {
        let action = item.action
        let isLeftView = lastUsedView.side == .left

        if action == #selector(popupOpenWithApp) {
            let url: URL? = if let path = isLeftView ? sessionDiff.leftPath : sessionDiff.rightPath {
                URL(filePath: path)
            } else {
                nil
            }
            item.menu?.setSubmenu(
                NSMenu.appsMenuForFile(
                    url,
                    openAppAction: #selector(openWithApp),
                    openOtherAppAction: #selector(openWithOther)
                ),
                for: item
            )
            return true
        } else if action == #selector(selectAllFound) {
            return scopeBar.findView.hasMatches
        } else if action == #selector(saveFile) {
            return lastUsedView.isDirty
        } else if action == #selector(saveLeftFile) {
            return leftView.isDirty
        } else if action == #selector(saveRightFile) {
            return rightView.isDirty
        } else if action == #selector(previousDifference) || action == #selector(nextDifference) {
            return canMoveToDifference()
        } else if action == #selector(copyLinesToLeft) {
            if lastUsedView.side == .right {
                item.isHidden = false
                return !sessionDiff.leftReadOnly && leftView.isEditAllowed
            } else {
                item.isHidden = true
                return false
            }
        } else if action == #selector(copyLinesToRight) {
            if isLeftView {
                item.isHidden = false
                return !sessionDiff.rightReadOnly && rightView.isEditAllowed
            } else {
                item.isHidden = true
                return false
            }
        } else if action == #selector(deleteLines) {
            if isLeftView {
                item.title = NSLocalizedString("Delete Lines from Left", comment: "")
                return !sessionDiff.leftReadOnly && leftView.isEditAllowed
            } else {
                item.title = NSLocalizedString("Delete Lines from Right", comment: "")
                return !sessionDiff.rightReadOnly && rightView.isEditAllowed
            }
        } else if action == #selector(pasteLinesToClipboard)
            || action == #selector(cutToClipboard)
            // the Edit menu binds the public actions, they must not skip these checks
            || action == #selector(paste(_:))
            || action == #selector(cut(_:)) {
            if scopeBar.showLinesFilter == .all {
                if isLeftView {
                    return !sessionDiff.leftReadOnly && leftView.isEditAllowed
                } else {
                    return !sessionDiff.rightReadOnly && rightView.isEditAllowed
                }
            }
            return false
        } else if action == #selector(setLeftReadOnly) {
            item.state = sessionDiff.leftReadOnly ? .on : .off
            return true
        } else if action == #selector(setRightReadOnly) {
            item.state = sessionDiff.rightReadOnly ? .on : .off
            return true
        } else if action == #selector(toggleDetails) {
            item.title = linesDetailView.isHidden
                ? NSLocalizedString("Show Details", comment: "")
                : NSLocalizedString("Hide Details", comment: "")
            return true
        } else if action == #selector(toggleLogConsole) {
            item.title = consoleSplitter.hasSubviewCollapsed
                ? NSLocalizedString("Show Log Console", comment: "")
                : NSLocalizedString("Hide Log Console", comment: "")
            return true
        } else if action == #selector(previousDifferenceFiles)
            || action == #selector(nextDifferenceFiles) {
            return parentSession != nil
        } else if action == #selector(toggleWordWrap) {
            item.state = rowHeightCalculator.isWordWrapEnabled ? .on : .off
            return true
        }
        return true
    }
}
