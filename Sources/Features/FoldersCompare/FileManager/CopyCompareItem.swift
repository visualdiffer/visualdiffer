//
//  CopyCompareItem.swift
//  VisualDiffer
//
//  Created by davide ficano on 11/12/10.
//  Copyright (c) 2010 visualdiffer.com
//

import Foundation
import os.log

// swiftlint:disable function_parameter_count file_length
class CopyCompareItem {
    let operationManager: FileOperationManager
    private let fm = FileManager.default
    private let deleteCompareItem: DeleteCompareItem
    private(set) var bigFileSizeThreshold: UInt64
    private var bigFileManager: BigFileFileOperationManager

    private var copyFinderMetadataOnly: Bool {
        guard let value = operationManager.copyFinderMetadataOnly else {
            return false
        }

        return value
    }

    init(
        operationManager: FileOperationManager,
        bigFileSizeThreshold: UInt64
    ) {
        self.operationManager = operationManager
        self.bigFileSizeThreshold = bigFileSizeThreshold
        deleteCompareItem = DeleteCompareItem(operationManager: operationManager)
        bigFileManager = BigFileFileOperationManager(
            operationManager,
            delegate: operationManager.delegate
        )
    }

    func copy(
        srcRoot: CompareItem,
        srcBaseDir: URL,
        destination: FileOperationDestination
    ) {
        let context = FileDestinationContext(destination: destination)

        copy(
            srcRoot: srcRoot,
            srcBaseDir: srcBaseDir,
            context: context
        )
    }

    private func copy(
        srcRoot: CompareItem,
        srcBaseDir: URL,
        context: FileDestinationContext
    ) {
        guard srcRoot.isValidFile else {
            return
        }
        guard let volumeType = srcBaseDir.volumeType() else {
            operationManager.delegate.fileManager(
                operationManager,
                addError: FileError.unknownVolumeType,
                forItem: srcRoot
            )
            return
        }

        var srcCount = CompareSummary()
        var destCount = CompareSummary()

        doCopy(
            srcRoot,
            srcBaseDir: srcBaseDir,
            context: context,
            parentSrcCount: &srcCount,
            parentDestCount: &destCount,
            volumeType: volumeType
        )

        if context.isExternal {
            return
        }

        var parent = srcRoot.parent
        while let item = parent,
              let destFullPath = item.buildDestinationPath(from: srcBaseDir, to: context.baseDir) {
            item.addOlderFiles(-srcCount.olderFiles)
            item.addChangedFiles(-srcCount.changedFiles)
            item.addOrphanFiles(-srcCount.orphanFiles)
            // matched file count increases
            item.addMatchedFiles(srcCount.matchedFiles)
            if item.isOrphanFolder {
                item.addOrphanFolders(-1)
            }
            item.addMismatchingTags(-srcCount.mismatchingTags)
            item.addMismatchingLabels(-srcCount.mismatchingLabels)

            if let destItem = item.linkedItem,
               let attrs = try? fm.resolvedAttributes(
                   atPath: destFullPath.osPath,
                   options: operationManager.filterConfig.fileExtraOptions
               ) {
                destItem.path = destFullPath.osPath
                destItem.setAttributes(attrs)
                destItem.addOlderFiles(-destCount.olderFiles)
                destItem.addChangedFiles(-destCount.changedFiles)
                destItem.addOrphanFiles(-destCount.orphanFiles)
                // matched file count increases
                destItem.addMatchedFiles(destCount.matchedFiles)
                destItem.addSubfoldersSize(destCount.subfoldersSize)

                destItem.addMismatchingTags(-destCount.mismatchingTags)
                destItem.addMismatchingLabels(-destCount.mismatchingLabels)
            }

            item.removeVisibleItems(filterConfig: operationManager.filterConfig)

            parent = item.parent
        }
    }

