// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#include "ScriptHostInternal.h"
#include "ScriptUTF8.h"

#include <array>
#include <charconv>
#include <cmath>
#include <utility>

namespace {

constexpr int valueDepth = 64;
thread_local bool expireNextCheck = false;

struct NativeBudget {
    lua_State *L;
    size_t work = 0;

    void check(size_t amount = 1) {
        work += amount;
        if (work >= GALENE_NATIVE_BUDGET_INTERVAL) { checkClock(); }
    }

    [[gnu::noinline, gnu::cold]] void checkClock() {
        work = 0;
        void *context = nullptr;
        lua_getallocf(L, &context);
        auto *vm = static_cast<galene_detail::ScriptRuntime *>(context);
        if (vm == nullptr || !vm->inCall) { return; }
        bool expired = std::exchange(expireNextCheck, false);
        if (!expired && !vm->latched && galene_detail::threadCPU() - vm->callStartCPU <= vm->budget) { return; }
        vm->latched = true;
        throw galene_detail::NativeBudgetExceeded{};
    }
};

struct Encoder {
    lua_State *L;
    std::vector<uint8_t> &output;
    size_t limit;
    std::string &error;
    NativeBudget budget;
    std::array<const void *, valueDepth + 1> parents{};

    bool fail(const char *message) {
        error = message;
        return false;
    }

    bool append(const void *bytes, size_t length) {
        if (length > limit - output.size()) { return fail("encoded value exceeds byte limit"); }
        const auto *start = static_cast<const uint8_t *>(bytes);
        output.insert(output.end(), start, start + length);
        budget.check(length);
        return true;
    }

    bool byte(uint8_t value) { return append(&value, 1); }

    bool string(const char *value, size_t length) {
        if (!byte('"')) { return false; }
        for (size_t index = 0; index < length;) {
            unsigned char character = static_cast<unsigned char>(value[index]);
            if (character < 0x20) {
                constexpr char hex[] = "0123456789abcdef";
                char escaped[] = {'\\', 'u', '0', '0', hex[character >> 4], hex[character & 15]};
                if (!append(escaped, sizeof escaped)) { return false; }
                index++;
            } else if (character == '"' || character == '\\') {
                if (!byte('\\') || !byte(character)) { return false; }
                index++;
            } else {
                size_t width = galene_detail::utf8Width(value + index, length - index);
                if (width == 0) { return fail("JSON strings must contain valid UTF-8"); }
                if (!append(value + index, width)) { return false; }
                index += width;
            }
        }
        return byte('"');
    }

    bool value(int index, int depth) {
        if (depth > valueDepth) { return fail("value exceeds depth 64"); }
        if (!lua_checkstack(L, 6)) { return fail("value exceeds stack capacity"); }
        index = lua_absindex(L, index);
        budget.check();
        int type = lua_type(L, index);
        if (type == LUA_TNIL) { return append("null", 4); }
        if (type == LUA_TBOOLEAN) {
            bool boolean = lua_toboolean(L, index);
            return append(boolean ? "true" : "false", boolean ? 4 : 5);
        }
        if (type == LUA_TNUMBER) {
            double number = lua_tonumber(L, index);
            if (!std::isfinite(number)) { return fail("values require finite numbers"); }
            char buffer[64];
            auto converted = std::to_chars(buffer, buffer + sizeof buffer, number);
            return converted.ec == std::errc() ? append(buffer, static_cast<size_t>(converted.ptr - buffer))
                : fail("number cannot be encoded");
        }
        if (type == LUA_TSTRING) {
            size_t length = 0;
            const char *bytes = lua_tolstring(L, index, &length);
            if (length > limit) { return fail("encoded value exceeds byte limit"); }
            return string(bytes, length);
        }
        if (type != LUA_TTABLE) { return fail("values require nil, booleans, numbers, strings, arrays or records"); }
        const void *identity = lua_topointer(L, index);
        for (int parent = 0; parent < depth; parent++) {
            if (parents[parent] == identity) { return fail("values must be acyclic"); }
        }
        parents[depth] = identity;
        uint32_t arrays = 0;
        uint32_t records = 0;
        int length = lua_objlen(L, index);
        int iterator = 0;
        while ((iterator = lua_rawiter(L, index, iterator)) >= 0) {
            budget.check();
            int keyType = lua_type(L, -2);
            if (keyType == LUA_TSTRING) { records++; }
            else if (keyType == LUA_TNUMBER) {
                double key = lua_tonumber(L, -2);
                if (key < 1 || key > length || key != std::floor(key)) {
                    return fail("values require dense arrays or string-keyed records");
                }
                arrays++;
            } else { return fail("values require dense arrays or string-keyed records"); }
            lua_pop(L, 2);
            if (arrays != 0 && records != 0) { return fail("values cannot mix array and record keys"); }
            if (static_cast<size_t>(arrays) + records > limit) { return fail("encoded value exceeds byte limit"); }
        }
        if (arrays != 0 && arrays != static_cast<uint32_t>(length)) { return fail("values require dense arrays"); }
        const bool array = arrays != 0;
        if (!byte(array ? '[' : '{')) { return false; }
        if (array) {
            for (uint32_t element = 1; element <= arrays; element++) {
                if (element != 1 && !byte(',')) { return false; }
                lua_rawgeti(L, index, static_cast<int>(element));
                if (!value(-1, depth + 1)) { return false; }
                lua_pop(L, 1);
            }
        } else {
            iterator = 0;
            bool first = true;
            while ((iterator = lua_rawiter(L, index, iterator)) >= 0) {
                if (!first && !byte(',')) { return false; }
                first = false;
                size_t size = 0;
                const char *key = lua_tolstring(L, -2, &size);
                if (!string(key, size) || !byte(':') || !value(-1, depth + 1)) { return false; }
                lua_pop(L, 2);
            }
        }
        return byte(array ? ']' : '}');
    }
};

}

namespace galene_detail {

bool encodeJSONValue(lua_State *L, int index, std::vector<uint8_t> &output, size_t byteLimit, std::string &error) {
    int top = lua_gettop(L);
    output.clear();
    error.clear();
    Encoder encoder{L, output, byteLimit, error, {L}};
    bool result = encoder.value(index, 0);
    lua_settop(L, top);
    if (!result) { output.clear(); }
    return result;
}

}

void galene_native_budget_expire_next_check(void) noexcept {
    expireNextCheck = true;
}

bool galene_native_budget_cancel_expiry(void) noexcept {
    return std::exchange(expireNextCheck, false);
}
