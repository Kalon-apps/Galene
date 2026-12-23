// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#pragma once

#include "GaleneLuau.h"
#include "GaleneScriptHost.h"

#include <atomic>
#include <cstdint>
#include <dispatch/dispatch.h>
#include <string>
#include <vector>

namespace galene_detail {

struct ScriptRuntime {
    lua_State *main = nullptr;
    lua_State *thread = nullptr;
    size_t limit = 0;
    size_t used = 0;
    size_t peak = 0;
    uint64_t allocations = 0;
    uint64_t budget = 0;
    uint64_t callStartCPU = 0;
    uint64_t lastCallCPU = 0;
    bool inCall = false;
    bool latched = false;
    std::atomic<bool> pending{false};
    dispatch_source_t timer = nullptr;
};

struct CallScope {
    ScriptRuntime *vm;

    CallScope(ScriptRuntime *vm, uint64_t budget);
    ~CallScope();
};

lua_State *openRuntime(ScriptRuntime &vm, size_t limit, void *userdata, bool trackPeak);
void sandboxRuntime(ScriptRuntime &vm);
void closeRuntime(ScriptRuntime &vm) noexcept;
galene_status finish(ScriptRuntime *vm, lua_State *L, int status, char *error, size_t capacity);
galene_status enforceBudget(ScriptRuntime *vm, galene_status status, char *error, size_t capacity);
void copyMessage(const char *message, char *error, size_t capacity);
void copyValueMessage(lua_State *L, int index, char *error, size_t capacity);
uint64_t threadCPU() noexcept;
lua_CompileOptions scriptCompileOptions();
struct NativeBudgetExceeded {};
bool encodeJSONValue(lua_State *L, int index, std::vector<uint8_t> &output, size_t limit, std::string &error);

}
