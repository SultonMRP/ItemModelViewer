--[[
  Model Viewer — WotLK 3.3.5a
  Search client .m2 assets (WeakAuras Model Paths catalog) and preview them.
  /imv  /modelviewer
]]

local VISIBLE_ROWS = 16
local ROW_H = 22
local MAX_HITS = 250

local catalog = nil
local allHits = {}
local hits = {}
local showIdOnly = false
local selected

local f
local searchBox
local scroll
local rows = {}
local model
local pathFs
local fileFs
local statusFs
local morphIdBox
local scaleSlider
local sliderPct = 100
local fitScale = 1
local pendingFit = 0
local ignoreSlider

local function Clamp(n, lo, hi)
	if n < lo then
		return lo
	end
	if n > hi then
		return hi
	end
	return n
end

local function ApplyScale()
	if not model or not model.SetModelScale then
		return
	end
	model:SetModelScale(fitScale * (sliderPct / 100))
end

local function ApplyLight()
	if not model or not model.SetLight then
		return
	end
	pcall(model.SetLight, model, 1, 0, 0, -0.707, -0.707, 0.7, 0.8, 1, 1, 0.8, 1, 1, 0.8, 1, 1, 0.8)
end

local function CenterPreview(rec)
	if not model then
		return
	end
	model:SetPosition(0, 0, 0)
	if model.SetFacing then
		model:SetFacing(0.5)
	end
	if rec and rec.kind == "display" then
		if model.SetCamera then
			model:SetCamera(0)
		end
	end
	ApplyLight()
end

local function SetSliderPct(pct)
	sliderPct = pct
	if scaleSlider then
		ignoreSlider = true
		scaleSlider:SetValue(pct)
		if _G["ItemModelViewerScaleText"] then
			_G["ItemModelViewerScaleText"]:SetText(string.format("Scale %d%%", pct))
		end
		ignoreSlider = nil
	end
end

local function PathHas(path, word)
	return string.find(path, word, 1, true) ~= nil
end

local function PathFitGuess(path, kind)
	if kind == "display" then
		return 1
	end
	path = string.lower(tostring(path or ""))
	if PathHas(path, "character") or PathHas(path, "creature") then
		return 1
	end
	if PathHas(path, "objectcomponents") or PathHas(path, "/item/") or PathHas(path, "\\item\\") then
		return 0.9
	end
	if PathHas(path, "spells") then
		return 0.6
	end
	-- Small props (Bone01, crates, furniture) — never pixel-size them
	if PathHas(path, "furniture") or PathHas(path, "refuse") or PathHas(path, "crate")
		or PathHas(path, "barrel") or PathHas(path, "book") or PathHas(path, "chair")
		or PathHas(path, "table") or PathHas(path, "lamp") or PathHas(path, "candle")
		or PathHas(path, "armor") or PathHas(path, "weapon") or PathHas(path, "helm")
		or PathHas(path, "potion") or PathHas(path, "flower") or PathHas(path, "herb")
		or PathHas(path, "banner") or PathHas(path, "sign") or PathHas(path, "post")
		or PathHas(path, "skull") or PathHas(path, "coin") or PathHas(path, "key") then
		return 1.15
	end
	-- Huge world pieces
	if PathHas(path, "building") or PathHas(path, "tower") or PathHas(path, "keep")
		or PathHas(path, "bridge") or PathHas(path, "ship") or PathHas(path, "gate")
		or PathHas(path, "mountain") or PathHas(path, "cliff") or PathHas(path, "cave")
		or PathHas(path, "zeppelin") or PathHas(path, "elevator") or PathHas(path, "fortress")
		or PathHas(path, "cathedral") or PathHas(path, "house") or PathHas(path, "inn") then
		return 0.02
	end
	if PathHas(path, "spike") or PathHas(path, "wall") or PathHas(path, "tree")
		or PathHas(path, "trunk") or PathHas(path, "rock") or PathHas(path, "statue") then
		return 0.05
	end
	if PathHas(path, "world") or PathHas(path, "environment") or PathHas(path, "doodad") then
		return 0.35
	end
	return 0.8
end

