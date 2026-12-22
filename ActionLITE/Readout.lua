local ADDON, AL = ...

-- Fenetre "readout" (/al readout) : affiche a la joueuse les valeurs que l'addon
-- ne peut pas lire (vie, puissance, vie de la cible et du groupe, barre Roll the
-- Bones sur retail). Le client laisse passer une valeur secrete vers un widget
-- (texte, barre, couleur) sans que Lua ne la lise jamais : on s'en sert pour
-- l'afficher, pas pour decider. Chaque ecriture est protegee par pcall ; un refus
-- du client est note dans le journal (/al log).

local R = {}
AL.Readout = R

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ROW_H, WIDTH, PAD = 16, 210, 6
local MAX_PARTY = 4

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Readable(v) return v ~= nil and not Secret(v) end

local function Store()
	local db = ActionLiteDB
	if type(db) ~= "table" then return nil, nil end
	db.profiles = db.profiles or {}
	db.profiles.__ACTIONLITE_UI = db.profiles.__ACTIONLITE_UI or {}
	return db, db.profiles.__ACTIONLITE_UI
end
-- ecrit deux fois (cle propre + miroir des profils), voir WOW_FOREVER.md 3.7
local function Save(key, value)
	local db, ui = Store()
	if db then db["readout_" .. key] = value end
	if ui then ui["readout_" .. key] = value end
end
local function Load(key)
	local db, ui = Store()
	local v = db and db["readout_" .. key]
	if v == nil and ui then v = ui["readout_" .. key] end
	return v
end

-- ------------------------------------------------------------------ sources
local scale100 = function() return CurveConstants and CurveConstants.ScaleTo100 end

local function HealthPct(unit)
	if type(UnitHealthPercent) ~= "function" then return nil end
	local ok, v = pcall(UnitHealthPercent, unit, true, scale100())
	if ok then return v end
end

local gradient
local function HealthGradient()
	if gradient ~= nil then return gradient or nil end
	gradient = false
	if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
		local ok, c = pcall(C_CurveUtil.CreateColorCurve)
		if ok and c then
			pcall(c.SetType, c, Enum and Enum.LuaCurveType and Enum.LuaCurveType.Linear or 0)
			pcall(c.AddPoint, c, 0, CreateColor(0.9, 0.15, 0.15, 1))
			pcall(c.AddPoint, c, 0.5, CreateColor(0.95, 0.8, 0.1, 1))
			pcall(c.AddPoint, c, 1, CreateColor(0.2, 0.85, 0.3, 1))
			gradient = c
		end
	end
	return gradient or nil
end

local function HealthColor(unit)
	local curve = HealthGradient()
	if not curve or type(UnitHealthPercent) ~= "function" then return nil end
	local ok, c = pcall(UnitHealthPercent, unit, true, curve)
	if ok then return c end
end

local POWER_COLORS = {
	[0] = { 0.25, 0.5, 1 }, [1] = { 0.9, 0.2, 0.2 }, [2] = { 1, 0.5, 0.25 }, [3] = { 1, 0.9, 0.2 },
	[6] = { 0, 0.8, 1 }, [17] = { 0.8, 0.3, 1 },
}

-- ------------------------------------------------------------------ ecritures
-- chaque fonction renvoie true si le client a accepte la valeur
local function ShowPercent(fs, v)
	if v == nil then fs:SetText("-") return true end
	if pcall(fs.SetFormattedText, fs, "%.0f%%", v) then return true end
	if pcall(fs.SetText, fs, v) then return true end
	fs:SetText("?")
	return false
end
local function ShowNumber(fs, v, mx)
	if v == nil then fs:SetText("-") return true end
	if Readable(mx) and pcall(fs.SetFormattedText, fs, "%d / %d", v, mx) then return true end
	if pcall(fs.SetFormattedText, fs, "%d", v) then return true end
	if pcall(fs.SetText, fs, v) then return true end
	fs:SetText("?")
	return false