    @discardableResult
    private func doCopy(
        _ srcRoot: CompareItem,
        srcBaseDir: URL,
        context: FileDestinationContext,
        parentSrcCount: inout CompareSummary,
        parentDestCount: inout CompareSummary,
        volumeType: String
    ) -> Bool {
        let delegate = operationManager.delegate

        delegate.waitPause(for: operationManager)

        guard delegate.isRunning(operationManager) else {
            return false
        }
        guard srcRoot.isValidFile else {
            return true
        }

        let isFiltered = srcRoot.isFiltered || !srcRoot.isDisplayed
        if !operationManager.includesFiltered, isFiltered {
            return true
        }
        guard let srcRootPath = srcRoot.path,
              let srcURL = srcRoot.toURL() else {
            return true
        }

        let destRoot = context.destinationRoot(for: srcRoot)
        if context.isLinkedSide, destRoot == nil {
            return true
        }

        // skip orphans items when copy metadata
        if context.isLinkedSide,
           copyFinderMetadataOnly,
           !(destRoot?.isValidFile ?? false) {
            return true
        }

        var retVal = true
        var destFullPath: URL
        do {
            destFullPath = try context.destinationPath(
                srcRoot: srcRoot,
                srcBaseDir: srcBaseDir,
                srcURL: srcURL
            )
        } catch {
            delegate.fileManager(operationManager, addError: error, forItem: srcRoot)
            return true
        }

        do {
            let srcAttrs = try fm.attributesOfItem(atPath: srcRootPath)
            if srcRoot.isFile {
                var skipFile = false
                try copySingleFile(
                    srcRoot,
                    destRoot: destRoot,
                    srcBaseDir: srcBaseDir,
                    context: context,
                    parentSrcCount: &parentSrcCount,
                    parentDestCount: &parentDestCount,
                    skipFile: &skipFile,
                    volumeType: volumeType
                )
                if skipFile {
                    return true
                }
            } else {
                try operationManager.createDestinationDirectory(
                    srcRoot,
                    directoryBase: context.directoryBase(for: srcRoot, srcBaseDir: srcBaseDir),
                    destFullPath: destFullPath
                )
                retVal = copySubfolders(
                    srcRoot,
                    srcBaseDir: srcBaseDir,
                    context: context,
                    destFullPath: &destFullPath,
                    parentSrcCount: &parentSrcCount,
                    parentDestCount: &parentDestCount,
                    volumeType: volumeType
                )
            }
            try copyAttributes(
                srcRoot,
                destRoot: destRoot,
                attributes: srcAttrs,
                destFullPath: destFullPath,
                parentSrcCount: &parentSrcCount,
                parentDestCount: &parentDestCount,
                volumeType: volumeType,
                context: context
            )
        } catch {
            delegate.fileManager(operationManager, addError: error, forItem: srcRoot)
        }
        return retVal
    }