local function NumberList(...)
	local t = { ... }
	local i, v, n
	n = 0
	for i = 1, #t do
		v = t[i]
		if type(v) == "number" then
			n = n + 1
			t[n] = v
		end
	end
	return t, n
end

local function ExtentFromNumbers(nums, n)
	if n < 1 then
		return nil
	end
	if n >= 6 then
		local dx = math.abs(nums[4] - nums[1])
		local dy = math.abs(nums[5] - nums[2])
		local dz = math.abs(nums[6] - nums[3])
		return math.max(dx, dy, dz)
	end
	local i, m
	m = 0
	for i = 1, n do
		local a = math.abs(nums[i])
		if a > m then
			m = a
		end
	end
	if m > 0 then
		return m * 2
	end
end

local function BoundsFit(m)
	if not m then
		return nil
	end
	local names = { "GetBoundingBox", "GetBounds", "GetModelBoundingBox", "GetWorldBounds" }
	local i
	for i = 1, #names do
		local fn = m[names[i]]
		if type(fn) == "function" then
			local ok, a, b, c, d, e, f = pcall(fn, m)
			if ok then
				local nums, n = NumberList(a, b, c, d, e, f)
				local extent = ExtentFromNumbers(nums, n)
				if extent and extent > 0.001 then
					return Clamp(1.8 / extent, 0.002, 3)
				end
			end
		end
	end
	if type(m.GetWorldScale) == "function" then
		local ok, s = pcall(m.GetWorldScale, m)
		if ok and type(s) == "number" and s > 0.001 then
			return Clamp(1.8 / s, 0.002, 3)
		end
	end
	if type(m.GetCameraDistance) == "function" then
		local ok, s = pcall(m.GetCameraDistance, m)
		if ok and type(s) == "number" and s > 0.5 then
			return Clamp(2.2 / s, 0.002, 3)
		end
	end
end

local function FitLoadedModel(rec)
	if not model then
		return
	end
	if model.SetCamDistanceScale then
		pcall(model.SetCamDistanceScale, model, 1)
	end
	local detected = BoundsFit(model)
	if detected then
		fitScale = detected
	else
		fitScale = PathFitGuess(rec and rec.path, rec and rec.kind)
	end
	CenterPreview(rec)
	ApplyScale()
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff[Model Viewer]|r " .. (msg or ""))
end

local function Trim(s)
	if strtrim then
		return strtrim(s or "")
	end
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

local LOOKUP_ROOTS = {
	"world\\",
	"creature\\",
	"item\\",
	"spells\\",
	"cameras\\",
	"character\\",
	"environments\\",
	"doodads\\",
	"interface\\",
}

local pathIndex
local fileIndex

local function NormalizeLookupPath(path)
	if not path or path == "" then
		return nil
	end
	local clean = string.lower(path)
	clean = string.gsub(clean, "/", "\\")
	clean = string.gsub(clean, "\\+", "\\")
	clean = string.gsub(clean, "%.mdx$", ".m2")
	local i, p
	for i = 1, #LOOKUP_ROOTS do
		p = string.find(clean, LOOKUP_ROOTS[i], 1, true)
		if p then
			clean = string.sub(clean, p)
			break
		end
	end
	clean = string.gsub(clean, "^\\+", "")
	return clean
end

local function IndexAdd(p, id)
	if type(p) ~= "string" or type(id) ~= "number" then
		return
	end
	local n = NormalizeLookupPath(p)
	if not n or n == "" then
		return
	end
	pathIndex[n] = id
	local base = string.match(n, "([^\\]+)$")
	if base and not fileIndex[base] then
		fileIndex[base] = id
	end
end

local function EnsureFileIndex()
	if pathIndex and next(pathIndex) then
		return
	end
	pathIndex = {}
	fileIndex = {}
	if type(ModelPathToID) == "table" then
		local p, id
		for p, id in pairs(ModelPathToID) do
			IndexAdd(p, id)
		end
	end
	if type(ModelBySourceAndID) == "table" then
		local _, t, id, p
		for _, t in pairs(ModelBySourceAndID) do
			if type(t) == "table" then
				for id, p in pairs(t) do
					IndexAdd(p, id)
				end
			end
		end
	end
