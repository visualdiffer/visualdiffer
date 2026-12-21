//
//  VDDocumentController.swift
//  VisualDiffer
//
//  Created by davide ficano on 24/08/11.
//  Copyright (c) 2011 visualdiffer.com
//

import AppKit
import os.log

enum MainMenu: Int {
    case application
    case file
    case edit
    case navigate
    case actions
    case view
    case window
    case help
}

class VDDocumentController: NSDocumentController {
    private let documentWindow: DocumentWindow

    override class var shared: VDDocumentController {
        guard let controller = NSDocumentController.shared as? VDDocumentController else {
            preconditionFailure("NSDocumentController.shared is not VDDocumentController — check the nib")
        }

        return controller
    }

    override init() {
        documentWindow = DocumentWindow()

        super.init()
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func removeDocument(_ document: NSDocument) {
        super.removeDocument(document)

        if documents.isEmpty {
            newDocument(nil)
        }
    }

    // MARK: - Actions

    override func newDocument(_ sender: Any?) {
        // documentWindow can call NSDocumentController.newDocument so if it's the caller we redirect to `super`
        if let sender = sender as? DocumentWindow, sender === documentWindow {
            super.newDocument(sender)
        } else {
            documentWindow.newDocument(self)
        }
    }

    override func openDocument(_ sender: Any?) {
        documentWindow.orderOut(self)
        super.openDocument(sender)
    }

    override func addDocument(_ document: NSDocument) {
        documentWindow.orderOut(self)
        super.addDocument(document)
    }

    override func openUntitledDocumentAndDisplay(_ displayDocument: Bool) throws -> NSDocument {
        // This method is called from newDocument originally called from showDiff
        let doc = try super.openUntitledDocumentAndDisplay(displayDocument)

        if let doc = doc as? VDDocument {
            HistorySessionManager.shared.add(document: doc)
        }
        return doc
    }

    // MARK: - SessionDiff related methods

    @discardableResult
    func fillSessionDiff(_ sessionDiff: SessionDiff) -> Bool {
        documentWindow.fillSessionDiff(sessionDiff)
    }

    @discardableResult
    func openDifferDocument(leftURL: URL?, rightURL: URL?) throws -> VDDocument? {
        // at least one path must be set
        if leftURL == nil && rightURL == nil {
            return nil
        }

        let hasMissingPath = leftURL == nil || rightURL == nil
        var isFolder = false
        var leftPathExists = false
        var rightPathExists = false

        // determine the item type (directory or file) whether one path or both paths are provided
        let primaryPathURL = leftURL ?? rightURL
        let secondaryPathURL = rightURL ?? leftURL
        let canOpenDocument = if let primaryPathURL, let secondaryPathURL {
            primaryPathURL.matchesFileType(
                of: secondaryPathURL,
                isDir: &isFolder,
                leftExists: &leftPathExists,
                rightExists: &rightPathExists
            )
        } else {
            false
        }

        guard canOpenDocument else {
            throw SessionTypeError.invalidItem(
                isDir: isFolder,
                leftExists: leftPathExists,
                rightExists: rightPathExists
            )
        }

        // when comparing folders both paths must be set
        if isFolder, hasMissingPath {
            throw SessionTypeError.invalidAllItems(isDir: true)
        }
        return try openDocumentWithBlock { document in
            if let sessionDiff = document.sessionDiff {
                sessionDiff.itemType = isFolder ? .folder : .file
                sessionDiff.leftPath = leftURL?.standardizingPath ?? ""
                sessionDiff.leftReadOnly = false
                sessionDiff.rightPath = rightURL?.standardizingPath ?? ""
                sessionDiff.rightReadOnly = false
                sessionDiff.expandAllFolders = CommonPrefs.shared.bool(forKey: .expandAllFolders)
            }
        }
    }

    /**
     * Open document and allows to update the sessionDiff without mark it as edited
     */
    @discardableResult
    func openDocumentWithBlock(_ block: (VDDocument) -> Void) throws -> VDDocument? {
        let docController = NSDocumentController.shared
        guard let defaultType = docController.defaultType,
              let doc = try? docController.makeUntitledDocument(ofType: defaultType) as? VDDocument,
              let moc = doc.managedObjectContext else {
            return nil
        }

        doc.updateWithoutMarkingEdited {
            moc.rollback()
            doc.sessionDiff = SessionDiff.newObject(moc)
            block(doc)
        }

        docController.addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()

        return doc
    }
}
