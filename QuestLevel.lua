AutoTurnIn.QuestLevelFormat = "[%d] %s"
AutoTurnIn.WatchFrameLevelFormat = "[%d%s%s]"
AutoTurnIn.QuestTypesIndex = {
	[0] = "",          -- Default
	[1] = "g",         -- Group
	[41] = "+",        -- PvP
	[62] = "r",        -- Raid
	[81] = "d",        -- Dungeon
	[83] = "L",        -- Legendary
	[85] = "h",        -- Heroic
	[98] = "s",        -- Scenario
	[102] = "a",       -- Account
}

local hookedText = setmetatable({}, {__mode = "k"})
local hookedPools = setmetatable({}, {__mode = "k"})
local questLevelEvents
local trackerOverlay
local trackerLabels = {}
local trackerModuleNames = {"QuestObjectiveTracker", "CampaignQuestObjectiveTracker", "WorldQuestObjectiveTracker", "BonusObjectiveTracker"}

local function IsSecret(value)
	return issecretvalue and issecretvalue(value)
end

local function GetQuestLevelInfo(questID)
	if IsSecret(questID) or type(questID) ~= "number" or questID <= 0 then
		return
	end

	local questLogIndex = C_QuestLog.GetLogIndexForQuestID(questID)
	if IsSecret(questLogIndex) then
		return
	end
	local info = questLogIndex and C_QuestLog.GetInfo(questLogIndex)
	-- The quest may have left the log while its row is being recycled.
	if IsSecret(info) or not info or IsSecret(info.isHeader) or info.isHeader then
		return
	end
	local level = C_QuestLog.GetQuestDifficultyLevel(questID)
	if not IsSecret(level) and (type(level) ~= "number" or level <= 0) then
		level = info.level
	end
	if IsSecret(level) or type(level) ~= "number" or level <= 0 then
		return
	end
	return level, info
end

local function FormatQuestTitle(questID, text)
	local profile = AutoTurnIn.db and AutoTurnIn.db.profile
	if not (profile and profile.enabled and profile.questlevel) then
		return text
	end
	local level = GetQuestLevelInfo(questID)
	if not level then
		return text
	end

	-- Respect a level already supplied by another addon, but allow [DNT], etc.
	if text:find("^%s*%[%d+[^%]]*%]") then
		return text
	end
	return AutoTurnIn.QuestLevelFormat:format(level, text)
end

local function HookTitleText(fontString, getQuestID)
	if not fontString or hookedText[fontString] then
		return
	end
	hookedText[fontString] = true
	local updating, previousQuestID, previousText, previousResult
	hooksecurefunc(fontString, "SetText", function(_, text)
		if updating or IsSecret(text) or type(text) ~= "string" or text == "" then
			return
		end
		local questID = getQuestID()
		if IsSecret(questID) then
			return
		end
		local originalText = text
		if questID == previousQuestID and text == previousResult then
			originalText = previousText
		end
		local result = FormatQuestTitle(questID, originalText)
		previousQuestID, previousText, previousResult = questID, originalText, result
		if result ~= text then
			updating = true
			fontString:SetText(result)
			updating = false
		end
	end)
end

local function GetQuestTitlePool()
	local questsFrame = QuestMapFrame and QuestMapFrame.QuestsFrame
	local scrollFrame = QuestScrollFrame or (questsFrame and questsFrame.ScrollFrame)
	return (scrollFrame and scrollFrame.titleFramePool) or (questsFrame and questsFrame.titleFramePool)
end

function AutoTurnIn:ShowQuestLevelInLog()
	local pool = GetQuestTitlePool()
	if not pool then
		return
	end
	for button in pool:EnumerateActive() do
		HookTitleText(button.Text, function()
			return button.questID
		end)
	end
end

local function GetTrackerLabel(questID)
	local level, info = GetQuestLevelInfo(questID)
	if not level then
		return
	end
	local tagInfo = C_QuestLog.GetQuestTagInfo(questID)
	local tag = ""
	if not IsSecret(tagInfo) and tagInfo and not IsSecret(tagInfo.tagID) then
		tag = AutoTurnIn.QuestTypesIndex[tagInfo.tagID] or ""
	end
	local frequency = info.frequency
	local recurring = not IsSecret(frequency) and (frequency == Enum.QuestFrequency.Daily or frequency == Enum.QuestFrequency.Weekly)
	return AutoTurnIn.WatchFrameLevelFormat:format(level, tag, recurring and "*" or "")