end

local function GetModelIDFromPath(path)
	if not path then
		return nil
	end
	EnsureFileIndex()
	local clean = NormalizeLookupPath(path)
	if not clean then
		return nil
	end
	if pathIndex[clean] then
		return pathIndex[clean]
	end
	local base = string.match(clean, "([^\\]+)$")
	if base and fileIndex[base] then
		return fileIndex[base]
	end
end

local function FindModelPathByID(id)
	id = tonumber(id)
	if not id then
		return nil, nil
	end
	if type(ModelIDToPath) == "table" and ModelIDToPath[id] then
		return ModelIDToPath[id], "ModelIDToPath"
	end
	if type(ModelBySourceAndID) == "table" then
		local sourceName, idTable
		for sourceName, idTable in pairs(ModelBySourceAndID) do
			if type(idTable) == "table" and idTable[id] then
				return idTable[id], sourceName
			end
		end
	end
	return nil, nil
end

local function EnsureModelDB()
	if not IsAddOnLoaded("ModelPathLookup") then
		LoadAddOn("ModelPathLookup")
		pathIndex = nil
		fileIndex = nil
	end
end

local function SendGM(text)
	local eb = ChatFrame1EditBox or ChatFrameEditBox
	if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox then
		eb = DEFAULT_CHAT_FRAME.editBox
	end
	if eb and ChatEdit_SendText then
		local prev = eb:GetText()
		eb:SetText(text)
		ChatEdit_SendText(eb, 0)
		eb:SetText(prev or "")
		if eb.ClearFocus then
			eb:ClearFocus()
		end
		return
	end
	SendChatMessage(text, "SAY")
end

local function CurrentModelId()
	if morphIdBox then
		local n = tonumber(Trim(morphIdBox:GetText()))
		if n then
			return n
		end
	end
	if selected and selected.id then
		return tonumber(selected.id)
	end
end

local function MorphTarget()
	local id = CurrentModelId()
	if not id then
		Print("Set a model id first (search a number, or type it in the Model ID box).")
		return
	end
	if not UnitExists("target") then
		Print("Target the object or unit to morph.")
		return
	end
	SendGM(".morph " .. id)
	Print(".morph " .. id .. " → " .. (UnitName("target") or "target"))
end

local function PrettyName(file)
	local n = tostring(file or "")
	n = string.gsub(n, "%.[mM][dD][xX]$", "")
	n = string.gsub(n, "%.[mM]2$", "")
	n = string.gsub(n, "(%l)(%u)", "%1 %2")
	n = string.gsub(n, "(%a)(%d)", "%1 %2")
	n = string.gsub(n, "_", " ")
	return n
end

local function EnsureCatalog()
	if catalog then
		return catalog
	end
	EnsureModelDB()
	if not IsAddOnLoaded("WeakAuras") then
		LoadAddOn("WeakAuras")
	end
	if not IsAddOnLoaded("WeakAurasOptions") then
		LoadAddOn("WeakAurasOptions")
	end
	if not IsAddOnLoaded("WeakAurasModelPaths") then
		local ok, reason = LoadAddOn("WeakAurasModelPaths")
		if not ok then
			Print("Need WeakAuras Model Paths loaded (" .. tostring(reason) .. "). Enable WeakAuras, WeakAurasOptions, and WeakAurasModelPaths.")
			catalog = {}
			return catalog
		end
	end
	local tree = WeakAuras and WeakAuras.ModelPaths
	if type(tree) ~= "table" then
		Print("Model path list is empty.")
		catalog = {}
		return catalog
	end
	catalog = {}
	local function Walk(nodes, prefix)
		local i, node
		for i = 1, #nodes do
			node = nodes[i]
			local val = node.value or node.text
			if val then
				local path = prefix and (prefix .. "/" .. val) or val
				if node.children then
					Walk(node.children, path)
				else
					catalog[#catalog + 1] = {
						file = node.text or val,
						path = path,
						id = GetModelIDFromPath(path),
						name = PrettyName(node.text or val),
						lower = string.lower((node.text or val) .. " " .. path),
					}
				end
			end
		end
	end
	Walk(tree, nil)
	return catalog
