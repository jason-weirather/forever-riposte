-- SPDX-License-Identifier: Apache-2.0
-- Real Core/UI flows over simulated widgets; OS clipboard behavior remains a
-- live-client check. No clipboard library or gameplay operation is involved.
local ns = ...
local W, UI, R = TestWoW, ns.UI, ns.Report
local checks = 0
local function check(value, message) checks = checks + 1; assert(value, message) end
local function selected(edit)
    return edit.focus == true and edit.selection and edit.selection[1] == 0 and edit.selection[2] == nil
end

RequestRaidInfo = nil
local runs = 0
ns.collectors = {{id="selection_fixture", title="Selection fixture", collect=function(section, ctx)
    runs = runs + 1
    R.field(section, "View", ctx.mode)
    R.field(section, "Collection", runs)
end}}

SlashCmdList.FOREVERRIPOSTE("")
local edit, selectAll, refresh, mode, close
for _, frame in ipairs(W.frames) do
    if frame.kind == "EditBox" then edit = frame end
    if frame.kind == "Button" then
        if frame.text == "Select all" then selectAll = frame end
        if frame.text == "Refresh" then refresh = frame end
        if frame.text == "Full details" then mode = frame end
        if frame.text == "Close" then close = frame end
    end
end
check(edit and selectAll and refresh and mode and close, "Native export controls exist")
check(not selected(edit) and not selectAll.enabled, "Empty/busy window is not selected for copy")

local focuses, readbacks = 0, 0
local originalFocus, originalGetText = edit.SetFocus, edit.GetText
edit.SetFocus = function(self)
    focuses = focuses + 1
    check(readbacks > 0 and self.text == UI.GetReport(), "Focus only follows whole-report readback")
    originalFocus(self)
end
edit.GetText = function(self)
    readbacks = readbacks + 1
    return originalGetText(self)
end
W.runTimers()
check(selected(edit), "Slash-command result is focused with the full report selected")
check(edit.text == UI.GetReport() and selectAll.enabled, "Selected text is the complete verified report")
check(edit.cursor == 0, "Cursor starts at the beginning of the selected report")

local first = UI.GetReport()
refresh.scripts.OnClick()
check(not edit.focus and edit.selection[2] == 0 and not selectAll.enabled, "Refresh clears old focus and selection while collecting")
selectAll.scripts.OnClick()
check(not edit.focus, "Even a direct Select all callback cannot focus a busy report")
W.runTimers()
check(UI.GetReport() ~= first and selected(edit), "Refresh automatically selects its new result")
mode.scripts.OnClick()
W.runTimers()
check(ns.GetMode() == "full" and selected(edit), "Switching view selects the newly collected full report")

-- Finishing after close must retain data without taking keyboard control back.
refresh.scripts.OnClick()
close.scripts.OnClick()
local before = focuses
W.runTimers()
check(not ForeverRiposteExportFrame.shown and not edit.focus and focuses == before, "Closed-window completion never reopens or steals focus")
check(edit.text == UI.GetReport() and edit.selection[2] == 0, "Hidden completed report is retained without a selection")
selectAll.scripts.OnClick()
check(focuses == before, "Hidden-window Select all is ignored")

SlashCmdList.FOREVERRIPOSTE("")
W.runTimers()
check(selected(edit), "A new explicit open selects its fresh completed report")

-- Native readback is the gate even for a very large Unicode report.
local large = string.rep("A synthetic line: 漢字 🐾\n", 6000) .. "<!-- End of Forever Riposte snapshot -->\n"
UI.SetReport(large, {mode="compact"})
check(edit.text == large and selected(edit), "Large Unicode document is selected as one whole report")
local originalSetText = edit.SetText
edit.SetText = function(self, text) originalSetText(self, text:sub(1, 24000)) end
before = focuses
UI.SetReport(large, {mode="compact"})
check(UI.GetReport() == large and edit.text == "", "Truncation keeps the original and clears the incomplete display")
check(not selected(edit) and not selectAll.enabled and focuses == before, "Truncated text is never focused or selected for copy")
selectAll.scripts.OnClick()
check(focuses == before, "Select all cannot bypass the truncation guard")
edit.SetText = originalSetText

edit.GetText = function() return {__secret=true} end
UI.SetReport("A readable original", {mode="compact"})
check(not selected(edit) and not selectAll.enabled and focuses == before, "Restricted widget readback fails closed without focus")
edit.GetText = function(self)
    readbacks = readbacks + 1
    return originalGetText(self)
end
UI.SetReport(large, {mode="compact"})
check(selected(edit), "A later verified result restores automatic selection")

before = focuses
edit.text = "Accidental typing"
edit.scripts.OnTextChanged(edit, true)
check(edit.text == large and UI.GetReport() == large, "Accidental typing restores the frozen report")
check(not edit.focus and edit.selection[2] == 0 and focuses == before, "Accidental-edit restoration does not auto-select or steal focus")
selectAll.scripts.OnClick()
check(selected(edit), "Manual Select all remains available to restore selection")

UI.SetReport("")
check(not selected(edit) and not selectAll.enabled, "Empty report never requests automatic selection")

-- Core generation guards must prevent obsolete results from taking focus.
before, runs = focuses, 0
ns.Refresh("compact")
ns.Refresh("full")
W.runTimers()
check(runs == 1 and focuses == before + 1 and selected(edit), "Only the latest refresh result takes focus")
local stable = UI.GetReport()
before = focuses
ns.Refresh()
W.runOne()
W.combat = true
W.event("PLAYER_REGEN_DISABLED")
W.runTimers()
check(UI.GetReport() == stable and focuses == before and not edit.focus, "Combat cancellation preserves the old report without refocusing")
W.combat = false
check(W.mutations == 0, "Automatic selection uses only the addon UI")
print("Automatic selection: " .. checks .. " assertions passed")