end

local function IsReadableNumber(value)
	return not IsSecret(value) and type(value) == "number"
end

local function IsVisible(region)
	local visible = region:IsVisible()
	return not IsSecret(visible) and visible
end

local function UpdateTrackerLabel(block, count, overlayScale)
	local header = block.HeaderText
	if not header or not IsVisible(block) or not IsVisible(header) then
		return count
	end
	local text = GetTrackerLabel(block.id)
	if not text then
		return count
	end
	local left, top, scale = header:GetLeft(), header:GetTop(), header:GetEffectiveScale()
	if not IsReadableNumber(left) or not IsReadableNumber(top) or not IsReadableNumber(scale) or scale <= 0 then
		return count
	end
	local ratio = scale / overlayScale
	-- Leave space for Blizzard's quest-number icons. Coordinates are copied,
	-- so no anchor dependency leads back to the tracker.
	local x, y = (left - 28) * ratio, top * ratio
	count = count + 1
	local label = trackerLabels[count]
	if not label then
		label = trackerOverlay:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		label:SetJustifyH("RIGHT")
		trackerLabels[count] = label
	end
	if label.levelText ~= text then
		label:SetText(text)
		label.levelText = text
	end
	if label.scaleRatio ~= ratio then
		label:SetFont(STANDARD_TEXT_FONT, 12 * ratio, "OUTLINE")
		label.scaleRatio = ratio
	end
	if label.x ~= x or label.y ~= y then
		label:ClearAllPoints()
		label:SetPoint("TOPRIGHT", trackerOverlay, "BOTTOMLEFT", x, y)
		label.x, label.y = x, y
	end
	label:Show()
	return count
end

function AutoTurnIn:UpdateQuestLevelOverlay()
	if not trackerOverlay then
		return
	end
	local count = 0
	local profile = self.db and self.db.profile
	local overlayScale = trackerOverlay:GetEffectiveScale()
	if profile and profile.enabled and profile.watchlevel and IsReadableNumber(overlayScale) and overlayScale > 0 then
		-- Read the active tables directly. Do not call layout methods, attach hooks,
		-- or save addon fields on Blizzard objects, including their FontStrings.
		for _, name in ipairs(trackerModuleNames) do
			local module = _G[name]
			if module and module.usedBlocks and IsVisible(module) then
				for _, blocks in pairs(module.usedBlocks) do
					for _, block in pairs(blocks) do
						count = UpdateTrackerLabel(block, count, overlayScale)
					end
				end
			end
		end
	end
	for i = count + 1, #trackerLabels do
		trackerLabels[i]:Hide()
	end
end

function AutoTurnIn:ShowQuestLevelInWatchFrame()
	if trackerOverlay then
		return
	end
	-- UIParent owns this frame, never a tracker block. All writes stay in our UI.
	trackerOverlay = CreateFrame("Frame", nil, UIParent)
	trackerOverlay:SetAllPoints(UIParent)
	trackerOverlay:EnableMouse(false)
	trackerOverlay:SetFrameStrata("LOW")
	local elapsedSinceUpdate = 0
	trackerOverlay:SetScript("OnUpdate", function(_, elapsed)
		elapsedSinceUpdate = elapsedSinceUpdate + elapsed
		if elapsedSinceUpdate >= 0.1 then
			elapsedSinceUpdate = 0
			AutoTurnIn:UpdateQuestLevelOverlay()
		end
	end)
end

function AutoTurnIn:QuestLevelHooks()
	local pool = GetQuestTitlePool()
	if pool and not hookedPools[pool] then
		hookedPools[pool] = true
		-- Attach to new rows before Blizzard sets their titles and measures them.
		hooksecurefunc(pool, "Acquire", function()
			AutoTurnIn:ShowQuestLevelInLog()
		end)
		self:ShowQuestLevelInLog()
	end
	self:ShowQuestLevelInWatchFrame()

	-- These UI addons can load after AutoTurnIn. Keep this separate from the
	-- automation events, which are unregistered when the addon is disabled.
	if not questLevelEvents then
		questLevelEvents = CreateFrame("Frame")
		questLevelEvents:RegisterEvent("ADDON_LOADED")
		questLevelEvents:SetScript("OnEvent", function()
			AutoTurnIn:QuestLevelHooks()
		end)
	end
end