end
local function ShowBar(bar, v, mx)
	if v == nil then pcall(bar.SetValue, bar, 0) return true end
	pcall(bar.SetMinMaxValues, bar, 0, Readable(mx) and mx or 100)
	return pcall(bar.SetValue, bar, v)
end
local function Tint(bar, color, fallback)
	if color then
		local ok = pcall(function()
			local r, g, b = color:GetRGBA()
			bar:SetStatusBarColor(r, g, b, 1)
		end)
		if ok then return true end
	end
	if fallback then bar:SetStatusBarColor(fallback[1], fallback[2], fallback[3], 1) end
	return false
end

-- ------------------------------------------------------------------ fenetre
local frame, rows
local results = {} -- [label] = "ok" / "refused"
local logged = {}

local function Note(key, ok)
	local v = ok and "ok" or "refused"
	if results[key] ~= v then
		results[key] = v
		if not ok and not logged[key] and AL.Log then
			logged[key] = true
			AL.Log("ui", "warn", "readout: client refused " .. key)
		end
	end
end

local function NewRow(parent, index, label)
	local row = {}
	local y = -PAD - 14 - (index - 1) * (ROW_H + 2)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 70, y)
	bar:SetSize(WIDTH - 70 - PAD, ROW_H)
	bar:SetStatusBarTexture(WHITE)
	bar:SetMinMaxValues(0, 100)
	bar:SetValue(0)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetTexture(WHITE)
	bg:SetVertexColor(0.15, 0.15, 0.15, 0.8)
	local name = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	name:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y - 2)
	name:SetWidth(62)
	name:SetJustifyH("LEFT")
	name:SetText(label)
	local value = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	value:SetPoint("CENTER", bar, "CENTER")
	value:SetText("-")
	row.bar, row.name, row.value = bar, name, value
	return row
end

local function Build()
	if frame then return frame end
	frame = CreateFrame("Frame", "ActionLiteReadout", UIParent, "BackdropTemplate")
	local hasRoll = AL.OutlawModule and AL.OutlawModule.isRetail
	local count = 4 + MAX_PARTY + (hasRoll and 1 or 0)
	frame:SetSize(WIDTH, PAD * 2 + 14 + count * (ROW_H + 2))
	frame:SetFrameStrata("MEDIUM")
	if frame.SetBackdrop then
		frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
		frame:SetBackdropColor(0, 0, 0, 0.75)
		frame:SetBackdropBorderColor(AL.BABY_R or 0.5, AL.BABY_G or 0.8, AL.BABY_B or 0.9)
	end
	local pos = Load("pos")
	if type(pos) == "table" and pos[1] then
		frame:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 260, 0)
	end
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint()
		Save("pos", { p, rp, x, y })
	end)

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:SetPoint("TOPLEFT", PAD, -PAD)
	title:SetText("ActionLITE readout")

	rows = {}
	rows.player = NewRow(frame, 1, "You")
	rows.power = NewRow(frame, 2, "Power")
	rows.target = NewRow(frame, 3, "Target")
	rows.pet = NewRow(frame, 4, "Pet")
	rows.party = {}
	for i = 1, MAX_PARTY do rows.party[i] = NewRow(frame, 4 + i, "party" .. i) end
	rows.roll = NewRow(frame, 5 + MAX_PARTY, "Roll")
	if not hasRoll then
		rows.roll.bar:Hide()
		rows.roll.name:Hide()
	end
	rows.rollIcon = frame:CreateTexture(nil, "OVERLAY")
	rows.rollIcon:SetSize(ROW_H, ROW_H)
	rows.rollIcon:SetPoint("RIGHT", rows.roll.bar, "LEFT", -2, 0)

	local elapsed = 0
	frame:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + (dt or 0)
		if elapsed < 0.1 then return end
		elapsed = 0
		pcall(R.Update)
	end)
	frame:Hide() -- les cadres naissent visibles : Toggle decide
	return frame
end

