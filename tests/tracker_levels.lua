-- Run from the addon directory with Lua 5.1: lua tests/tracker_levels.lua
-- Blizzard objects reject ALL writes, hooks, layout calls, and title reads.
-- Only addon-owned labels may be changed, including during simulated combat.
local frames, fonts = {}, {}
local combat, uiScale = false, 1
local secret = setmetatable({}, {
    __lt = function() error("compared a secret") end,
    __le = function() error("compared a secret") end,
    __concat = function() error("formatted a secret") end,
})
function issecretvalue(value) return rawequal(value, secret) end
function InCombatLockdown() return combat end
local function forbidden() error("accessed or modified Blizzard tracker state") end
function hooksecurefunc() forbidden() end
C_UnitAuras = {GetAuraDataByIndex = forbidden}
STANDARD_TEXT_FONT = "font.ttf"
UIParent = {}
local function readonly(data)
    return setmetatable({}, {__index = data, __newindex = forbidden})
end
function CreateFrame(_, _, parent)
    local frame = {parent = parent, scripts = {}, events = {}}
    function frame:SetAllPoints(target) self.anchor = target end
    function frame:SetFrameStrata(value) self.strata = value end
    function frame:EnableMouse(value) self.mouseEnabled = value end
    function frame:GetEffectiveScale() return uiScale end
    function frame:SetScript(name, callback) self.scripts[name] = callback end
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:CreateFontString()
        local font = {parent = self, textWrites = 0, pointWrites = 0}
        function font:SetJustifyH(value) self.justify = value end
        function font:SetText(value)
            self.text, self.textWrites = value, self.textWrites + 1
        end
        function font:SetFont(path, size, flags) self.font, self.size, self.flags = path, size, flags end
        function font:ClearAllPoints() self.point = nil end
        function font:SetPoint(...)
            self.point, self.pointWrites = {...}, self.pointWrites + 1
        end
        function font:Show() self.shown = true end
        function font:Hide() self.shown = false end
        fonts[#fonts + 1] = font
        return font
    end
    frames[#frames + 1] = frame
    return frame
end
local function block(questID)
    local state = {id = questID, visible = true, headerVisible = true, left = 400, top = 700, scale = 1}
    state.HeaderText = readonly({
        IsVisible = function() return state.headerVisible end,
        GetLeft = function() return state.left end,
        GetTop = function() return state.top end,
        GetEffectiveScale = function() return state.scale end,
        GetText = forbidden, SetText = forbidden, SetPoint = forbidden,
    })
    state.IsVisible = function() return state.visible end
    state.SetHeader, state.SetHeight = forbidden, forbidden
    return readonly(state), state
end
local function module(blocks)
    local state = {visible = true, usedBlocks = {QuestBlock = blocks}}
    state.IsVisible = function() return state.visible end
    state.GetBlock, state.GetExistingBlock, state.EnumerateActiveBlocks = forbidden, forbidden, forbidden
    state.Update, state.LayoutContents = forbidden, forbidden
    return readonly(state), state
end
local info = {
    [101] = {level = 10, frequency = 0},
    [102] = {level = 20, frequency = 2},
    [103] = {level = 30, frequency = 1},
}
local levels = {[101] = 80, [102] = 81, [103] = 0}
local tags = {[102] = {tagID = 81}}
Enum = {QuestFrequency = {Daily = 1, Weekly = 2}}
C_QuestLog = {
    GetLogIndexForQuestID = function(id)
        assert(not issecretvalue(id), "queried a secret quest ID")
        return info[id] and id
    end,
    GetInfo = function(index) return info[index] end,
    GetQuestDifficultyLevel = function(id) return levels[id] end,
    GetQuestTagInfo = function(id) return tags[id] end,
}
local profile = {enabled = true, questlevel = false, watchlevel = false}
AutoTurnIn = {db = {profile = profile}}
dofile("QuestLevel.lua")
local assertions = 0
local function equal(actual, expected, message)
    assert(actual == expected, message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
    assertions = assertions + 1
end
local function visibleCount()
    local count = 0
    for _, font in ipairs(fonts) do if font.shown then count = count + 1 end end
    return count
end
AutoTurnIn:QuestLevelHooks()
local overlay = frames[1]
local function tick(elapsed) overlay.scripts.OnUpdate(overlay, elapsed or 0.1) end
tick()
equal(#fonts, 0, "disabled option creates no labels")
equal(overlay.parent, UIParent, "overlay is independent of tracker")
equal(overlay.anchor, UIParent, "overlay anchors only to UIParent")
equal(overlay.mouseEnabled, false, "overlay cannot intercept quest clicks")
AutoTurnIn:QuestLevelHooks()
equal(#frames, 2, "one overlay and one addon listener")

profile.watchlevel = true
tick()
equal(#fonts, 0, "missing load-on-demand tracker is safe")
local quest, questState = block(101)
local questBlocks = {first = quest}
local moduleState
QuestObjectiveTracker, moduleState = module(questBlocks)
tick(0.05)
equal(#fonts, 0, "refresh is throttled")
tick(0.05)
equal(fonts[1].text, "[80]", "difficulty level appears without reading title")
equal(fonts[1].shown, true, "label appears")
equal(fonts[1].point[2], overlay, "label has no anchor dependency on Blizzard")
equal(fonts[1].point[4], 372, "badge leaves room for quest number icon")
equal(fonts[1].point[5], 700, "badge aligns with top of title")
local textWrites, pointWrites = fonts[1].textWrites, fonts[1].pointWrites
tick()
equal(fonts[1].textWrites, textWrites, "unchanged text is not rewritten")
equal(fonts[1].pointWrites, pointWrites, "unchanged position is not reset")

-- Recycled blocks, Edit Mode movement, and tracker/UI scale changes.
questState.id, questState.left, questState.top = 102, 600, 500
questState.scale, uiScale = 1.2, 0.8
tick()
equal(fonts[1].text, "[81d*]", "recycled block uses new quest and weekly dungeon tag")
equal(math.floor(fonts[1].point[4] + 0.5), 858, "horizontal position accounts for effective scale")
equal(math.floor(fonts[1].point[5] + 0.5), 750, "vertical position accounts for effective scale")
equal(math.floor(fonts[1].size + 0.5), 18, "badge font follows tracker scale")
equal(#fonts, 1, "recycled block reuses addon label")
questState.id = 103
tick()
equal(fonts[1].text, "[30*]", "daily tag and fallback level")

combat = true
questState.id = 101
tick()
equal(fonts[1].text, "[80]", "readable quest still displays in combat")
equal(fonts[1].shown, true, "addon label can show during combat")
for _, key in ipairs({"id", "left", "top", "scale", "visible", "headerVisible"}) do
    local saved = questState[key]
    questState[key] = secret
    tick()
    equal(visibleCount(), 0, "secret " .. key .. " hides stale label")
    questState[key] = saved
    tick()
    equal(visibleCount(), 1, "label returns when " .. key .. " is readable")
end
levels[101] = secret
tick()
equal(visibleCount(), 0, "secret difficulty level hides badge")
levels[101] = 80
tick()
equal(visibleCount(), 1, "badge returns after secret difficulty clears")
combat = false

for _, key in ipairs({"visible", "headerVisible"}) do
    questState[key] = false
    tick()
    equal(visibleCount(), 0, "hidden " .. key .. " hides badge")
    questState[key] = true
end
moduleState.visible = false
tick()
equal(visibleCount(), 0, "collapsed module hides badges")
moduleState.visible = true
questBlocks.first = nil
tick()
equal(visibleCount(), 0, "released block hides stale badge")
questBlocks.first = quest
questState.id = 999
tick()
equal(visibleCount(), 0, "quest removed from log hides badge")
questState.id = 101

-- Only quest modules qualify, even when achievement/scenario IDs match quests.
AchievementObjectiveTracker = module({(block(101))})
ScenarioObjectiveTracker = module({(block(101))})
CampaignQuestObjectiveTracker = module({(block(102))})
WorldQuestObjectiveTracker = module({(block(101))})
BonusObjectiveTracker = module({(block(103))})
tick()
equal(visibleCount(), 4, "all four quest modules get badges; other modules do not")
equal(#fonts, 4, "pool grows only to visible quest count")
for _, font in ipairs(fonts) do
    equal(font.parent, overlay, "every font belongs to addon overlay")
end
profile.watchlevel = false
tick()
equal(visibleCount(), 0, "turning option off hides all badges")
profile.watchlevel = true
tick()
equal(visibleCount(), 4, "turning option on restores badges without reload")
profile.enabled = false
tick()
equal(visibleCount(), 0, "disabling addon hides badges")
AutoTurnIn.db.profile = {enabled = true, watchlevel = true}
tick()
equal(visibleCount(), 4, "profile changes are picked up")
equal(#fonts, 4, "toggling and profile changes reuse labels")
print("TrackerLevels: " .. assertions .. " assertions passed")
