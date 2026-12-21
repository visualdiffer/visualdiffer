//
//  FoldersWindowController+Comparison.swift
//  VisualDiffer
//
//  Created by davide ficano on 09/11/10.
//  Copyright (c) 2010 visualdiffer.com
//

import AppKit
import UserNotifications

extension CompareItem: @unchecked Sendable {}

extension FoldersWindowController: ComparisonActivityDisplayable {
    var lockedScopeBar: ScopeBarView {
        scopeBar
    }

    var lockedPathViews: [PathView] {
        [leftPanelView.pathView, rightPanelView.pathView]
    }
}

public extension FoldersWindowController {
    // MARK: - Reload folders

    func reloadAll(_ refreshInfo: RefreshInfo) {
        if running {
            return
        }

        guard let leftPath = sessionDiff.resolvePath(
                  for: .left,
                  chooseFileType: .folder,
                  alwaysResolveSymlinks: CommonPrefs.shared.alwaysResolveSymlinks
              ),
              let rightPath = sessionDiff.resolvePath(
                  for: .right,
                  chooseFileType: .folder,
                  alwaysResolveSymlinks: CommonPrefs.shared.alwaysResolveSymlinks
              ) else {
            return
        }

        // release previously started bookmarks
        SecureBookmark.shared.stopAccessing(url: leftSecureURL)
        SecureBookmark.shared.stopAccessing(url: rightSecureURL)

        leftSecureURL = SecureBookmark.shared.secure(fromBookmark: leftPath, startSecured: true)
        rightSecureURL = SecureBookmark.shared.secure(fromBookmark: rightPath, startSecured: true)

        if refreshInfo.expandAllFolders {
            expandedFolderPaths.removeAll()
        } else {
            expandedFolderPaths = leftView.expandedFolderPaths()
        }

        leftView.captureSelectionForRestore(preserveExistingWhenEmpty: false)
        rightView.captureSelectionForRestore(preserveExistingWhenEmpty: false)

        if refreshInfo.refreshFolders {
            leftItemOriginal = nil
            rightItemOriginal = nil
        }

        syncFolders(refreshInfo)
    }

    /**
     * refreshComparison is forced to YES if refreshLeftFolders or refreshRightFolders are YES
     * refreshDisplay is forced to YES if refreshComparison is YES
     */
    func syncFolders(_ refreshInfo: RefreshInfo) {
        guard let leftPath = sessionDiff.leftPath,
              let rightPath = sessionDiff.rightPath else {
            return
        }

        let folderReaderComparator = sessionDiff.comparator(
            withDelegate: self,
            bufferSize: CommonPrefs.shared.comparatorBinaryBufferSize
        )
        comparator = folderReaderComparator
        let folderDelegateBridge = MainThreadFolderReaderDelegateBridge(self)
        let filterConfig = FilterConfig(
            from: sessionDiff,
            showFilteredFiles: showFilteredFiles,
            hideEmptyFolders: hideEmptyFolders
        )

        let folderReader = FolderReader(
            with: folderDelegateBridge,
            comparator: folderReaderComparator,
            filterConfig: filterConfig,
            refreshInfo: refreshInfo
        )

        folderReader.startDetached(
            leftRoot: leftItemOriginal,
            rightRoot: rightItemOriginal,
            leftPath: URL(filePath: leftPath, directoryHint: .isDirectory),
            rightPath: URL(filePath: rightPath, directoryHint: .isDirectory)
        )
    }

    // MARK: - Comparison actions

    @objc
    func startComparison() {
        reloadAll(RefreshInfo(
            initState: true,
            expandAllFolders: sessionDiff.expandAllFolders
        ))
    }

    @objc
    func showEmptyFolders(_: AnyObject?) {
        hideEmptyFolders.toggle()

        scopeBar.hideEmptyFolders(hideEmptyFolders, informDelegate: false)

        CommonPrefs.shared.hideEmptyFolders = hideEmptyFolders

        reloadAll(RefreshInfo(initState: false))
    }

    @objc
    func noOrphansFolders(_: AnyObject?) {
        let displayOptions = sessionDiff.displayOptions.toggled(.noOrphansFolders)

        sessionDiff.displayOptions = displayOptions

        scopeBar.noOrphansFolders(
            displayOptions.contains(.noOrphansFolders),
            informDelegate: false
        )

        reloadAll(RefreshInfo(initState: false))
    }

    @objc
    func selectComparison(_ sender: AnyObject?) {
        guard let tag = sender?.selectedItem?.tag as? Int else {
            return
        }

        var compareFlags = sessionDiff.comparatorOptions.withoutMethodFlags
        compareFlags.insert(ComparatorOptions(rawValue: tag))
        sessionDiff.comparatorOptions = compareFlags

        let refreshInfo = RefreshInfo(
            initState: false,
            refreshComparison: true,
            expandAllFolders: sessionDiff.expandAllFolders
        )

        reloadAll(refreshInfo)
    }

    @objc
    func refresh(_: AnyObject) {
        reloadAll(RefreshInfo(
            initState: true,
            expandAllFolders: sessionDiff.expandAllFolders
        ))
    }