end

local function TrySetModel(path)
	if not path or path == "" then
		return false
	end
	local variants = {
		path,
		string.gsub(path, "/", "\\"),
		string.gsub(path, "\\", "/"),
	}
	local extra = {}
	local i, p
	for i = 1, #variants do
		p = variants[i]
		extra[#extra + 1] = p
		if string.find(string.lower(p), "%.m2$") then
			extra[#extra + 1] = string.gsub(p, "%.[mM]2$", ".mdx")
		elseif string.find(string.lower(p), "%.mdx$") then
			extra[#extra + 1] = string.gsub(p, "%.[mM][dD][xX]$", ".m2")
		end
	end
	for i = 1, #extra do
		p = extra[i]
		model:ClearModel()
		pcall(model.SetModel, model, p)
		local got = model.GetModel and model:GetModel()
		if type(got) == "string" and got ~= "" then
			return true, got
		end
	end
	return false, nil
end

local function RefreshList()
	if not scroll then
		return
	end
	local n = #hits
	FauxScrollFrame_Update(scroll, n, VISIBLE_ROWS, ROW_H)
	local offset = FauxScrollFrame_GetOffset(scroll)
	local i
	for i = 1, VISIBLE_ROWS do
		local row = rows[i]
		local rec = hits[offset + i]
		if rec then
			row.rec = rec
			row.label:SetText(rec.name)
			if rec.id then
				row.sub:SetText(rec.file .. "  [" .. rec.id .. "]")
			else
				row.sub:SetText(rec.file)
			end
			if selected and selected.path == rec.path and selected.id == rec.id then
				row:LockHighlight()
			else
				row:UnlockHighlight()
			end
			row:Show()
		else
			row.rec = nil
			row:Hide()
		end
	end
	if statusFs then
		local extra = ""
		if n >= MAX_HITS then
			extra = " (capped at " .. MAX_HITS .. ")"
		end
		if showIdOnly then
			statusFs:SetText(n .. " with Model ID" .. extra)
		else
			statusFs:SetText(n .. " model" .. (n == 1 and "" or "s") .. extra)
		end
	end
end

local function ApplyFilter()
	wipe(hits)
	local i
	for i = 1, #allHits do
		local rec = allHits[i]
		if (not showIdOnly) or rec.id then
			hits[#hits + 1] = rec
		end
	end
	RefreshList()
end

local function ShowModel(rec)
	selected = rec
	if not rec then
		pathFs:SetText("Model: —")
		fileFs:SetText("File: —")
		RefreshList()
		return
	end
	model:ClearModel()
	model:SetPosition(0, 0, 0)
	model:SetFacing(0.5)
	local ok, got
	if rec.kind == "display" and rec.id and model.SetDisplayInfo then
		pcall(model.SetDisplayInfo, model, rec.id)
		got = model.GetModel and model:GetModel()
		ok = type(got) == "string" and got ~= ""
		if not ok and model.SetCreature then
			pcall(model.SetCreature, model, rec.id)
			got = model.GetModel and model:GetModel()
			ok = type(got) == "string" and got ~= ""
		end
	else
		ok, got = TrySetModel(rec.path)
	end
	CenterPreview(rec)
	fitScale = PathFitGuess(rec.path, rec.kind)
	SetSliderPct(100)
	ApplyScale()
	pendingFit = 12
	rec.id = GetModelIDFromPath(got) or GetModelIDFromPath(rec.path) or GetModelIDFromPath(rec.file) or rec.id
	local modelLabel = got or rec.path or rec.file or rec.name
	pathFs:SetText("Model: " .. tostring(modelLabel or "—"))
	if morphIdBox then
		if rec.id then
			morphIdBox:SetText(tostring(rec.id))
		else
			morphIdBox:SetText("")
		end
	end
	if rec.id then
		fileFs:SetText("ID: " .. rec.id .. "    File: " .. tostring(rec.file or rec.path or ""))
	elseif rec.file then
		fileFs:SetText("File: " .. rec.file .. (rec.path and rec.path ~= rec.file and ("    Path: " .. rec.path) or ""))
	else
		fileFs:SetText("File: —")
	end
	if rec.kind == "display" and not ok then
		fileFs:SetText("ID: " .. tostring(rec.id) .. "    (preview may need a creature display id)")
	end
	RefreshList()
end

local function RunSearch(query)
	query = Trim(query)
	wipe(allHits)
	wipe(hits)
	selected = nil
	if query == "" then
		statusFs:SetText("Type a name, e.g. bone")
		ApplyFilter()
		ShowModel(nil)
		return
	end
	local list = EnsureCatalog()
	EnsureModelDB()
	EnsureFileIndex()
	local needle = string.lower(query)
	local asId = tonumber(query)
	if asId then
		local foundPath, source = FindModelPathByID(asId)
		if foundPath then
			allHits[#allHits + 1] = {
				id = asId,
				name = PrettyName(foundPath) .. "  [" .. asId .. "]",
				file = foundPath,
				path = foundPath,
				source = source,
				lower = string.lower(foundPath),
			}
		else
			allHits[#allHits + 1] = {
				kind = "display",
				id = asId,
				name = "Model ID " .. asId,
				file = "display " .. asId,
				path = tostring(asId),
				lower = tostring(asId),
			}
		end
	end
	local i
	local withId = 0
	for i = 1, #list do
		local rec = list[i]
		if string.find(rec.lower, needle, 1, true) then
			if not rec.id then
				rec.id = GetModelIDFromPath(rec.path) or GetModelIDFromPath(rec.file)
			end
			allHits[#allHits + 1] = rec
			if rec.id then
				withId = withId + 1
			end
			if showIdOnly then
				if withId >= MAX_HITS then
					break
				end
			elseif #allHits >= MAX_HITS then
				break
			end
		end
	end
	table.sort(allHits, function(a, b)
		return a.name < b.name
	end)
	ApplyFilter()
	if #hits == 1 then
		ShowModel(hits[1])
	else
		ShowModel(nil)
	end
end

local function CreateRows()
	local i
	for i = 1, VISIBLE_ROWS do
		local row = CreateFrame("Button", nil, f)
		row:SetHeight(ROW_H)
		row:SetPoint("LEFT", scroll, "LEFT", 0, 0)
		row:SetPoint("RIGHT", scroll, "RIGHT", -22, 0)
		if i == 1 then
			row:SetPoint("TOP", scroll, "TOP", 0, 0)
		else
			row:SetPoint("TOP", rows[i - 1], "BOTTOM", 0, 0)
		end
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		row:GetHighlightTexture():SetBlendMode("ADD")
		local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetPoint("TOPLEFT", 6, -2)
		label:SetPoint("RIGHT", -4, 0)
		label:SetJustifyH("LEFT")
		row.label = label
		local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		sub:SetPoint("BOTTOMLEFT", 6, 1)
		sub:SetPoint("RIGHT", -4, 0)
		sub:SetJustifyH("LEFT")
		row.sub = sub
		row:SetScript("OnClick", function(self)
			if self.rec then
				ShowModel(self.rec)
			end
		end)
		row:SetScript("OnEnter", function(self)
			if not self.rec then
				return
			end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(self.rec.name, 1, 1, 1)
			GameTooltip:AddLine(self.rec.path, 0.6, 0.8, 1, true)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
		rows[i] = row
	end
end

local function CreateUI()
	f = CreateFrame("Frame", "ItemModelViewerFrame", UIParent)
	f:SetWidth(780)
	f:SetHeight(520)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true,
		tileSize = 32,
		edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	tinsert(UISpecialFrames, "ItemModelViewerFrame")

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -18)
	title:SetText("3D Model Viewer")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	searchBox = CreateFrame("EditBox", "ItemModelViewerSearch", f, "InputBoxTemplate")
	searchBox:SetWidth(280)
	searchBox:SetHeight(20)
	searchBox:SetPoint("TOPLEFT", 24, -48)
	searchBox:SetAutoFocus(false)
	searchBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	searchBox:SetScript("OnEnterPressed", function(self)
		RunSearch(self:GetText())
	end)

	local searchBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	searchBtn:SetWidth(80)
	searchBtn:SetHeight(22)
	searchBtn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)
	searchBtn:SetText("Search")
	searchBtn:SetScript("OnClick", function()
		RunSearch(searchBox:GetText())
	end)

	local idLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	idLabel:SetPoint("LEFT", searchBtn, "RIGHT", 12, 0)
	idLabel:SetText("Model ID")

	morphIdBox = CreateFrame("EditBox", "ItemModelViewerMorphId", f, "InputBoxTemplate")
	morphIdBox:SetWidth(70)
	morphIdBox:SetHeight(20)
	morphIdBox:SetPoint("LEFT", idLabel, "RIGHT", 8, 0)
	morphIdBox:SetAutoFocus(false)
	morphIdBox:SetMaxLetters(10)
	morphIdBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	morphIdBox:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		local n = tonumber(Trim(self:GetText()))
		if n then
			RunSearch(tostring(n))
		end
	end)

	local morphBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	morphBtn:SetWidth(90)
	morphBtn:SetHeight(22)
	morphBtn:SetPoint("LEFT", morphIdBox, "RIGHT", 8, 0)
	morphBtn:SetText(".morph")
	morphBtn:SetScript("OnClick", MorphTarget)
	morphBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(".morph <model id>", 1, 1, 1)
		GameTooltip:AddLine("Sends the GM command at your target.", 0.7, 0.7, 0.7, true)
		local id = CurrentModelId()
		if id then
			GameTooltip:AddLine("Will send: .morph " .. id, 0.4, 1, 0.4)
		end
		GameTooltip:Show()
	end)
	morphBtn:SetScript("OnLeave", GameTooltip_Hide)

	local idOnlyCb = CreateFrame("CheckButton", "ItemModelViewerIdOnly", f, "UICheckButtonTemplate")
	idOnlyCb:SetWidth(24)
	idOnlyCb:SetHeight(24)
	idOnlyCb:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -8, -2)
	idOnlyCb:SetChecked(false)
	local idOnlyText = _G["ItemModelViewerIdOnlyText"]
	if idOnlyText then
		idOnlyText:SetText("List valid Model ID entries")
		idOnlyText:SetFontObject(GameFontNormalSmall)
	end
	idOnlyCb:SetScript("OnClick", function(self)
		showIdOnly = self:GetChecked() and true or false
		ApplyFilter()
	end)

	statusFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	statusFs:SetPoint("LEFT", idOnlyCb, "RIGHT", 210, 0)
	statusFs:SetText("Type a name, e.g. bone  •  or a model id")

	scroll = CreateFrame("ScrollFrame", "ItemModelViewerScroll", f, "FauxScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 20, -96)
	scroll:SetPoint("BOTTOMLEFT", 20, 70)
	scroll:SetWidth(340)
	scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, RefreshList)
	end)

	local listBg = f:CreateTexture(nil, "BACKGROUND")
	listBg:SetPoint("TOPLEFT", scroll, "TOPLEFT", -2, 2)
	listBg:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 24, -2)
	listBg:SetTexture(0, 0, 0, 0.35)

	CreateRows()

	local modelHost = CreateFrame("Button", nil, f)
	modelHost:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 36, 0)
	modelHost:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 92)
	modelHost:EnableMouse(true)
	modelHost:EnableMouseWheel(true)
	modelHost:RegisterForClicks("LeftButtonDown", "RightButtonDown")

	local modelBg = modelHost:CreateTexture(nil, "BACKGROUND")
	modelBg:SetAllPoints()
	modelBg:SetTexture(0.08, 0.08, 0.1, 0.9)

	model = CreateFrame("PlayerModel", "ItemModelViewerModel", modelHost)
	model:SetAllPoints(modelHost)

	modelHost:SetScript("OnMouseDown", function(self, btn)
		if btn ~= "LeftButton" and btn ~= "RightButton" then
			return
		end
		self.drag = btn
		self.cx, self.cy = GetCursorPosition()
	end)
	modelHost:SetScript("OnMouseUp", function(self)
		self.drag = nil
	end)
	modelHost:SetScript("OnLeave", function(self)
		if IsMouseButtonDown then
			if not IsMouseButtonDown("LeftButton") and not IsMouseButtonDown("RightButton") then
				self.drag = nil
			end
		end
	end)
	modelHost:SetScript("OnUpdate", function(self)
		if pendingFit and pendingFit > 0 then
			pendingFit = pendingFit - 1
			ApplyScale()
			if pendingFit == 0 then
				FitLoadedModel(selected)
			end
		end
		if not self.drag then
			return
		end
		if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") and not IsMouseButtonDown("RightButton") then
			self.drag = nil
			return
		end
		local x, y = GetCursorPosition()
		local dx = (x - (self.cx or x))
		local dy = (y - (self.cy or y))
		self.cx, self.cy = x, y
		if IsShiftKeyDown() then
			-- WeakAuras order: SetPosition(z, x, y) = in/out, left/right, up/down
			local pz, px, py = 0, 0, 0
			if model.GetPosition then
				pz, px, py = model:GetPosition()
			end
			model:SetPosition(pz or 0, (px or 0) + dx * 0.006, (py or 0) + dy * 0.006)
		else
			model:SetFacing(model:GetFacing() + dx * 0.02)
			if model.SetPitch and model.GetPitch then
				model:SetPitch(model:GetPitch() + dy * 0.02)
			end
		end
	end)
	modelHost:SetScript("OnMouseWheel", function(self, delta)
		if scaleSlider then
			local pct = scaleSlider:GetValue() + (delta * 5)
			if pct < 10 then
				pct = 10
			end
			if pct > 1000 then
				pct = 1000
			end
			scaleSlider:SetValue(pct)
			return
		end
		local px, py, pz = 0, 0, 0
		if model.GetPosition then
			px, py, pz = model:GetPosition()
		end
		model:SetPosition((px or 0) + delta * 0.4, py, pz)
	end)

	scaleSlider = CreateFrame("Slider", "ItemModelViewerScale", f, "OptionsSliderTemplate")
	scaleSlider:SetWidth(220)
	scaleSlider:SetHeight(16)
	scaleSlider:SetPoint("TOPLEFT", modelHost, "BOTTOMLEFT", 0, -6)
	scaleSlider:SetMinMaxValues(10, 1000)
	scaleSlider:SetValueStep(1)
	scaleSlider:SetValue(100)
	_G["ItemModelViewerScaleLow"]:SetText("10%")
	_G["ItemModelViewerScaleHigh"]:SetText("1000%")
	_G["ItemModelViewerScaleText"]:SetText("Scale 100%")
	scaleSlider:SetScript("OnValueChanged", function(self)
		if ignoreSlider then
			return
		end
		sliderPct = self:GetValue()
		_G["ItemModelViewerScaleText"]:SetText(string.format("Scale %d%%", sliderPct))
		ApplyScale()
	end)

	pathFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pathFs:SetPoint("BOTTOMLEFT", 24, 40)
	pathFs:SetPoint("RIGHT", -24, 0)
	pathFs:SetJustifyH("LEFT")
	pathFs:SetText("Model: —")

	fileFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fileFs:SetPoint("BOTTOMLEFT", 24, 24)
	fileFs:SetPoint("RIGHT", -24, 0)
	fileFs:SetJustifyH("LEFT")
	fileFs:SetText("File: —")

	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("BOTTOM", 0, 10)
	hint:SetText("100% auto-fit  •  10–1000%  •  Drag rotate  •  Shift-drag move")

	f:Hide()
end

SLASH_ITEMMODELVIEWER1 = "/imv"
SLASH_ITEMMODELVIEWER2 = "/modelviewer"
SLASH_ITEMMODELVIEWER3 = "/itemmodel"
SlashCmdList["ITEMMODELVIEWER"] = function(msg)
	if not f then
		CreateUI()
	end
	EnsureCatalog()
	msg = Trim(msg)
	f:Show()
	if msg ~= "" then
		searchBox:SetText(msg)
		RunSearch(msg)
	else
		searchBox:SetFocus()
	end
end
