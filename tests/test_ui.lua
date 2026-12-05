-- SPDX-License-Identifier: Apache-2.0
-- Contract: pass the loaded addon namespace before its first UI.Show().
-- These tests require Lua 5.1 only, with no WoW frame mocks or dependencies.
local ns = ...
assert(type(ns) == "table" and type(ns.UI) == "table", "UI namespace required")
local UI = ns.UI

-- Validate UTF-8 independently of the chunker, including complete codepoints
-- and the range restrictions for overlong sequences and surrogate values.
local function assertUTF8(text)
    local position = 1
    while position <= #text do
        local first = string.byte(text, position)
        local length
        if first <= 127 then
            length = 1
        elseif first >= 194 and first <= 223 then
            length = 2
        elseif first >= 224 and first <= 239 then
            length = 3
        elseif first >= 240 and first <= 244 then
            length = 4
        else
            error("UTF-8 part starts with an invalid or continuation byte")
        end

        for offset = 1, length - 1 do
            local continuation = string.byte(text, position + offset)
            assert(continuation and continuation >= 128 and continuation <= 191, "split a UTF-8 codepoint")
        end
        local second = string.byte(text, position + 1)
        if first == 224 then assert(second >= 160, "overlong UTF-8 sequence") end
        if first == 237 then assert(second <= 159, "UTF-8 surrogate sequence") end
        if first == 240 then assert(second >= 144, "overlong UTF-8 sequence") end
        if first == 244 then assert(second <= 143, "UTF-8 codepoint exceeds Unicode") end
        position = position + length
    end
end

local cases = 0
local function checkParts(text, requestedLimit, byteLimit, validateUTF8)
    local parts = UI.SplitText(text, requestedLimit)
    assert(type(parts) == "table" and #parts >= 1, "missing copy parts")
    assert(table.concat(parts) == text, "copy parts lost, reordered, or inserted bytes")
    for _, part in ipairs(parts) do
        assert(#part <= byteLimit, "copy part exceeds its byte limit")
        assert(#text == 0 or #part > 0, "unexpected empty copy part")
        if validateUTF8 ~= false then
            assertUTF8(part)
        end
    end
    cases = cases + 1
    return parts
end

local fixtures = {
    "",
    "abc",
    "a\nb\nc\n",
    "a\rb\r\nc\r\n",
    string.rep("a", 100000),
    string.rep("abc\n", 30000),
    string.rep("漢字🧬\n", 12000),
    "abc🧬def漢\n終",
}
for _, text in ipairs(fixtures) do
    for _, limit in ipairs({ 4, 5, 7, 8, 9, 17, 24000 }) do
        checkParts(text, limit, limit)
    end
end

local empty = checkParts("", nil, 24000)
assert(#empty == 1 and empty[1] == "", "empty report should have one empty part")

local exact = checkParts(string.rep("x", 24000), nil, 24000)
assert(#exact == 1, "exactly fitting text should not add a trailing part")
local overflow = checkParts(string.rep("x", 24001), nil, 24000)
assert(#overflow == 2 and #overflow[2] == 1, "overflow byte was lost")

local lines = checkParts("alpha\nbeta\ngamma\n", 11, 11)
assert(lines[1] == "alpha\nbeta\n", "should prefer the last whole line that fits")
assert(lines[2] == "gamma\n", "should retain the final newline")

local crlf = checkParts("abcd\r\nefgh\r\n", 5, 5)
for index = 1, #crlf - 1 do
    assert(not (string.sub(crlf[index], -1) == "\r" and string.sub(crlf[index + 1], 1, 1) == "\n"), "split a CRLF newline")
end

checkParts("🧬🧬🧬", 1, 4) -- Minimum is one full four-byte codepoint.
checkParts("ééééé", 5.9, 5) -- Fractional limits are rounded down.
checkParts(string.rep(string.char(128), 13), 4, 4, false) -- Malformed bytes still make progress and round-trip.

for padding = 0, 7 do
    for limit = 4, 17 do
        checkParts(string.rep("x", padding) .. "é漢🧬é漢🧬\n", limit, limit)
    end
end

assert(not pcall(UI.SplitText, nil), "non-string exports must be rejected")
assert(not pcall(UI.SplitText, {}), "table exports must be rejected")
assert(not pcall(UI.SplitText, "x", math.huge), "infinite limits must be rejected")
assert(not pcall(UI.SplitText, "x", -math.huge), "negative infinite limits must be rejected")
assert(not pcall(UI.SplitText, "x", 0 / 0), "NaN limits must be rejected")

local previousReport = UI.GetReport()
local originalCreateFrame = CreateFrame
local calls = 0
CreateFrame = function()
    calls = calls + 1
    error("UI state operations must not construct a window")
end

local ok, failure = pcall(function()
    local snapshot = { label = "initial snapshot" }
    local markdown = "# Frozen report\n\n| Item | Count |\n| --- | --- |\n| 漢字🧬 | 2 |\n"
    UI.SetBusy("Collecting")
    UI.SetReport(markdown, snapshot)
    assert(UI.GetReport() == markdown, "SetReport should preserve the exact Markdown")

    snapshot.label = "changed after rendering"
    assert(UI.GetReport() == markdown, "snapshot mutation must not alter displayed report text")
    UI.SetBusy("Refreshing")
    assert(UI.GetReport() == markdown, "busy status must retain the frozen report")
    UI.SetBusy(nil)
    UI.SetBusy("")
    assert(UI.GetReport() == markdown, "clearing busy status must retain the report")

    assert(not pcall(UI.SetReport, nil), "non-string reports must be rejected")
    assert(UI.GetReport() == markdown, "rejected report must not destroy the previous report")

    local large = string.rep("## A section\n\nA UTF-8 item: 漢字🧬\n", 4000)
    UI.SetReport(large, {})
    assert(UI.GetReport() == large, "GetReport must return the full export, not only its first copy part")
    assert(calls == 0, "lazy state operations constructed a frame")
end)

CreateFrame = originalCreateFrame
UI.SetBusy(nil)
UI.SetReport(previousReport, nil)
assert(ok, failure)

print("UI tests passed: " .. cases .. " lossless chunk cases and lazy report state.")
return true
