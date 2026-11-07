-- Run from the addon directory with Lua 5.1: lua tests/quest_rewards.lua
local file = assert(io.open("AutoTurnIn.lua", "r"))
local source = file:read("*a")
file:close()
local first = assert(source:find("function AutoTurnIn:QUEST_COMPLETE()", 1, true))
local following = assert(source:find("function AutoTurnIn:IsIgnoredNPC()", first, true))
local db, state = {}, {}
local L = setmetatable({}, {__index = function(_, key) return key end})
AutoTurnIn = {}
function AutoTurnIn:AllowedToHandle() return true end
function AutoTurnIn:isAppropriateQuest() return true end
function AutoTurnIn:Print(message) state.message = message end
function AutoTurnIn:TurnInQuest(index) state.reward = index end
function AutoTurnIn:LootMostExpensive() state.greed = true end
function GetNumQuestChoices() return state.count end
function GetQuestItemLink(_, index) return state.links[index] end
-- Retail no longer provides the global function.
IsArtifactPowerItem = nil
C_Item = {IsArtifactPowerItem = function(id)
    assert(id:match("^%d+$"), "artifact check must receive an item ID")
    state.powerChecks = state.powerChecks + 1
    return id == state.powerID
end}
C_ItemSocketInfo = {IsArtifactRelicItem = function(id)
    assert(id:match("^%d+$"), "relic check must receive an item ID")
    return id == state.relicID
end}
assert((loadstring or load)("local db, L = ...\n" .. source:sub(first, following - 1),
    "@AutoTurnIn-quest-rewards"))(db, L)

local assertions = 0
local function equal(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
    assertions = assertions + 1
end
local function link(id, prefix)
    return (prefix or "|cnIQ2:") .. "|Hitem:" .. id .. "::::::::90:70::11:1:3524::::::|h[Reward]|h|r"
end
local function reset()
    for key in pairs(state) do state[key] = nil end
    state.links, state.count, state.powerChecks = {link("29946"), link("29947")}, 2, 0
    db.relictoggle, db.artifactpowertoggle, db.lootreward, db.tournament = true, true, 2, 2
end

for _, prefix in ipairs({"|cnIQ2:", "|cff1eff00"}) do
    reset()
    state.links[1] = link("29946", prefix)
    AutoTurnIn:QUEST_COMPLETE()
    equal(state.greed, true, "ordinary rewards with both link formats")
    equal(state.powerChecks, 2, "check every reward using retail API")
end
reset()
db.lootreward = 1 -- The exact settings from the BugSack report.
AutoTurnIn:QUEST_COMPLETE()
equal(state.greed, nil, "manual reward selection preserved")
equal(state.powerChecks, 2, "reported case no longer throws")

for _, kind in ipairs({"powerID", "relicID"}) do
    reset()
    state[kind] = "29947"
    AutoTurnIn:QUEST_COMPLETE()
    equal(state.greed, nil, "protected second reward blocks turn-in: " .. kind)
    equal(type(state.message), "string", "explain blocked reward: " .. kind)
end
reset()
state.powerID, state.relicID = "29947", "29947"
db.relictoggle, db.artifactpowertoggle = false, false
AutoTurnIn:QUEST_COMPLETE()
equal(state.greed, true, "disabled protection permits reward selection")

for _, id in ipairs({"46114", "45724"}) do
    reset()
    state.links[1] = link(id)
    AutoTurnIn:QUEST_COMPLETE()
    equal(state.reward, 2, "tournament reward preference with quality color: " .. id)
    equal(state.greed, nil, "tournament skips ordinary reward selection")
end
for index = 1, 2 do
    for _, invalid in ipairs({false, "invalid link", "|cnIQ2:|Hitem:bad:|h[Invalid]|h|r"}) do
        reset()
        state.links[index] = invalid or nil
        AutoTurnIn:QUEST_COMPLETE()
        equal(state.greed, nil, "unavailable reward stops turn-in")
        equal(type(state.message), "string", "unavailable reward prompts retry")
    end
end
reset()
state.count = 1
AutoTurnIn:QUEST_COMPLETE()
equal(state.reward, 1, "single reward remains automatic")
print("quest_rewards.lua: " .. assertions .. " assertions passed")
