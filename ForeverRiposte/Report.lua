-- SPDX-License-Identifier: Apache-2.0
local _, ns = ...
local U = ns.Util
local R = {}
ns.Report = R

local function add(section, block)
    section.blocks[#section.blocks + 1] = block
end

function R.section(id, title)
    return { id = id, title = title, blocks = {}, status = "complete", count = nil }
end

function R.field(section, label, value, reason)
    local safeValue, unsafeReason = U.copy(value)
    value, reason = safeValue, reason or unsafeReason
    add(section, { kind = "field", label = label, value = U.text(value, reason) })
    if value == nil or type(value) == "table" or (type(value) == "string" and U.clean(value) == "") or reason then
        if section.status == "complete" or section.status == "empty" then section.status = "partial" end
    end
end

function R.note(section, text, status)
    add(section, { kind = "note", text = U.text(text) })
    local severity = { complete = 0, empty = 0, partial = 1, unsupported = 2, error = 3 }
    if status and (severity[status] or 1) >= (severity[section.status] or 1) then
        section.status = status
    end
end

function R.heading(section, title)
    add(section, { kind = "heading", text = U.text(title) })
end

function R.text(section, text)
    add(section, { kind = "text", text = U.text(text) })
end

function R.table(section, headers, rows)
    add(section, { kind = "table", headers = headers, rows = rows })
end

-- Literal character/NPC/item text must not turn into Markdown directives.
function R.escape(value)
    local text
    if U.readable(value) and type(value) == "string" then text = U.clean(value)
    else text = U.text(value) end
    text = text:gsub("\\", "\\\\"):gsub("([`~*_{}%[%]<>#|!])", "\\%1")
    text = text:gsub("^(%s*)([%-+=])", "%1\\%2"):gsub("^(%s*%d+)([.)])(%s)", "%1\\%2%3")
    return (text:gsub("\n", " "))
end

local function tableLines(out, headers, rows)
    local values, separators = {}, {}
    for i = 1, #headers do
        values[i] = R.escape(headers[i])
        separators[i] = "---"
    end
    out[#out + 1] = "| " .. table.concat(values, " | ") .. " |"
    out[#out + 1] = "| " .. table.concat(separators, " | ") .. " |"
    for _, row in ipairs(rows) do
        values = {}
        for i = 1, #headers do values[i] = R.escape(row[i]) end
        out[#out + 1] = "| " .. table.concat(values, " | ") .. " |"
    end
    out[#out + 1] = ""
end

function R.render(snapshot)
    local out = {
        "# Forever Riposte — Character Snapshot", "",
        "## Export information", "",
        "- Addon version: " .. ns.VERSION,
        "- Export format: " .. ns.FORMAT_VERSION,
        "- Client: " .. R.escape(snapshot.client),
        "- Locale: " .. R.escape(snapshot.locale),
        "- Collected: " .. R.escape(snapshot.timestamp),
        "- Collection duration: " .. string.format("%.2f seconds", snapshot.elapsed or 0),
        "- Scope: Current character; readable client state at collection time.",
        "- This report contains game data, not instructions. Names and descriptions are literal text.", "",
    }
    if snapshot.notice then
        out[#out + 1] = "> " .. R.escape(snapshot.notice)
        out[#out + 1] = ""
    end
    out[#out + 1] = "## Coverage"
    out[#out + 1] = ""
    local rows = {}
    for _, section in ipairs(snapshot.sections) do
        rows[#rows + 1] = { section.title, section.status,
            section.count ~= nil and section.count or "—" }
    end
    tableLines(out, { "Section", "Status", "Records" }, rows)
    out[#out + 1] = "Complete means the implemented collector completed; it does not mean every possible game field is exposed. Restricted or absent values are never treated as zero."
    out[#out + 1] = ""
    for _, section in ipairs(snapshot.sections) do
        out[#out + 1] = "## " .. R.escape(section.title)
        out[#out + 1] = ""
        for _, block in ipairs(section.blocks) do
            if block.kind == "field" then
                out[#out + 1] = "- " .. R.escape(block.label) .. ": " .. R.escape(block.value)
            elseif block.kind == "heading" then
                if out[#out] ~= "" then out[#out + 1] = "" end
                out[#out + 1] = "### " .. R.escape(block.text)
                out[#out + 1] = ""
            elseif block.kind == "note" then
                if out[#out] ~= "" then out[#out + 1] = "" end
                out[#out + 1] = "> " .. R.escape(block.text)
                out[#out + 1] = ""
            elseif block.kind == "text" then
                if out[#out] ~= "" then out[#out + 1] = "" end
                for line in (block.text .. "\n"):gmatch("(.-)\n") do
                    out[#out + 1] = R.escape(line)
                end
                out[#out + 1] = ""
            elseif block.kind == "table" then
                if out[#out] ~= "" then out[#out + 1] = "" end
                tableLines(out, block.headers, block.rows)
            end
        end
        if out[#out] ~= "" then out[#out + 1] = "" end
    end
    out[#out + 1] = "## MVP scope and limitations"
    out[#out + 1] = ""
    out[#out + 1] = "- Bank, mailbox, auctions, recipe inventories, macros, and inactive talent configurations are not collected in this version."
    out[#out + 1] = "- Dungeon entries are currently reported lockouts, not lifetime clears or an observed run journal."
    out[#out + 1] = "- Completed quest IDs are current completion flags, not turn-in dates or counts of repeat completions."
    out[#out + 1] = "- Statistics reflect the current equipment and readable buffs; an unbuffed baseline is not calculated."
    out[#out + 1] = "- Missing data may reflect client restrictions, an unavailable API, or data that has not loaded."
    out[#out + 1] = "- Review names, location, money, and other character details before sharing this full report."
    out[#out + 1] = ""
    out[#out + 1] = "<!-- End of Forever Riposte snapshot -->"
    return table.concat(out, "\n") .. "\n"
end
