-- Simulated widgets and event queue, not a renderer or game API implementation.
TestWoW = { clock = 100, timers = {}, frames = {}, messages = {}, combat = false, mutations = 0 }
local W = TestWoW
SlashCmdList, UISpecialFrames = {}, {}
local Frame = {}
Frame.__index = Frame

function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:RegisterEvent(name) self.events[name] = true end
function Frame:SetSize(w, h) self.width, self.height = w, h end
function Frame:SetWidth(w) self.width = w end
function Frame:SetHeight(h) self.height = h end
function Frame:GetWidth() return self.width or 800 end
function Frame:GetHeight() return self.height or 500 end
function Frame:Hide()
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Frame:Show() self.shown = true end
function Frame:IsShown() return self.shown end
function Frame:SetText(text)
    self.text = text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
end
function Frame:GetText() return self.text or "" end
function Frame:SetEnabled(value) self.enabled = value end
function Frame:SetScrollChild(child) self.child = child end
function Frame:SetVerticalScroll(value) self.scroll = value end
function Frame:GetVerticalScroll() return self.scroll or 0 end
function Frame:GetVerticalScrollRange() return 20000 end
function Frame:SetFocus() self.focus = true end
function Frame:ClearFocus() self.focus = false end
function Frame:SetCursorPosition(value) self.cursor = value end
function Frame:HighlightText(first, last) self.selection = {first, last} end
for _, name in ipairs({
    "SetPoint", "SetFrameStrata", "SetClampedToScreen", "SetMovable", "EnableMouse",
    "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetAllPoints",
    "SetColorTexture", "SetJustifyH", "SetJustifyV", "SetWordWrap", "RegisterForDrag",
    "StartMoving", "StopMovingOrSizing", "SetMultiLine", "SetAutoFocus", "SetMaxLetters",
    "SetMaxBytes", "SetAltArrowKeyMode", "SetFontObject", "SetTextInsets", "UpdateScrollChildRect",
    "EnableMouseWheel",
}) do Frame[name] = function() end end

function CreateFrame(kind, name, parent, template)
    local frame = setmetatable({ kind = kind, name = name, parent = parent, template = template,
        scripts = {}, events = {}, enabled = true }, Frame)
    W.frames[#W.frames + 1] = frame
    if name then _G[name] = frame end
    return frame
end
function Frame:CreateFontString(...) return CreateFrame("FontString", nil, self) end
function Frame:CreateTexture(...) return CreateFrame("Texture", nil, self) end
UIParent = CreateFrame("Frame", "UIParent")
UIParent:SetSize(1280, 800)

function W.event(name, ...)
    for _, frame in ipairs(W.frames) do
        if frame.events[name] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, name, ...) end
    end
end
function W.runOne()
    table.sort(W.timers, function(a, b) return a.at < b.at end)
    local timer = table.remove(W.timers, 1)
    if not timer then return false end
    W.clock = timer.at
    timer.fn()
    return true
end
function W.runTimers()
    local n = 0
    while W.runOne() do
        n = n + 1
        assert(n < 2000, "Timer queue did not terminate")
    end
    return n
end
C_Timer = { After = function(delay, fn) W.timers[#W.timers + 1] = {at = W.clock + delay, fn = fn} end }
GetTime = function() return W.clock end
GetServerTime = function() return 1796493600 end
date = os.date
GetLocale = function() return "enUS" end
GetBuildInfo = function() return "1.60.1", "71309", "Dec 5 2026", 16001 end
InCombatLockdown = function() return W.combat end
UnitAffectingCombat = function() return W.combat end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) W.messages[#W.messages + 1] = text end }
issecretvalue = function(value) return type(value) == "table" and rawget(value, "__secret") == true end
canaccessvalue = function(value) return not issecretvalue(value) end
canaccesstable = function(value) return not rawget(value, "__inaccessible") end
local function forbidden()
    W.mutations = W.mutations + 1
    error("Gameplay mutation or forbidden live value query")
end
for _, name in ipairs({"UseItemByName", "EquipItemByName", "CastSpellByName", "SendChatMessage",
    "AbandonQuest", "AcceptQuest", "BuyMerchantItem", "ResetInstances", "UnitHealth"}) do _G[name] = forbidden end

function W.section(ns, id, ctx)
    for _, collector in ipairs(ns.collectors) do
        if collector.id == id then
            local section = ns.Report.section(collector.id, collector.title)
            collector.collect(section, ctx or {})
            return section
        end
    end
    error("Unknown collector: " .. id)
end
function W.markdown(ns, section)
    return ns.Report.render({client = "Synthetic test fixture", locale = "enUS",
        timestamp = "2026-12-05T00:00:00Z", elapsed = 0, sections = {section}})
end
