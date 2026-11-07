-- Run from the addon directory with Lua 5.1: lua tests/repair.lua
local state, calls, messages, debugMessages
AutoTurnIn = {db = {profile = {debug = true}}}
function AutoTurnIn:Print(...) messages = messages + 1 end
function AutoTurnIn:DebugPrint(message) debugMessages[#debugMessages + 1] = message end
function CreateFrame()
    return setmetatable({}, {__index = function() return function() end end})
end
MerchantFrame = {}
function hooksecurefunc() end
function GetRepairAllCost() return state.cost, state.canRepair end
function CanGuildBankRepair() return state.permission end
function GetGuildBankWithdrawMoney()
    assert(state.permission, 'must not query guild allowance without permission')
    return state.limit or nil
end
function GetGuildBankMoney()
    assert(state.permission, 'must not query guild balance without permission')
    return state.bank or nil
end
function GetMoney() return state.money end
function GetCoinTextureString(amount) return tostring(amount) end
function RepairAllItems(useGuildMoney) calls[#calls + 1] = useGuildMoney end
assert(loadfile('Merchants.lua'))('AutoTurnIn', {})

local assertions = 0
local function equal(actual, expected, label)
    assert(actual == expected, label .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual))
    assertions = assertions + 1
end
local function check(label, overrides, expected)
    state = {cost = 100, canRepair = true, permission = true, limit = 100, bank = 100, money = 100}
    for key, value in pairs(overrides) do state[key] = value end
    calls, messages, debugMessages = {}, 0, {}
    AutoTurnIn:RepairEquipment()
    local count = expected == nil and 0 or 1
    equal(#calls, count, label .. ' repair count')
    equal(calls[1], expected, label .. ' payment source')
    equal(messages, count, label .. ' report count')
    equal(#debugMessages, count, label .. ' debug count')
    if expected ~= nil then
        equal(debugMessages[1], expected and 'Repair used guild funds' or 'Repair used personal funds', label .. ' debug source')
    end
end

check('guild preferred at exact balance and allowance', {}, true)
check('guild repair without personal gold', {money = 0}, true)
check('negative unlimited allowance', {limit = -1}, true)
check('unsigned unlimited allowance', {limit = 2^64}, true)
check('unlimited allowance with empty bank', {limit = -1, bank = 0}, false)
check('unsigned unlimited allowance with empty bank', {limit = 2^64, bank = 0}, false)
check('insufficient bank balance', {bank = 99}, false)
check('empty guild bank', {bank = 0}, false)
check('insufficient allowance', {limit = 99}, false)
check('exhausted allowance', {limit = 0}, false)
check('missing allowance', {limit = false}, false)
check('NaN allowance', {limit = 0/0}, false)
check('missing balance', {bank = false}, false)
check('NaN balance', {bank = 0/0}, false)
check('no guild repair permission or no guild', {permission = false}, false)
check('neither source can afford repairs', {bank = 99, money = 99}, nil)
check('no personal gold and no permission', {permission = false, money = 0}, nil)
check('no damage', {cost = 0}, nil)
check('cannot repair', {canRepair = false}, nil)

AutoTurnIn.db.profile.debug = false
state = {cost = 100, canRepair = true, permission = true, limit = 100, bank = 100, money = 0}
calls, messages, debugMessages = {}, 0, {}
AutoTurnIn:RepairEquipment()
equal(calls[1], true, 'guild selection independent of debug setting')
equal(#debugMessages, 0, 'debug disabled')
print('Repair: ' .. assertions .. ' assertions passed')