    @objc
    func toggleFilteredFiles(_: AnyObject?) {
        showFilteredFiles.toggle()

        scopeBar.showFilteredFiles(showFilteredFiles, informDelegate: false)

        reloadAll(RefreshInfo(initState: false))
    }

    // MARK: - FolderReaderDelegate Bridge

    func isRunning() -> Bool {
        running
    }

    func will(startAt _: Date) {
        PowerAssertion.shared.setDisableSystemSleep(true, with: NSLocalizedString("Reading and comparing folders", comment: ""))
        running = true

        // the find controls stay enabled while the tree is rebuilt
        scopeBar.findView.clearMatches()

        setComparisonRunning(true)
        progressView.updateMessage(sessionDiff.leftPath ?? "")
    }

    func did(endAt: Date, startedAt: Date) {
        PowerAssertion.shared.setDisableSystemSleep(false, with: NSLocalizedString("Reading and comparing folders", comment: ""))
        running = false

        let elapsedTime = endAt.timeIntervalSinceReferenceDate - startedAt.timeIntervalSinceReferenceDate

        didComparisonCompleted(elapsedTime.format())
    }

    func rootFoldersDidRead(folderReader: FolderReader, foldersOnRoot: Int) {
        leftItemOriginal = folderReader.leftRoot
        rightItemOriginal = folderReader.rightRoot
        leftVisibleItems = leftItemOriginal?.visibleItem

        // reloadItem requires the parent to be already loaded so we refresh the root here
        // queue the operation to avoid deadlock and serialize execution
        sortBySessionColumn()

        progressView.setProgress(position: 0, maxValue: Double(foldersOnRoot))

        leftView.reloadData()
        leftView.linkedView?.reloadData()

        if folderReader.refreshInfo.expandAllFolders {
            leftView.expandItem(nil, expandChildren: true)
        } else {
            restoreExpandedFolders()
        }
    }

    func handleError(error: any Error, forPath path: URL) -> Bool {
        log(error: (error as NSError).format(withPath: path.osPath))

        return true
    }

    func willTraverse(_ item: CompareItem) {
        progressView.updateMessage(item.path ?? item.linkedItem?.path ?? "")
    }

    func didTraverse(folderReader: FolderReader, _ item: CompareItem) {
        sortBySessionColumn()

        progressView.advanceProgress()

        leftView.reloadItem(item.visibleItem, reloadChildren: true)
        leftView.linkedView?.reloadItem(item.visibleItem?.linkedItem, reloadChildren: true)
        if folderReader.refreshInfo.expandAllFolders {
            leftView.expandItem(item.visibleItem, expandChildren: true)
        } else {
            restoreExpandedFolders(from: item.visibleItem)
        }
    }

    func didComparisonCompleted(_ elapsedTimeText: String) {
        leftView.reloadData()
        rightView.reloadData()

        restoreExpandedFolders()

        leftView.restoreCapturedSelection()
        rightView.restoreCapturedSelection()

//        selectFirstRow(leftSelection: leftSelection,
//                       rightSelection: rightSelection)

        updateBottomBar(leftView)
        updateBottomBar(rightView)
        updateStatusBar()

        // the reload replaced the items the find matches point to
        scopeBar.findView.refreshMatches()

        setComparisonRunning(false)

        logComparisonCompleted(elapsedTimeText: elapsedTimeText)
        showCompareCompleteNotification(elapsedTimeText)
    }

    func showCompareCompleteNotification(_ text: String) {
        guard let document = document as? VDDocument else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Folder comparison completed", comment: "")
        content.body = String(format: NSLocalizedString("'%@' completed in %@", comment: ""), document.displayName, text)
        content.sound = UNNotificationSound.default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        // ensure the identifier is unique per document
        let request = UNNotificationRequest(
            identifier: document.uuid,
            content: content,
            trigger: trigger
        )

        let center = UNUserNotificationCenter.current()
        center.add(request, withCompletionHandler: nil)
        NSApp.requestUserAttention(.informationalRequest)
    }

    // periphery:ignore
    private func selectFirstRow(
        leftSelection: [VisibleItem],
        rightSelection: [VisibleItem]
    ) {
        let suggestedRow = leftSelection.isEmpty ? -1 : leftView.row(forItem: leftSelection[0])
        let firstVisibleRow = leftView.ensureRowVisibility(suggestedRow: suggestedRow)

        if leftSelection.isEmpty {
            leftView.selectRowIndexes(IndexSet(integer: firstVisibleRow), byExtendingSelection: false)
        }
        if rightSelection.isEmpty {
            rightView.selectRowIndexes(IndexSet(integer: firstVisibleRow), byExtendingSelection: false)
        }
    }

    private func restoreExpandedFolders(from item: VisibleItem? = nil) {
        if expandedFolderPaths.isEmpty {
            return
        }

        leftView.expandFolders(with: expandedFolderPaths, from: item)
    }
}

extension FoldersWindowController: ItemComparatorDelegate {
    // the flag is lock-based so the poll no longer hops to the main thread
    public nonisolated func isRunning(_: ItemComparator) -> Bool {
        running
    }
}
