//
//  DiffCountersItem.swift
//  VisualDiffer
//
//  Created by davide ficano on 10/06/15.
//  Copyright (c) 2015 visualdiffer.com
//

import AppKit

class DiffCountersItem {
    var text: String
    var color: NSColor

    init(withText text: String, color: NSColor) {
        self.text = text
        self.color = color
    }
}
