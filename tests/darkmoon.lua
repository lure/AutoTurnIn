-- Run from the addon directory with Lua 5.1: lua tests/darkmoon.lua
-- Execute the actual gossip methods with simulated retail API responses.
local file = assert(io.open("AutoTurnIn.lua", "r"))
local source = file:read("*a")
file:close()
local function section(first, following)
    local start = assert(source:find("function AutoTurnIn:" .. first .. "(", 1, true))
    local finish = assert(source:find("function AutoTurnIn:" .. following .. "(", start, true))
    return source:sub(start, finish - 1)
end

local db, state = {}, {}
local L = { ["Darkmoon Island"] = "Darkmoon Island", quests = {} }
local private = { defaults = { profile = { IGNORED_NPC = {} } } }
local secret = {}
AutoTurnIn = { funcList = { function() return state.paused end } }
function issecretvalue(value) return value == secret end
function UnitGUID() return state.guid end
function GetZoneText() return state.zone end
function GetRealZoneText() return state.zone end
function InCombatLockdown() return state.combat end
function AutoTurnIn:Print() end
function AutoTurnIn:DebugPrint() end
function AutoTurnIn:RegisterEvent() end
function AutoTurnIn:isAppropriateQuest() return true end
function AutoTurnIn:_isAppropriate() return true end
function AutoTurnIn:_isDaily() return true end
function AutoTurnIn:CacheAsDaily() end
function AutoTurnIn:IsIgnoredQuest() return false end
-- Any direct popup click is a regression, regardless of which popup is open.
StaticPopup1Button1 = { Click = function() error("Clicked an unrelated popup") end }
C_GossipInfo = {
    GetOptions = function() return state.options end,
    GetNumActiveQuests = function() return #state.active end,
    GetActiveQuests = function() return state.active end,
    GetNumAvailableQuests = function() return #state.available end,
    GetAvailableQuests = function() return state.available end,
    SelectOption = function(id, text, confirmed)
        state.selections[#state.selections + 1] = { id = id, text = text, confirmed = confirmed }
    end,
    SelectActiveQuest = function(id) state.completed = id end,
    SelectAvailableQuest = function(id) state.accepted = id end,
}

local chunks = {
    "local db, L, ptable = ...\n",
    section("RegisterGossipOptionClicker", "QUEST_LOG_UPDATE"),
    section("AllowedToHandle", "QUEST_GREETING"),
    section("VarArgForActiveQuests", "QUEST_DETAIL"),
    section("HandleGossip", "IsJewelryAndRequired"),
    section("IsIgnoredNPC", "ShowIgnoreButton"),
}
assert((loadstring or load)(table.concat(chunks, "\n"), "@AutoTurnIn-gossip-methods"))(db, L, private)
AutoTurnIn:RegisterGossipOptionClicker()

local assertions = 0
local function equal(actual, expected, label)
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
    assertions = assertions + 1
end
local function scene(npcID, zone)
    for key in pairs(db) do db[key] = nil end
    db.enabled, db.todarkmoon, db.darkmoonteleport, db.darkmoonautostart = true, true, true, true
    db.togglekey, db.IGNORED_NPC, db.trivial = 1, {}, true
    for key in pairs(state) do state[key] = nil end
    state.guid = "Creature-0-1234-974-5678-" .. npcID .. "-0000000001"
    state.zone = zone or "Elwynn Forest"
    state.options = {{ gossipOptionID = 43210, name = "Teleport me!", icon = 132053 }}
    state.active, state.available, state.selections = {}, {}, {}
    AutoTurnIn.allowed = nil
end
local function noSelection(label)
    AutoTurnIn:GOSSIP_SHOW()
    equal(#state.selections, 0, label)
end
local function gameScene()
    scene("54601", "Darkmoon Island")
    state.active = {{ questID = 29463, title = "It's Hammer Time", isComplete = false }}
    -- Current retail options have icon/status/orderIndex, without a type field.
    state.options = {
        { gossipOptionID = 500, name = "How do I play?", icon = 132053, status = 0, orderIndex = 0 },
        { gossipOptionID = 501, name = "Ready! |cFF0008E8(1 Darkmoon Game Token)|r", icon = 132053, status = 0, orderIndex = 1 },
        { gossipOptionID = 502, name = "Goodbye", icon = 132053, status = 0, orderIndex = 2 },
    }
end

for _, id in ipairs({"54334", "55382", "57850"}) do
    scene(id)
    equal(AutoTurnIn:GetNPCGUID(), id, "extract NPC ID instead of instance/zone component")
    AutoTurnIn:GOSSIP_SHOW()
    equal(#state.selections, 1, "teleport selected once for " .. id)
    equal(state.selections[1].id, 43210, "select by gossip option ID")
    equal(state.selections[1].confirmed, true, "teleport confirmation uses API")
    equal(state.selections[1].text, "", "confirmation matches retail dialog API")
end

for _, guid in ipairs({"Player-1234-00000001", "invalid", "prefix-Creature-0-1-2-3-57850-0001", 42, secret}) do
    state.guid = guid
    equal(AutoTurnIn:GetNPCGUID(), nil, "ignore malformed or secret GUID")
end
state.guid = nil
equal(AutoTurnIn:GetNPCGUID(), nil, "no NPC")
scene("57850")
local secretCheck = issecretvalue
issecretvalue = nil
equal(AutoTurnIn:GetNPCGUID(), "57850", "older clients without secret-value API")
issecretvalue = secretCheck

scene("54334")
db.todarkmoon = false
noSelection("island teleport option disabled")
scene("57850")
db.darkmoonteleport = false
noSelection("cannon teleport option disabled")
scene("54334", "Darkmoon Island")
noSelection("already on the island")
scene("54334")
state.available = {{ questID = 7905, title = "The Darkmoon Faire", isTrivial = false }}
noSelection("accept offered quest before teleporting")
equal(state.accepted, 7905, "offered quest still accepted")
scene("54334")
state.available = {{ questID = 7905, title = "The Darkmoon Faire" }}
db.completeonly = true
noSelection("complete-only does not teleport past an unaccepted quest")
equal(state.accepted, nil, "complete-only does not accept quest")

for _, npcID in ipairs({"54334", "57850"}) do
    scene(npcID)
    state.options = {}
    noSelection("empty teleport menu")
    scene(npcID)
    state.options[1].gossipOptionID = nil
    noSelection("teleport option without an ID")
end
scene("99999")
noSelection("unrecognized NPC does not teleport")
scene("54334")
db.enabled = false
noSelection("addon disabled")
scene("57850")
state.paused = true
noSelection("pause modifier held")
scene("57850")
state.combat = true
noSelection("combat blocks gossip automation")
scene("54334")
db.IGNORED_NPC["54334"] = "Ignored mage"
noSelection("NPC ignore rule uses corrected ID")
private.defaults.profile.IGNORED_NPC["57850"] = "Ignored teleportologist"
scene("57850")
noSelection("default NPC ignore rule")
private.defaults.profile.IGNORED_NPC["57850"] = nil

gameScene()
AutoTurnIn:GOSSIP_SHOW()
equal(#state.selections, 1, "game starts with current API option fields")
equal(state.selections[1].id, 501, "select token-cost option, not instructions")
equal(state.selections[1].confirmed, nil, "game does not auto-confirm arbitrary prompts")
gameScene()
state.options[2].name = "Jouer ! |cff0008e8(1 jeton)|r"
AutoTurnIn:GOSSIP_SHOW()
equal(state.selections[1].id, 501, "localized name and lowercase color code")
gameScene()
db.darkmoonautostart = false
noSelection("game auto-start disabled")
gameScene()
state.zone = "Elwynn Forest"
noSelection("game auto-start outside the island")
gameScene()
state.active = {}
noSelection("game requires an active quest")
gameScene()
state.active[1].isComplete = true
noSelection("turn-in takes priority over starting another game")
equal(state.completed, 29463, "completed game quest is selected")
gameScene()
state.options[2].gossipOptionID = nil
noSelection("game option without an ID")
gameScene()
state.options[2].name = nil
noSelection("game option without text")
gameScene()
state.options[2].name = "Ready!"
noSelection("unmarked option is not mistaken for a game")
gameScene()
state.paused = true
noSelection("pause modifier also blocks games")
gameScene()
db.IGNORED_NPC["54601"] = "Ignored game NPC"
noSelection("NPC ignore also blocks games")
print("Darkmoon: " .. assertions .. " assertions passed")
