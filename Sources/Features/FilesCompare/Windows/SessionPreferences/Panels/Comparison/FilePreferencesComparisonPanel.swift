//
//  FilePreferencesComparisonPanel.swift
//  VisualDiffer
//
//  Created by davide ficano on 24/11/25.
//  Copyright (c) 2025 visualdiffer.com
//

import AppKit

class FilePreferencesComparisonPanel: NSView, PreferencesPanelDataSource {
    weak var delegate: PreferencesBoxDataSource? {
        didSet {
            for view in stackView.views {
                if let delegate,
                   let box = view as? PreferencesBox {
                    box.delegate = delegate
                }
            }
        }
    }

    let stackView: NSStackView

    override init(frame frameRect: NSRect) {
        stackView = NSStackView.preferences(with: [
            FileComparisonBox(title: NSLocalizedString("Comparison", comment: "")),
        ])

        super.init(frame: frameRect)

        setupViews()
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        setupConstraints()
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            heightAnchor.constraint(equalToConstant: 360),
        ])

        for view in stackView.views {
            view.leadingAnchor.constraint(equalTo: stackView.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(equalTo: stackView.trailingAnchor).isActive = true
        }
    }

    func reloadData() {
        for view in stackView.views {
            if let box = view as? PreferencesBox {
                box.reloadData()
            }
        }
    }
}
