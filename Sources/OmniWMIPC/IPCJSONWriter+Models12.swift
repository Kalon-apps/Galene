// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension IPCJSONWriter {
    mutating func value(_ value: borrowing IPCWindowRequest) throws {
        begin(123)
        var first = true
        if let fieldValue = value.change {
            self.key("change", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.columnIndex {
            self.key("columnIndex", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.cycle {
            self.key("cycle", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.direction {
            self.key("direction", &first)
            try self.value(fieldValue)
        }
        self.key("name", &first)
        try self.value(value.name)
        if let fieldValue = value.scratchpadIndex {
            self.key("scratchpadIndex", &first)
            try self.value(fieldValue)
        }
        self.key("windowId", &first)
        try self.value(value.windowId)
        if let fieldValue = value.workspaceTarget {
            self.key("workspaceTarget", &first)
            try self.value(fieldValue)
        }
        end(125)
    }

    mutating func value(_ value: borrowing IPCWindowMarkRequest) throws {
        switch value {
        case let .set(mark):
            begin(123)
            var first = true
            self.key("mark", &first)
            try self.value(mark)
            self.key("name", &first)
            try self.value("set")
            end(125)
        case .list:
            begin(123)
            var first = true
            self.key("name", &first)
            try self.value("list")
            end(125)
        case let .focus(mark):
            begin(123)
            var first = true
            self.key("mark", &first)
            try self.value(mark)
            self.key("name", &first)
            try self.value("focus")
            end(125)
        case let .summon(mark):
            begin(123)
            var first = true
            self.key("mark", &first)
            try self.value(mark)
            self.key("name", &first)
            try self.value("summon")
            end(125)
        case let .remove(mark):
            begin(123)
            var first = true
            self.key("mark", &first)
            try self.value(mark)
            self.key("name", &first)
            try self.value("remove")
            end(125)
        }
    }

    mutating func value(_ value: borrowing IPCWindowGatherReach) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCWindowGatherRequest) throws {
        begin(123)
        var first = true
        self.key("from", &first)
        try self.value(value.from)
        self.key("windowIds", &first)
        try self.value(value.windowIds)
        end(125)
    }

    mutating func value(_ value: borrowing IPCDwindleRequest) throws {
        begin(123)
        var first = true
        self.key("name", &first)
        try self.value(value.name)
        self.key("tree", &first)
        try self.value(value.tree)
        end(125)
    }

    mutating func value(_ value: borrowing IPCSubscribeRequest) throws {
        begin(123)
        var first = true
        self.key("allChannels", &first)
        try self.value(value.allChannels)
        self.key("channels", &first)
        try self.value(value.channels)
        self.key("sendInitial", &first)
        try self.value(value.sendInitial)
        end(125)
    }
}
