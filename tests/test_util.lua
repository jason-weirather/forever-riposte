-- SPDX-License-Identifier: Apache-2.0
-- The runner loads the production addon first, then passes its namespace here.
local ns = ...
local U, R = ns.Util, ns.Report
local failures, passed = {}, 0

local secret = setmetatable({}, {
    __tostring = function() error("A restricted value was stringified") end,
    __index = function() error("A restricted value was indexed") end,
})
local inaccessibleValue = {}
local inaccessibleTable = { hidden = "must not be copied" }
local temporaryGlobals = {
    "issecretvalue", "canaccessvalue", "canaccesstable",
    "InCombatLockdown", "UnitAffectingCombat",
}

local function equal(actual, expected, message)
    assert(actual == expected, message or "Values differ")
end

local function includes(text, expected, message)
    assert(type(text) == "string" and text:find(expected, 1, true), message or "Expected text is missing")
end

local function excludes(text, unexpected, message)
    assert(type(text) == "string" and not text:find(unexpected, 1, true), message or "Unexpected text is present")
end

local function test(name, body)
    local saved = {}
    for _, key in ipairs(temporaryGlobals) do saved[key] = _G[key] end
    issecretvalue = function(value) return rawequal(value, secret) end
    canaccessvalue = function(value) return not rawequal(value, inaccessibleValue) end
    canaccesstable = function(value) return not rawequal(value, inaccessibleTable) end
    local ok, reason = pcall(body)
    -- Restore even when the assertion fails, including globals originally nil.
    for _, key in ipairs(temporaryGlobals) do _G[key] = saved[key] end
    if ok then passed = passed + 1
    else failures[#failures + 1] = name .. ": " .. tostring(reason) end
end

local function render(section)
    return R.render({
        client = "Forever test client", locale = "enUS",
        timestamp = "2026-12-05T12:00:00Z", elapsed = 0,
        sections = { section },
    })
end

test("scalar values and nil holes survive API collection", function()
    local values, reason = U.call(function() return 7, nil, false, "tail" end)
    equal(reason, nil)
    equal(values.n, 4)
    equal(values[1], 7)
    equal(values[2], nil)
    equal(values[3], false)
    equal(values[4], "tail")
    equal(next(values.issues), nil)
    equal(U.text(0), "0")
    equal(U.text(false), "No")
end)

test("API errors and missing functions remain explicit", function()
    local value, reason = U.call(nil)
    equal(value, nil)
    equal(reason, "unsupported")
    value, reason = U.call(function() error("private error details") end)
    equal(value, nil)
    equal(reason, "API call failed")
    excludes(reason, "private error details")
end)

test("restricted returns are removed without losing readable returns", function()
    local values, reason = U.call(function() return "public", secret, 0 end)
    equal(reason, "partial")
    equal(values.n, 3)
    equal(values[1], "public")
    equal(values[2], nil)
    equal(values.issues[2], "restricted")
    equal(values[3], 0)
    equal(U.text(secret), "Unavailable (restricted by client)")
    equal(U.clean(secret), "")
    equal(U.number(secret), nil)
end)

test("table copies detach public data and omit restricted fields and keys", function()
    local input = { safe = 12, nested = { text = "public" }, hidden = secret }
    input[secret] = "must not escape through a key"
    local result, reason = U.copy(input)
    assert(result ~= input and result.nested ~= input.nested, "API tables must be detached")
    equal(result.safe, 12)
    equal(result.nested.text, "public")
    equal(result.hidden, nil)
    equal(result[secret], nil)
    equal(reason, "restricted")
    result.nested.text = "changed"
    equal(input.nested.text, "public")
end)

test("inaccessible values and tables are not copied", function()
    local value, reason = U.copy(inaccessibleValue)
    equal(value, nil)
    equal(reason, "restricted")
    value, reason = U.copy(inaccessibleTable)
    equal(value, nil)
    equal(reason, "restricted")
end)

test("failed protection checks fail closed", function()
    issecretvalue = function() error("protection query failed") end
    equal(U.readable("public"), false)
    equal(U.copy("public"), nil)
    issecretvalue = function() return false end
    canaccessvalue = function() error("access query failed") end
    equal(U.readable("public"), false)
    canaccessvalue = function() return true end
    canaccesstable = function() error("table access query failed") end
    equal(U.copy({ public = true }), nil)
end)

test("cycles and excessive nesting produce bounded partial copies", function()
    local cyclic = { safe = true }
    cyclic.self = cyclic
    local result, reason = U.copy(cyclic)
    equal(result.safe, true)
    equal(result.self, nil)
    equal(reason, "incomplete data")
    local nested, cursor = {}, nil
    cursor = nested
    for _ = 1, 100 do cursor.child = {}; cursor = cursor.child end
    result, reason = U.copy(nested)
    assert(type(result) == "table")
    equal(reason, "incomplete data")
end)

test("shared public subtrees are copied rather than mistaken for cycles", function()
    local shared = { value = 9 }
    local result, reason = U.copy({ first = shared, second = shared })
    equal(reason, nil)
    equal(result.first.value, 9)
    equal(result.second.value, 9)
    assert(result.first ~= shared and result.second ~= shared)
end)

test("oversized tables stop with an explicit incomplete status", function()
    local input = {}
    for i = 1, 100000 do input[i] = i end
    local result, reason = U.copy(input)
    equal(reason, "incomplete data")
    local count = 0
    for _ in pairs(result) do count = count + 1 end
    assert(count > 0 and count < 100000, "A bounded copy must retain some data and report the omitted remainder")
end)

test("non-finite numbers and executable values cannot enter reports as data", function()
    for _, value in ipairs({ math.huge, -math.huge, 0 / 0 }) do
        local result, reason = U.copy(value)
        equal(result, nil)
        equal(reason, "invalid number")
        equal(U.number(value), nil)
        includes(U.text(value), "Unavailable")
    end
    local result, reason = U.copy(function() end)
    equal(result, nil)
    equal(reason, "unsupported value")
end)

test("WoW formatting is cleaned while readable text and Unicode survive", function()
    equal(U.clean("|cffaabbcc|Hitem:42|h[Blade]|h|r |Ticon:16|t|Aatlas:16:16|a|nA\r\nB\rC\0\1\t"),
        "[Blade] \nA\nB\nC\t")
    equal(U.clean("|cnHIGHLIGHT_FONT_COLOR:Café — 道|r"), "Café — 道")
end)

test("Markdown cells escape formatting and flatten line breaks", function()
    local text = R.escape("A|B\\C\n*D* [E](url) <x> #!")
    includes(text, "A\\|B\\\\C")
    includes(text, "\\*D\\*")
    includes(text, "\\[E\\](url)")
    includes(text, "\\<x\\>")
    includes(text, "\\#\\!")
    excludes(text, "\n")
    includes(R.escape(secret), "Unavailable")
    includes(R.escape("~~literal~~"), "\\~\\~literal\\~\\~", "Literal tildes became GFM strikethrough")
end)

test("tooltip projection ignores opaque metadata and reads surfaced text", function()
    local lines, reason = ns.ReadTooltip(function()
        return { opaque = function() error("must not inspect") end, lines = {
            {leftText="Native text", leftColor={GetRGBA=function() end}},
            {args={{field="leftText", stringVal="Use: Restores 546 mana over 21 sec."},
                {field="rightColor", colorVal={GetRGBA=function() end}}}},
            {type=1}, {type=11},
            [6]={leftText="Armor", rightText="12"},
        }}
    end)
    equal(reason, nil, "Color/method metadata must not mark readable text incomplete")
    equal(#lines, 3)
    equal(lines[2], "Use: Restores 546 mana over 21 sec.")
    equal(lines[3], "Armor — 12")
end)

test("tooltip projection never substitutes another representation for denied text", function()
    local lines, reason = ns.ReadTooltip(function()
        return {lines={{leftText=secret, args={{field="leftText", stringVal="must not escape"}}},
            {leftText="Readable"}}}
    end)
    equal(#lines, 1)
    equal(lines[1], "Readable")
    assert(reason)
    local section = R.section("test", "Tooltip")
    ns.AddTooltip(section, function() return {lines={{type=19}, {leftText="Readable"}}} end)
    equal(section.status, "partial", "Unprocessed typed lines remain an explicit gap")
end)

test("public zero and false do not make a section partial", function()
    local section = R.section("values", "Values")
    R.field(section, "Zero", 0)
    R.field(section, "False", false)
    equal(section.status, "complete")
    includes(render(section), "- Zero: 0")
    includes(render(section), "- False: No")
end)

test("missing field values mark their section partial", function()
    local section = R.section("missing", "Missing")
    R.field(section, "Name", nil, "unsupported")
    equal(section.status, "partial")
    includes(render(section), "Unavailable (unsupported)")
end)

test("later notes do not hide a more severe collection failure", function()
    local section = R.section("failed", "Failed")
    R.note(section, "Collection failed.", "error")
    R.note(section, "Some information is missing.", "partial")
    R.field(section, "Missing", nil)
    R.note(section, "No records returned.", "empty")
    equal(section.status, "error")
end)

test("restricted raw field values are safely represented and marked partial", function()
    local section = R.section("restricted", "Restricted")
    R.field(section, "Name", secret)
    equal(section.status, "partial", "A restricted field must not leave coverage complete")
    includes(render(section), "Unavailable (restricted by client)")
end)

test("invalid numeric fields mark their section partial", function()
    local section = R.section("invalid", "Invalid")
    R.field(section, "Stat", math.huge)
    equal(section.status, "partial", "An invalid number must not leave coverage complete")
    includes(render(section), "Unavailable (invalid number)")
end)

test("an empty reported realm is unavailable rather than complete", function()
    local section = R.section("empty", "Empty")
    R.field(section, "Realm", "")
    equal(section.status, "partial", "An unreported realm must not leave coverage complete")
    includes(render(section), "Unavailable (not reported)")
end)

test("report rendering does not interpret literal text as Markdown blocks", function()
    local section = R.section("literal", "Literal")
    R.text(section, "- injected bullet\n1. injected list\n---\n# injected heading\nInjected setext\n===")
    local text = render(section)
    includes(text, "injected bullet")
    includes(text, "injected list")
    excludes(text, "\n- injected bullet\n", "Literal text became a Markdown bullet")
    excludes(text, "\n1. injected list\n", "Literal text became a Markdown numbered list")
    excludes(text, "\n---\n", "Literal text became a Markdown thematic break")
    excludes(text, "\n# injected heading\n", "Literal text became a Markdown heading")
    excludes(text, "\n===\n", "Literal text became a Markdown setext heading")
end)

test("paragraph breaks do not turn into unavailable-data warnings", function()
    local section = R.section("paragraphs", "Paragraphs")
    R.text(section, "First paragraph.\n\nSecond paragraph.")
    local text = render(section)
    includes(text, "First paragraph.\n\nSecond paragraph.")
    excludes(text, "Unavailable (not reported)", "A blank paragraph line is not missing API data")
end)

test("report tables safely render restricted cells and preserve status", function()
    local section = R.section("table", "Table")
    section.count = 1
    R.note(section, "Some fields are restricted.", "partial")
    R.table(section, { "Item", "Details" }, { { "A|B", secret } })
    local text = render(section)
    includes(text, "| Table | partial | 1 |")
    includes(text, "A\\|B")
    includes(text, "Unavailable (restricted by client)")
    includes(text, "<!-- End of Forever Riposte snapshot -->")
end)

test("combat checks stay closed when the second query is restricted or fails", function()
    InCombatLockdown = function() return false end
    UnitAffectingCombat = function() return secret end
    equal(U.inCombat(), true, "A restricted combat query must not permit collection")
    UnitAffectingCombat = function() error("combat query failed") end
    equal(U.inCombat(), true, "A failed combat query must not permit collection")
end)

test("combat checks allow known idle state and block known combat", function()
    InCombatLockdown = function() return false end
    UnitAffectingCombat = function() return false end
    equal(U.inCombat(), false)
    UnitAffectingCombat = function() return true end
    equal(U.inCombat(), true)
    InCombatLockdown = function() return true end
    UnitAffectingCombat = function() return false end
    equal(U.inCombat(), true)
end)

assert(#failures == 0, "Utility/report checks failed:\n" .. table.concat(failures, "\n"))
return passed
