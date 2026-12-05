-- SPDX-License-Identifier: Apache-2.0
-- Contract: pass the loaded addon namespace before its first UI.Show().
-- These tests require Lua 5.1 only, with no WoW frame mocks or dependencies.
local ns = ...
assert(type(ns) == "table" and type(ns.UI) == "table", "UI namespace required")
local UI = ns.UI

-- Single-copy state has no byte/page boundary. Real edit box behavior is
-- exercised by test_mvp's widget fixture; the live client remains authoritative.
assert(UI.SplitText == nil, "The default export no longer paginates")
local cases = 0
for _, text in ipairs({"", "abc", string.rep("x", 24001),
        string.rep("漢字🧬\n", 12000), string.rep("A", 500000)}) do
    UI.SetReport(text)
    assert(UI.GetReport() == text, "Report bytes must survive regardless of size")
    cases = cases + 1
end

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
    assert(UI.GetReport() == large, "GetReport must return the full export, without pagination")
    assert(calls == 0, "lazy state operations constructed a frame")
end)

CreateFrame = originalCreateFrame
UI.SetBusy(nil)
UI.SetReport(previousReport, nil)
assert(ok, failure)

print("UI tests passed: " .. cases .. " single-document cases and lazy report state.")
return true