local function UnitRow(row, unit, label)
	local okE, exists = pcall(UnitExists, unit)
	if not okE or not Readable(exists) or not exists then
		row.name:SetText(label)
		row.value:SetText("-")
		pcall(row.bar.SetValue, row.bar, 0)
		return false
	end
	local okN, name = pcall(UnitName, unit)
	if okN and Readable(name) and type(name) == "string" then row.name:SetText(name:sub(1, 10)) else row.name:SetText(label) end
	local v = HealthPct(unit)
	Note("health text", ShowPercent(row.value, v))
	Note("health bar", ShowBar(row.bar, v, 100))
	Note("health colour", Tint(row.bar, HealthColor(unit), { 0.2, 0.8, 0.3 }))
	return true
end

-- copie la barre Roll the Bones du Cooldown Manager (retail) : nom et icone secrets
local function FindChildByKey(f, key)
	local okC, kids = pcall(function() return { f:GetChildren() } end)
	for _, k in ipairs(okC and kids or {}) do
		local okK, pk = pcall(k.GetParentKey, k)
		if okK and pk == key then return k end
	end
end
local function FindRegion(f, kind, key)
	local okR, regs = pcall(function() return { f:GetRegions() } end)
	for _, r in ipairs(okR and regs or {}) do
		local okT, t = pcall(r.GetObjectType, r)
		if okT and t == kind then
			if not key then return r end
			local okK, pk = pcall(r.GetParentKey, r)
			if okK and pk == key then return r end
		end
	end
end

-- ligne Roll : seulement le nom du jet (texte secret copie), sans barre ni icone
local function RollRow()
	local row = rows.roll
	if not (AL.OutlawModule and AL.OutlawModule.isRetail) then return end
	pcall(row.bar.SetValue, row.bar, 0)
	rows.rollIcon:Hide()
	local M = AL.OutlawModule
	local item = M and M.isRetail and M.CDMItem and M.CDMItem({ [1214909] = true, [315508] = true })
	if not item then
		row.value:SetText(M and M.isRetail and "track it in the Cooldown Manager" or "-")
		return
	end
	if M.CDMShown and M.CDMShown(item) == false then
		row.value:SetText("no roll")
		return
	end
	local bar = FindChildByKey(item, "Bar")
	local nameFS = bar and FindRegion(bar, "FontString", "Name")
	if nameFS then
		local okT, txt = pcall(nameFS.GetText, nameFS)
		Note("roll name", okT and pcall(row.value.SetText, row.value, txt) or false)
	else
		row.value:SetText("roll up")
	end
end

function R.Update()
	if not frame or not frame:IsShown() then return end
	UnitRow(rows.player, "player", "You")
	-- puissance principale
	local okT, ptype = pcall(UnitPowerType, "player")
	if not okT or not Readable(ptype) then ptype = 0 end
	local okP, pv = pcall(UnitPower, "player")
	local okM, pm = pcall(UnitPowerMax, "player")
	local v = okP and pv or nil
	Note("power text", ShowNumber(rows.power.value, v, okM and pm or nil))
	Note("power bar", ShowBar(rows.power.bar, v, okM and pm or nil))
	local c = POWER_COLORS[ptype] or { 0.6, 0.6, 0.6 }
	rows.power.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
	UnitRow(rows.target, "target", "Target")
	UnitRow(rows.pet, "pet", "Pet")
	for i = 1, MAX_PARTY do UnitRow(rows.party[i], "party" .. i, "party" .. i) end
	RollRow()
end
R.results = results

function R.Toggle(force)
	Build()
	local show = force
	if show == nil then show = not frame:IsShown() end
	frame:SetShown(show)
	Save("shown", show)
	if show then pcall(R.Update) end
	return show
end
AL.ToggleReadout = R.Toggle

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	if Load("shown") then R.Toggle(true) end
end)

-- /al readout : ajoute la commande sans toucher au Display.lua de base
local function HookSlash()
	local orig = SlashCmdList and SlashCmdList.ACTIONLITE
	if type(orig) ~= "function" or R.slashHooked then return end
	R.slashHooked = true
	SlashCmdList.ACTIONLITE = function(msg, ...)
		local m = type(msg) == "string" and msg:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
		if m == "readout" then R.Toggle() return end
		return orig(msg, ...)
	end
end
HookSlash()
