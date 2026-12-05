-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...

local UI = {}
ns.UI = UI

local DEFAULT_CHUNK_BYTES = 24000
local WINDOW_NAME = "ForeverRiposteExportFrame"
local state = {
    report = "",
    parts = { "" },
    part = 1,
}

-- Parts concatenate to the original text, without headings or added newlines.
-- The limit counts bytes. Four bytes is the minimum so a UTF-8 codepoint fits.
-- Prefer a complete line; exceptionally long lines are split at codepoints.
function UI.SplitText(text, limit)
    assert(type(text) == "string", "SplitText expects a string")
    limit = tonumber(limit) or DEFAULT_CHUNK_BYTES
    assert(limit == limit and limit < math.huge and limit > -math.huge, "SplitText expects a finite limit")
    limit = math.max(4, math.floor(limit))

    if #text == 0 then
        return { "" }
    end

    local parts = {}
    local first = 1
    while first <= #text do
        local last = math.min(first + limit - 1, #text)
        if last < #text then
            -- If the next byte continues a codepoint, put that whole
            -- codepoint in the next part instead.
            local nextByte = string.byte(text, last + 1)
            while last >= first and nextByte and nextByte >= 128 and nextByte <= 191 do
                last = last - 1
                nextByte = string.byte(text, last + 1)
            end

            -- Malformed UTF-8 must not cause an infinite loop. The renderer
            -- normally supplies valid UTF-8; preserve all bytes even here.
            if last < first then
                last = math.min(first + limit - 1, #text)
            end

            local candidate = string.sub(text, first, last)
            local newline = string.match(candidate, "^.*()\n")
            if newline then
                last = first + newline - 1
            elseif string.byte(text, last) == 13 and string.byte(text, last + 1) == 10 and last > first then
                last = last - 1
            end
        end
        parts[#parts + 1] = string.sub(text, first, last)
        first = last + 1
    end
    return parts
end

local function currentPart()
    return state.parts[state.part] or ""
end

local function updateControls()
    if not state.window then
        return
    end

    local partText = string.format("Part %d of %d", state.part, #state.parts)
    if state.busy then
        state.status:SetText(state.busy .. "  |  " .. partText)
    elseif state.report == "" then
        state.status:SetText("No export yet. Refresh to collect a character snapshot.")
    else
        state.status:SetText(string.format("%s  |  %d bytes in this part  |  %d bytes total", partText, #currentPart(), #state.report))
    end

    if #state.parts > 1 then
        state.instructions:SetText("Select all, then use your system's copy shortcut. Copy every part in order; join them without adding text.")
    else
        state.instructions:SetText("Select all, then use your system's copy shortcut. The report stays fixed until you refresh it.")
    end

    state.previous:SetEnabled(state.part > 1)
    state.next:SetEnabled(state.part < #state.parts)
    state.selectAll:SetEnabled(state.report ~= "")
    state.refresh:SetEnabled(not state.busy)
end

local function showPart(index)
    state.part = math.max(1, math.min(index, #state.parts))
    if not state.window then
        return
    end

    state.settingText = true
    state.edit:ClearFocus()
    state.edit:SetText(currentPart())
    state.edit:SetCursorPosition(0)
    state.settingText = nil
    state.scroll:UpdateScrollChildRect()
    state.scroll:SetVerticalScroll(0)
    updateControls()
end

local function button(parent, text, width)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetSize(width, 24)
    control:SetText(text)
    return control
end

local function createWindow()
    if state.window then
        return
    end

    local ok, frame = pcall(CreateFrame, "Frame", WINDOW_NAME, UIParent, "BackdropTemplate")
    if not ok or not frame then
        frame = CreateFrame("Frame", WINDOW_NAME, UIParent)
    end
    frame:Hide()

    local parentWidth = UIParent:GetWidth()
    local parentHeight = UIParent:GetHeight()
    if not parentWidth or parentWidth <= 0 then
        parentWidth = 1024
    end
    if not parentHeight or parentHeight <= 0 then
        parentHeight = 768
    end
    local width = math.max(1, math.min(900, parentWidth - 32))
    local height = math.max(1, math.min(650, parentHeight - 32))
    local compact = width < 560
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)

    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        frame:SetBackdropColor(0.055, 0.065, 0.08, 0.98)
        frame:SetBackdropBorderColor(0.45, 0.5, 0.6, 1)
    else
        local background = frame:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints(frame)
        background:SetColorTexture(0.055, 0.065, 0.08, 0.98)
    end

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -15)
    title:SetPoint("TOPRIGHT", -100, -15)
    title:SetJustifyH("LEFT")
    title:SetText("Forever Riposte")

    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 8, -6)
    drag:SetPoint("TOPRIGHT", -100, -6)
    drag:SetHeight(30)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
    end)

    local close = button(frame, "Close", 72)
    close:SetPoint("TOPRIGHT", -16, -10)
    close:SetScript("OnClick", function()
        frame:Hide()
    end)

    local instructions = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    instructions:SetPoint("TOPLEFT", 16, -43)
    instructions:SetPoint("TOPRIGHT", -16, -43)
    instructions:SetHeight(30)
    instructions:SetJustifyH("LEFT")
    instructions:SetJustifyV("TOP")
    instructions:SetWordWrap(true)

    local status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("TOPLEFT", 16, -77)
    status:SetPoint("TOPRIGHT", -16, -77)
    status:SetHeight(28)
    status:SetJustifyH("LEFT")
    status:SetJustifyV("TOP")
    status:SetWordWrap(true)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -110)
    scroll:SetPoint("BOTTOMRIGHT", -36, compact and 84 or 50)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    if edit.SetMaxBytes then
        edit:SetMaxBytes(0)
    end
    edit:SetAltArrowKeyMode(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetTextInsets(4, 4, 4, 4)
    edit:SetWidth(math.max(1, width - 64))
    edit:SetHeight(1)
    scroll:SetScrollChild(edit)

    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        frame:Hide()
    end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and not state.settingText then
            -- Native selection/copy shortcuts still work. Accidental typing,
            -- cutting, or pasting cannot alter the frozen export.
            state.settingText = true
            self:SetText(currentPart())
            self:SetCursorPosition(0)
            self:HighlightText(0)
            state.settingText = nil
        end
        scroll:UpdateScrollChildRect()
    end)
    edit:SetScript("OnSizeChanged", function()
        scroll:UpdateScrollChildRect()
    end)
    edit:SetScript("OnCursorChanged", function(_, _, y, _, cursorHeight)
        if state.settingText then
            return
        end
        local top = -y
        local visibleTop = scroll:GetVerticalScroll()
        local visibleHeight = scroll:GetHeight()
        local newOffset
        if top < visibleTop then
            newOffset = top
        elseif top + cursorHeight > visibleTop + visibleHeight then
            newOffset = top + cursorHeight - visibleHeight
        end
        if newOffset then
            scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), newOffset)))
        end
    end)
    scroll:SetScript("OnSizeChanged", function(self)
        edit:SetWidth(math.max(1, self:GetWidth() - 4))
        self:UpdateScrollChildRect()
    end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maximum = self:GetVerticalScrollRange()
        self:SetVerticalScroll(math.max(0, math.min(maximum, self:GetVerticalScroll() - delta * 36)))
    end)

    local selectAll = button(frame, "Select all", 110)
    local refresh = button(frame, "Refresh", 82)
    local previous = button(frame, "Previous", 78)
    local nextPart = button(frame, "Next", 62)
    if compact then
        selectAll:SetPoint("BOTTOMLEFT", 16, 46)
        refresh:SetPoint("BOTTOMRIGHT", -16, 46)
        previous:SetPoint("BOTTOMLEFT", 16, 14)
        nextPart:SetPoint("BOTTOMRIGHT", -16, 14)
    else
        selectAll:SetPoint("BOTTOMLEFT", 16, 14)
        refresh:SetPoint("LEFT", selectAll, "RIGHT", 8, 0)
        nextPart:SetPoint("BOTTOMRIGHT", -16, 14)
        previous:SetPoint("RIGHT", nextPart, "LEFT", -8, 0)
    end
    selectAll:SetScript("OnClick", function()
        edit:SetFocus()
        edit:SetCursorPosition(0)
        edit:HighlightText(0)
    end)
    refresh:SetScript("OnClick", function()
        if not state.busy and type(ns.Refresh) == "function" then
            ns.Refresh()
        end
    end)
    previous:SetScript("OnClick", function()
        showPart(state.part - 1)
    end)
    nextPart:SetScript("OnClick", function()
        showPart(state.part + 1)
    end)
    frame:SetScript("OnHide", function()
        edit:ClearFocus()
        frame:StopMovingOrSizing()
    end)

    state.window = frame
    state.edit = edit
    state.scroll = scroll
    state.status = status
    state.instructions = instructions
    state.selectAll = selectAll
    state.refresh = refresh
    state.previous = previous
    state.next = nextPart

    if type(UISpecialFrames) == "table" then
        local registered = false
        for _, name in ipairs(UISpecialFrames) do
            if name == WINDOW_NAME then
                registered = true
                break
            end
        end
        if not registered then
            table.insert(UISpecialFrames, WINDOW_NAME)
        end
    end
    showPart(state.part)
end

function UI.Show()
    createWindow()
    state.window:Show()
end

function UI.SetBusy(text)
    if text and text ~= "" then
        state.busy = ns.Util and ns.Util.clean and ns.Util.clean(text) or tostring(text)
    else
        state.busy = nil
    end
    updateControls()
end

function UI.SetReport(markdown, snapshot)
    assert(type(markdown) == "string", "SetReport expects Markdown text")
    state.report = markdown
    state.snapshot = snapshot
    state.parts = UI.SplitText(markdown)
    state.busy = nil
    showPart(1)
end

function UI.GetReport()
    return state.report
end