    // swiftlint:disable:next function_body_length
    private func copySingleFile(
        _ srcRoot: CompareItem,
        destRoot: CompareItem?,
        srcBaseDir: URL,
        context: FileDestinationContext,
        parentSrcCount: inout CompareSummary,
        parentDestCount: inout CompareSummary,
        skipFile: inout Bool,
        volumeType: String
    ) throws {
        if copyFinderMetadataOnly {
            return
        }
        skipFile = false
        guard let srcRootPath = srcRoot.path else {
            return
        }

        let delegate = operationManager.delegate
        var srcCount = srcRoot.summary
        var destCount = destRoot?.summary ?? .init()
        let destSize = destRoot?.fileSize ?? 0
        let destBaseDir = context.baseDir
        do {
            let srcAttrs = try fm.attributesOfItem(atPath: srcRootPath)
            let srcURL = srcRoot.toURL()
            let destFullPath = try context.destinationPath(
                srcRoot: srcRoot,
                srcBaseDir: srcBaseDir,
                srcURL: srcURL
            )
            var destAttrs: ResolvedFileAttributes?
            var destError: NSError?
            do {
                let pathAttrs = try fm.resolvedAttributes(
                    atPath: destFullPath.osPath,
                    options: operationManager.filterConfig.fileExtraOptions
                )
                destAttrs = pathAttrs
            } catch let error as NSError {
                if error.code != NSFileReadNoSuchFileError {
                    destError = error
                }
            }
            if !delegate.fileManager(
                operationManager,
                canReplaceFromPath: srcRootPath,
                fromAttrs: srcAttrs,
                toPath: destFullPath.osPath,
                toAttrs: destAttrs?.rawAttributes
            ) {
                skipFile = true
                return
            }
            let directoryBase = context.directoryBase(
                for: srcRoot,
                srcBaseDir: srcBaseDir
            )
            let lastPathTimestamps = try createDirectory(
                atPath: directoryBase.destBaseDir,
                srcBaseDir: directoryBase.srcBaseDir,
                namesFrom: srcRoot,
                options: operationManager.comparator.options.directoryOptions
            )
            if let destAttrs {
                if context.isLinkedSide, let destRoot {
                    destRoot.path = destFullPath.osPath
                    destRoot.setAttributes(destAttrs)
                    deleteCompareItem.doDelete(
                        destRoot,
                        baseDir: destBaseDir,
                        informDelegate: false
                    )
                } else {
                    try fm.removeItem(at: destFullPath)
                }
            }
            delegate.fileManager(operationManager, initForItem: srcRoot)
            if let destError {
                throw destError
            }
            try copyItem(
                srcRoot,
                isBigFile: srcRoot.fileSize >= bigFileSizeThreshold,
                destFullPath: destFullPath,
                lastPathTimestamps: lastPathTimestamps,
                volumeType: volumeType
            )
        } catch {
            delegate.fileManager(operationManager, addError: error, forItem: srcRoot)
            delegate.fileManager(operationManager, updateForItem: srcRoot)
            skipFile = true
            return
        }

        #if DEBUG && __VD_SLOW_OP__
            simulateSlowOperation("copy")
        #endif

        if context.isExternal {
            delegate.fileManager(operationManager, updateForItem: srcRoot)
            return
        }

        guard let destRoot else {
            return
        }

        srcRoot.addMatchedFiles(1)
        srcRoot.updateMetadata(
            with: &parentSrcCount,
            fileObjectCount: &srcCount
        )

        destRoot.addMatchedFiles(1)
        destRoot.updateMetadata(
            with: &parentDestCount,
            fileObjectCount: &destCount
        )

        if srcCount.matchedFiles == 0 {
            parentSrcCount += srcCount
            parentDestCount += destCount
            parentSrcCount.matchedFiles += 1
            parentDestCount.matchedFiles += 1
        }
        parentDestCount.subfoldersSize += srcRoot.fileSize - destSize
        delegate.fileManager(operationManager, updateForItem: srcRoot)
    }

    func copyItem(
        _ srcRoot: CompareItem,
        isBigFile: Bool,
        destFullPath: URL,
        lastPathTimestamps: PathTimestamps?,
        volumeType: String
    ) throws {
        guard let srcURL = srcRoot.toURL() else {
            return
        }

        #if DEBUG && __VD_FAKE_FS_OP__
            Logger.debug.info("Fake copy, no files are really copied - \(path.localPath)")
        #else
            if isBigFile {
                try bigFileManager.copy(srcRoot, destFullPath: destFullPath.osPath)
            } else {
                try fm.copyItem(at: srcURL, to: destFullPath)
            }
            if let lastPathTimestamps {
                try fm.setFileAttributes(
                    lastPathTimestamps.timestamps,
                    ofItemAtPath: destFullPath.deletingLastPathComponent(),
                    volumeType: volumeType
                )
            }
        #endif
    }

    private func copySubfolders(
        _ srcRoot: CompareItem,
        srcBaseDir: URL,
        context: FileDestinationContext,
        destFullPath: inout URL,
        parentSrcCount: inout CompareSummary,
        parentDestCount: inout CompareSummary,
        volumeType: String
    ) -> Bool {
        var srcCount = CompareSummary()
        var destCount = CompareSummary()
        var retVal = true

        for item in srcRoot.children {
            // swiftlint:disable:next for_where
            if !doCopy(
                item,
                srcBaseDir: srcBaseDir,
                context: context,
                parentSrcCount: &srcCount,
                parentDestCount: &destCount,
                volumeType: volumeType
            ) {
                retVal = false
                break
            }
        }
        do {
            try srcRoot.copyMetadata(toPath: &destFullPath)
        } catch {
            operationManager.delegate.fileManager(operationManager, addError: error, forItem: srcRoot)
        }

        if context.isLinkedSide {
            if srcRoot.isOrphanFolder {
                srcRoot.addOrphanFolders(-1)
            }
            srcRoot.addOlderFiles(-srcCount.olderFiles)
            srcRoot.addChangedFiles(-srcCount.changedFiles)
            srcRoot.addOrphanFiles(-srcCount.orphanFiles)
            // matched file count increases
            srcRoot.addMatchedFiles(srcCount.matchedFiles)

            parentSrcCount += srcCount
            var srcCountDummy = CompareSummary()
            srcRoot.updateMetadata(with: &parentSrcCount, fileObjectCount: &srcCountDummy)

            if let srcRootLinked = srcRoot.linkedItem {
                srcRootLinked.addOlderFiles(-destCount.olderFiles)
                srcRootLinked.addChangedFiles(-destCount.changedFiles)
                srcRootLinked.addOrphanFiles(-destCount.orphanFiles)
                srcRootLinked.addSubfoldersSize(destCount.subfoldersSize)

                // matched file count increases
                srcRootLinked.addMatchedFiles(destCount.matchedFiles)

                parentDestCount += destCount
                var destCountDummy = CompareSummary()
                srcRootLinked.updateMetadata(with: &parentDestCount, fileObjectCount: &destCountDummy)
            }
        }
        return retVal
    }

    private func copyAttributes(
        _ srcRoot: CompareItem,
        destRoot: CompareItem?,
        attributes: [FileAttributeKey: Any],
        destFullPath: URL,
        parentSrcCount: inout CompareSummary,
        parentDestCount: inout CompareSummary,
        volumeType: String,
        context: FileDestinationContext
    ) throws {
        if copyFinderMetadataOnly {
            guard context.isLinkedSide, let destRoot else {
                return
            }

            var srcCount = srcRoot.summary
            var destCount = destRoot.summary
            var destFullPath = destFullPath

            try srcRoot.copyMetadata(
                toPath: &destFullPath,
                options: [.copyTags, .copyLabels]
            )
            srcRoot.updateMetadata(
                with: &parentSrcCount,
                fileObjectCount: &srcCount
            )
            destRoot.updateMetadata(
                with: &parentDestCount,
                fileObjectCount: &destCount
            )
            return
        }
        guard let srcPath = srcRoot.path else {
            throw FolderManagerError.nilPath
        }

        let fsSrcPath = fm.fileSystemRepresentation(withPath: srcPath)
        let fsDestPath = fm.fileSystemRepresentation(withPath: destFullPath.osPath)

        copyfile(fsSrcPath, fsDestPath, nil, copyfile_flags_t(COPYFILE_METADATA))

        // set the timestamps at the end so we are sure they are not 'overwritten'
        // For example modification date for folders changes after a file is copied into it
        try fm.setFileAttributes(
            operationManager.timestampAttributesFrom(attributes),
            ofItemAtPath: destFullPath,
            volumeType: volumeType
        )
        // the delete above reset path and file to nil
        // here we assign again the copied values
        let destAttrs = try fm.resolvedAttributes(
            atPath: destFullPath.osPath,
            options: operationManager.filterConfig.fileExtraOptions
        )

        if context.isLinkedSide, let destRoot {
            destRoot.path = destFullPath.osPath
            destRoot.setAttributes(destAttrs)
            srcRoot.removeVisibleItems(filterConfig: operationManager.filterConfig)
        }
    }
}

// swiftlint:enable function_parameter_count file_length
