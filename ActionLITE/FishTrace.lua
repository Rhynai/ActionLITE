local ADDON, AL = ...

-- FishTrace (ajout ActionLITE / Hashiru) : outil de diagnostic pour savoir si le
-- client Forever expose quelque chose au moment ou un poisson mord.
--  /al fishtrace         arme / desarme la trace
--  /al fishreport        analyse les lancers enregistres
--  /al fishtrace clear   efface les lancers
-- Pendant le canal Fishing, TOUS les evenements sont notes avec l'heure, plus un
-- sondage par image (cible soft-interact, mouseover, canal). Le moment ou l'on
-- releve (fin du canal suivie d'un butin) sert de repere ; une macro
-- /run ActionLite_FishMark() peut aussi marquer le splash a la main.
-- Lecture seule : rien n'est presse, rien n'est lance.

local T = {}
AL.FishTrace = T

local MAX_EVENTS = 4000
local MAX_CASTS = 12
local LOOT_WINDOW = 2.0
local LEAD_WINDOW = 3.0 -- un signal de morsure doit arriver dans les 3 s avant le releve
local REACTION = 0.15 -- plus rapide qu'un humain : effet de la touche, pas de la morsure

-- bruit sans interet pour une morsure
local IGNORE = {
	ADDON_ACTION_FORBIDDEN = true, UPDATE_INVENTORY_DURABILITY = true,
	CHAT_MSG_ADDON = true, CHAT_MSG_CHANNEL = true, CHAT_MSG_GUILD = true,
	CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_WHISPER = true,
	NAME_PLATE_UNIT_ADDED = false, -- garde : un bobber pourrait avoir une plaque
}

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function Show(v)
	if v == nil then return "nil" end
	if Secret(v) then return "<secret>" end
	local ok, s = pcall(tostring, v)
	if not ok then return "<?>" end
	if #s > 60 then s = s:sub(1, 60) .. "…" end
	return s
end

local function Args(...)
	local n = select("#", ...)
	if n == 0 then return "" end
	local out = {}
	for i = 1, math.min(n, 8) do out[i] = Show((select(i, ...))) end
	return table.concat(out, " | ")
end

local function Store()
	ActionLiteDB = ActionLiteDB or {}
	ActionLiteDB.fishTrace = ActionLiteDB.fishTrace or {}
	local s = ActionLiteDB.fishTrace
	s.casts = s.casts or {}
	return s
end

local function Say(msg)
	pcall(print, "|cff89cff0AL fish|r " .. msg)
	if AL.Log then pcall(AL.Log, "probe", "info", "fish: " .. msg) end
end

local function IsFishing(spellID)
	local name
	if spellID and not Secret(spellID) and AL.SpellName then
		local ok, n = pcall(AL.SpellName, spellID)
		if ok and not Secret(n) then name = n end
	end
	if not name then
		local ok, n = pcall(UnitChannelInfo, "player")
		if ok and not Secret(n) then name = n end
	end
	if type(name) ~= "string" then return false end
	name = (AL.englishNames and AL.englishNames[name]) or name
	return name == "Fishing" or name:find("Fishing", 1, true) ~= nil
end

-- sondes par image : une ligne "POLL" a chaque changement
local PROBES = {
	{ "softinteract.guid", function() return UnitGUID("softinteract") end },
	{ "softinteract.name", function() return UnitName("softinteract") end },
	{ "mouseover.guid", function() return UnitGUID("mouseover") end },
	{ "channel.end", function() return select(5, UnitChannelInfo("player")) end },
	{ "channel.name", function() return (UnitChannelInfo("player")) end },
	{ "cursor", function() return GetCursorInfo and (GetCursorInfo()) end },
	{ "tooltip", function()
		if GameTooltip and GameTooltip:IsShown() and GameTooltipTextLeft1 then return GameTooltipTextLeft1:GetText() end
	end },
}

-- Hauteur du bobber a l'ecran : piste "nameplate". Le bobber devient la cible
-- soft-interact ; si le client lui donne une plaque, sa position suit le modele, qui
-- plonge quand un poisson mord. On echantillonne la hauteur a chaque image.
-- Meme recette que NodeSight : "Interact Key Icons" donne une plaque aux objets
-- (herbes, filons, bobber) a portee de soft-interact.
local PLATE_CVARS = { SoftTargetInteract = "3", SoftTargetIconGameObject = "1",
	SoftTargetInteractArc = "2", SoftTargetInteractRange = "30" }
local BOBBER_ID = 35591

local function PlateOf(unit)
	if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if ok and plate and not Secret(plate) then return plate end
	ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, true)
	if ok and plate and not Secret(plate) then return plate end
end

-- 1 = c'est le bobber (ID 35591 dans le GUID), 2 = un objet sans ID lisible, nil sinon
local function ObjectKind(unit)
	local okG, g = pcall(UnitGUID, unit)
	if okG and type(g) == "string" and not Secret(g) then
		local id = g:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)")
		if id then return tonumber(id) == BOBBER_ID and 1 or nil end
		return nil
	end
	local okO, obj = pcall(UnitIsGameObject or function() end, unit)
	if okO and obj == true then return 2 end
end

-- Sonde accrochee : la plaque refuse GetCenter, mais on peut y ACCROCHER un cadre
-- (NodeSight y accroche ses etincelles). Si notre cadre reste lisible, sa position
-- suit celle du bobber.
local function ErrText(e)
	if type(e) ~= "string" or Secret(e) then return "error(?)" end
	return "error(" .. e:gsub("^.-:%d+: ", ""):sub(1, 70) .. ")"
end

local probe
local function ProbeY(target)
	if type(target) ~= "table" then return nil, "no target" end
	if not probe then
		probe = CreateFrame("Frame", nil, UIParent)
		probe:SetSize(1, 1)
	end
	local okA, errA = pcall(function()
		probe:ClearAllPoints()
		probe:SetPoint("CENTER", target, "CENTER", 0, 0)
	end)
	if not okA then return nil, "anchor " .. ErrText(errA) end
	local ok, x, y = pcall(probe.GetCenter, probe)
	local why = not ok and ErrText(x) or nil
	-- toujours detacher : un cadre reste accroche a une plaque protegee "herite" de
	-- sa protection et a bloque la touche Entree du chat
	pcall(probe.ClearAllPoints, probe)
	pcall(probe.SetPoint, probe, "CENTER", UIParent, "BOTTOMLEFT", 0, 0)
	if not ok then return nil, why end
	if y == nil then return nil, "nil" end
	if Secret(y) then return nil, "SECRET" end
	if type(y) ~= "number" then return nil, "not a number" end
	return y
end
T.ProbeY = ProbeY

-- renvoie y (bas de l'ecran = 0), source
local function BobberY()
	T.lastPlate = nil
	local plate, src = PlateOf("softinteract"), "softinteract plate"
	if not plate and C_NamePlate and C_NamePlate.GetNamePlates then
		local ok, plates = pcall(C_NamePlate.GetNamePlates)
		if ok and type(plates) == "table" then
			for _, p in ipairs(plates) do
				local unit = (p.UnitFrame and p.UnitFrame.unit) or p.namePlateUnitToken
				if type(unit) == "string" and not Secret(unit) then
					local kind = ObjectKind(unit)
					if kind == 1 then plate, src = p, "bobber plate" break end
					if kind == 2 and not plate then plate, src = p, "object plate" end
				end
			end
		end
	end
	T.lastPlate = plate
	if not plate then return nil end
	local uf = plate.UnitFrame
	local icon = uf and uf.SoftTargetFrame and uf.SoftTargetFrame.Icon
	for _, f in ipairs({ plate, uf, icon }) do
		if type(f) == "table" and type(f.GetCenter) == "function" then
			local ok, x, y = pcall(f.GetCenter, f)
			if ok and y ~= nil and not Secret(y) and type(y) == "number" then return y, src end
		end
	end
	-- la sonde accrochee n'est essayee que par /al fishplate (une fois), jamais a
	-- chaque image, tant qu'on ne sait pas qu'elle est sans danger
	return nil, src
end
T.BobberY = BobberY

-- Signaux NON geometriques de la plaque du bobber (la mesure de position est bloquee
-- par le client : "Action[FrameMeasurement] failed"). Si l'un d'eux change au moment
-- de la morsure, le rapport le signale comme CANDIDATE.
local cursorTex
local function CursorOf(unit)
	if type(SetUnitCursorTexture) ~= "function" then return "no SetUnitCursorTexture" end
	if not cursorTex then cursorTex = CreateFrame("Frame"):CreateTexture() end
	local ok, has = pcall(SetUnitCursorTexture, cursorTex, unit, nil, true, true)
	if not ok then return "error" end
	if not has then return "none" end
	local okA, atlas = pcall(cursorTex.GetAtlas, cursorTex)
	local okT, tex = pcall(cursorTex.GetTexture, cursorTex)
	return Show(okA and atlas or nil) .. "/" .. Show(okT and tex or nil)
end
local function PlatePart(get)
	local p = T.lastPlate
	if type(p) ~= "table" then return "no plate" end
	local ok, v = pcall(get, p)
	if not ok then return "error" end
	return Show(v)
end
local function Icon(p) return p.UnitFrame and p.UnitFrame.SoftTargetFrame and p.UnitFrame.SoftTargetFrame.Icon end
local PLATE_PROBES = {
	{ "softinteract.cursor", function() return CursorOf("softinteract") end },
	{ "plate.visible", function() return PlatePart(function(p) return p:IsVisible() end) end },
	{ "plate.alpha", function() return PlatePart(function(p) return p:GetAlpha() end) end },
	{ "plate.effalpha", function() return PlatePart(function(p) return p:GetEffectiveAlpha() end) end },
	{ "plate.scale", function() return PlatePart(function(p) return p:GetScale() end) end },
	{ "frame.alpha", function() return PlatePart(function(p) return p.UnitFrame and p.UnitFrame:GetAlpha() end) end },
	{ "icon.shown", function() return PlatePart(function(p) local i = Icon(p) return i and i:IsShown() end) end },
	{ "icon.atlas", function() return PlatePart(function(p) local i = Icon(p) return i and i:GetAtlas() end) end },
	{ "icon.texture", function() return PlatePart(function(p) local i = Icon(p) return i and i:GetTexture() end) end },
	{ "icon.alpha", function() return PlatePart(function(p) local i = Icon(p) return i and i:GetAlpha() end) end },
	{ "unit.name", function() return PlatePart(function(p) return p.UnitFrame and p.UnitFrame.unit and UnitName(p.UnitFrame.unit) end) end },
}
T.PLATE_PROBES = PLATE_PROBES

-- /al fishplate : instantane de toutes les plaques, pour voir ou la lecture casse
local function Status(f, ...)
	local ok, a, b = pcall(f, ...)
	if not ok then
		local msg = type(a) == "string" and not Secret(a) and a:gsub("^.-:%d+: ", ""):sub(1, 70) or "?"
		return "error(" .. msg .. ")"
	end
	if a == nil and b == nil then return "nil" end
	if Secret(a) or Secret(b) then return "SECRET" end
	return ("%s,%s"):format(Show(a), Show(b))
end
local function Reader(obj, name, method)
	if type(obj) ~= "table" then return name .. "=absent" end
	local f = obj[method]
	if type(f) ~= "function" then return name .. "=no " .. method end
	return name .. "=" .. Status(f, obj)
end
function T.PlateReport()
	local lines = {}
	local function L(x) lines[#lines + 1] = x end
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then L("C_NamePlate.GetNamePlates missing") end
	local okS, sp = pcall(C_NamePlate.GetNamePlateForUnit, "softinteract")
	L("softinteract: guid=" .. Show(select(2, pcall(UnitGUID, "softinteract"))) .. ", plate=" ..
		(okS and (sp and (Secret(sp) and "SECRET" or "yes") or "nil") or "error"))
	local ok, plates = pcall(C_NamePlate.GetNamePlates)
	if not ok then L("GetNamePlates: error") plates = {} end
	if Secret(plates) then L("GetNamePlates: SECRET") plates = {} end
	L(("%d nameplates"):format(#plates))
	for i, p in ipairs(plates) do
		local uf = p.UnitFrame
		local unit = uf and uf.unit or p.namePlateUnitToken
		local guid = unit and select(2, pcall(UnitGUID, unit))
		local isObj = unit and select(2, pcall(UnitIsGameObject or function() end, unit))
		local icon = uf and uf.SoftTargetFrame and uf.SoftTargetFrame.Icon
		L(("#%d unit=%s guid=%s object=%s | %s %s %s"):format(i, Show(unit), Show(guid), Show(isObj),
			Reader(p, "plate.center", "GetCenter"), Reader(icon, "icon.center", "GetCenter"),
			Reader(p, "plate.visible", "IsVisible")))
		local function ProbeLine(name, f)
			local y, why = ProbeY(f)
			return name .. "=" .. (y and ("%.1f"):format(y) or tostring(why))
		end
		L(("#%d anchored probe: %s %s %s"):format(i, ProbeLine("on plate", p), ProbeLine("on frame", uf), ProbeLine("on icon", icon)))
		if i >= 8 then break end
	end
	BobberY()
	local vals = {}
	for _, p in ipairs(PLATE_PROBES) do
		local ok, v = pcall(p[2])
		vals[#vals + 1] = p[1] .. "=" .. (ok and tostring(v) or "error")
	end
	L("signals: " .. table.concat(vals, " "))
	for _, x in ipairs(lines) do Say(x) end
	return lines
end

local cvarBackup
local function SetPlateCVars(on)
	local get = (C_CVar and C_CVar.GetCVar) or GetCVar
	local set = (C_CVar and C_CVar.SetCVar) or SetCVar
	if type(get) ~= "function" or type(set) ~= "function" then return end
	if on and not cvarBackup then
		cvarBackup = {}
		for k, v in pairs(PLATE_CVARS) do
			local ok, old = pcall(get, k)
			if ok and old ~= nil and not Secret(old) then
				cvarBackup[k] = old
				pcall(set, k, v)
			end
		end
	elseif not on and cvarBackup then
		for k, v in pairs(cvarBackup) do pcall(set, k, v) end
		cvarBackup = nil
	end
end

local cur -- lancer en cours
local armed = false
local frame = CreateFrame("Frame")
local base = CreateFrame("Frame")

local function Add(key, detail)
	if not cur or #cur.ev >= MAX_EVENTS then return end
	cur.ev[#cur.ev + 1] = { t = GetTime() - cur.start, k = key, a = detail }
end

local function Poll()
	if not cur then return end
	local y, src = BobberY()
	if y then
		local pos = cur.pos
		if #pos < 6000 then pos[#pos + 1] = { GetTime() - cur.start, math.floor(y * 10 + 0.5) / 10 } end
		cur.plateSrc = src
	end
	local all = PROBES
	if T.PLATE_PROBES then
		all = {}
		for _, p in ipairs(PROBES) do all[#all + 1] = p end
		for _, p in ipairs(T.PLATE_PROBES) do all[#all + 1] = p end
	end
	for _, p in ipairs(all) do
		local ok, v = pcall(p[2])
		local s = ok and Show(v) or "<error>"
		if cur.last[p[1]] ~= s then
			if cur.last[p[1]] ~= nil then Add("POLL:" .. p[1], s) end
			cur.last[p[1]] = s
		end
	end
end

local function Begin()
	cur = { start = GetTime(), ev = {}, last = {}, pos = {}, when = date and date("%H:%M:%S") or "" }
	SetPlateCVars(true)
	Poll()
	if not pcall(frame.RegisterAllEvents, frame) then
		for _, e in ipairs({ "PLAYER_SOFT_INTERACT_CHANGED", "UNIT_SPELLCAST_CHANNEL_UPDATE", "CURSOR_CHANGED",
			"UPDATE_MOUSEOVER_UNIT", "UNIT_AURA", "UNIT_FLAGS", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
			"UI_INFO_MESSAGE", "UI_ERROR_MESSAGE", "CHAT_MSG_SYSTEM", "LOOT_READY", "LOOT_OPENED", "SOUNDKIT_FINISHED" }) do
			pcall(frame.RegisterEvent, frame, e)
		end
	end
	frame:SetScript("OnUpdate", Poll)
end

local function Trim(c)
	-- note d'abord quels signaux sont apparus plus tot dans le lancer (avant la
	-- fenetre de morsure), puis garde seulement le debut (2 s) et la fin (6 s)
	-- pour ne pas gonfler les SavedVariables
	local keep, stopT = {}, c.stop or 0
	local ref = c.mark or stopT
	c.early = {}
	for _, e in ipairs(c.ev) do
		if e.t > 2 and e.t < ref - LEAD_WINDOW then c.early[e.k] = true end
		if e.t <= 2 or e.t >= stopT - 6 then keep[#keep + 1] = e end
	end
	c.ev = keep
	-- hauteur du bobber : agitation normale (avant la fenetre) contre mouvement juste
	-- avant le releve
	local pos = c.pos or {}
	c.samples = #pos
	if #pos >= 10 then
		local idle = {}
		for _, s in ipairs(pos) do if s[1] > 2 and s[1] < ref - LEAD_WINDOW then idle[#idle + 1] = s[2] end end
		if #idle >= 5 then
			table.sort(idle)
			local base = idle[math.ceil(#idle / 2)]
			local wobble = 0
			for _, y in ipairs(idle) do wobble = math.max(wobble, math.abs(y - base)) end
			local late, lead = 0, nil
			local minLead = c.mark and 0 or REACTION
			for _, s in ipairs(pos) do
				local l = ref - s[1]
				if l >= minLead and l <= LEAD_WINDOW then
					local d = math.abs(s[2] - base)
					if d > late then late = d end
					if not lead and d > wobble * 1.5 + 1 then lead = l end
				end
			end
			c.plate = { base = base, wobble = wobble, late = late, lead = lead }
		end
	end
	-- garde seulement les 6 dernieres secondes d'echantillons
	local tail = {}
	for _, s in ipairs(pos) do if s[1] >= stopT - 6 then tail[#tail + 1] = s end end
	c.pos = tail
end

local function Finish()
	if not cur then return end
	local c = cur
	cur = nil
	pcall(frame.UnregisterAllEvents, frame)
	frame:SetScript("OnUpdate", nil)
	SetPlateCVars(false)
	c.last = nil
	c.caught = c.caught or false
	Trim(c)
	local s = Store()
	table.insert(s.casts, c)
	while #s.casts > MAX_CASTS do table.remove(s.casts, 1) end
	local what = c.caught and "caught" or "no loot"
	local mark = c.mark and (", splash marked %.1fs before reel"):format(c.stop - c.mark) or ""
	local plate = c.plate and (", bobber height: idle ±%.1f, moved %.1f before reel"):format(c.plate.wobble, c.plate.late)
		or (c.samples and c.samples > 0 and ", bobber seen but not enough samples" or ", no bobber nameplate seen")
	Say(("cast %d recorded (%.1fs, %s%s%s). %s"):format(#s.casts, c.stop or 0, what, mark, plate,
		#s.casts >= 5 and "Run /al fishreport." or "Do at least 5 catches, then /al fishreport."))
end

frame:SetScript("OnEvent", function(_, event, ...)
	if not cur then return end
	if IGNORE[event] then return end
	Add(event, Args(...))
	if event == "UNIT_SPELLCAST_CHANNEL_STOP" and ... == "player" and not cur.stop then
		cur.stop = GetTime() - cur.start
		-- attend le butin pour savoir si un poisson etait la
		if C_Timer and C_Timer.After then C_Timer.After(LOOT_WINDOW, Finish) else Finish() end
	elseif (event == "LOOT_OPENED" or event == "LOOT_READY") and cur.stop then
		cur.caught = true
	end
end)

base:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
base:SetScript("OnEvent", function(_, event, unit, _, spellID)
	if not armed or unit ~= "player" or cur then return end
	if IsFishing(spellID) then Begin() end
end)

function ActionLite_FishMark()
	if cur and not cur.mark then
		cur.mark = GetTime() - cur.start
		Add("MARK", "player saw the splash")
	end
end

-- analyse : quels signaux arrivent juste avant le releve (ou la marque) sur les
-- lancers reussis, et pas avant dans le meme lancer ?
function T.Report()
	local casts = Store().casts
	local caught = {}
	for _, c in ipairs(casts) do if c.caught and c.stop then caught[#caught + 1] = c end end
	if #caught == 0 then Say("no successful catches recorded yet. /al fishtrace, then fish.") return end
	local stats = {}
	for _, c in ipairs(caught) do
		local ref = c.mark or c.stop
		local hit = {}
		for _, e in ipairs(c.ev) do
			if e.k ~= "MARK" and e.k ~= "UNIT_SPELLCAST_CHANNEL_STOP" then
				local lead = ref - e.t
				-- la morsure precede le releve d'au moins le temps de reaction : ce qui
				-- arrive dans les 0.15 s avant la fin du canal vient de la touche pressee
				local minLead = c.mark and 0 or REACTION
				if e.t < c.stop and lead >= minLead and lead <= LEAD_WINDOW and not hit[e.k] then
					hit[e.k] = true
					local s = stats[e.k] or { hits = 0, early = 0, leads = {} }
					stats[e.k] = s
					s.hits = s.hits + 1
					s.leads[#s.leads + 1] = lead
					s.sample = e.a
				end
			end
		end
		for k in pairs(c.early or {}) do
			local s = stats[k] or { hits = 0, early = 0, leads = {} }
			stats[k] = s
			s.early = s.early + 1
		end
	end
	local list = {}
	for k, s in pairs(stats) do
		if s.hits > 0 then
			table.sort(s.leads)
			s.key, s.median = k, s.leads[math.ceil(#s.leads / 2)]
			s.score = s.hits / #caught - s.early / #caught
			list[#list + 1] = s
		end
	end
	table.sort(list, function(a, b) return a.score > b.score end)
	Say(("%d catches analysed (%d with a manual mark)."):format(#caught, (function()
		local n = 0 for _, c in ipairs(caught) do if c.mark then n = n + 1 end end return n end)()))
	local good = 0
	for i = 1, math.min(8, #list) do
		local s = list[i]
		local tag = (s.hits == #caught and s.early == 0) and "|cff40ff40CANDIDATE|r " or ""
		if tag ~= "" then good = good + 1 end
		Say(("%s%s: before reel in %d/%d, earlier in the cast in %d, ~%.2fs before reel [%s]"):format(
			tag, s.key, s.hits, #caught, s.early, s.median or 0, s.sample or ""))
	end
	local pc, pgood, leads = 0, 0, {}
	for _, c in ipairs(caught) do
		local p = c.plate
		if p then
			pc = pc + 1
			if p.late > p.wobble * 2 + 2 and p.lead then pgood = pgood + 1; leads[#leads + 1] = p.lead end
		end
	end
	if pc == 0 then
		Say("bobber height: no bobber nameplate was readable, so this method can't be checked here.")
	else
		table.sort(leads)
		local tag = pgood == pc and "|cff40ff40CANDIDATE|r " or ""
		if tag ~= "" then good = good + 1 end
		Say(("%sbobber height: jumped well past its idle wobble before the reel in %d/%d catches%s"):format(
			tag, pgood, pc, #leads > 0 and (" (~%.2fs before reel)"):format(leads[math.ceil(#leads / 2)]) or ""))
	end
	if good == 0 then
		Say("no signal fires right before every catch and never earlier. Looks like the bite isn't exposed to addons.")
	else
		Say("a CANDIDATE fires before every catch and never earlier. Send me the report (/al log has it too).")
	end
end

local function HookSlash()
	local orig = SlashCmdList and SlashCmdList.ACTIONLITE
	if type(orig) ~= "function" or T.slashHooked then return end
	T.slashHooked = true
	SlashCmdList.ACTIONLITE = function(msg, ...)
		local m = type(msg) == "string" and msg:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
		if m:find("^fish") then
			local ok, err = pcall(T.Slash, m)
			if not ok then Say("command failed: " .. Show(err)) end
			return
		end
		return orig(msg, ...)
	end
end
function T.Slash(m)
	do
		if m == "fishtrace" then
			armed = not armed
			Say(armed and "trace ON. Cast Fishing, reel in when you see the splash. Optional: a macro /run ActionLite_FishMark() pressed at the splash."
				or "trace OFF.")
			return
		elseif m == "fishtrace clear" then
			Store().casts = {}
			Say("recorded casts cleared.")
			return
		elseif m == "fishplate" then
			-- lance apres la fin du traitement de la touche Entree : meme si la lecture
			-- casse, le chat se ferme normalement
			local function Run() local ok, err = pcall(T.PlateReport) if not ok then Say("fishplate failed: " .. Show(err)) end end
			if C_Timer and C_Timer.After then C_Timer.After(0, Run) else Run() end
			return
		elseif m == "fishreport" then
			T.Report()
			return
		end
		Say("unknown: /al " .. m .. " (fishtrace, fishtrace clear, fishreport, fishplate)")
	end
end
HookSlash()

T.Begin, T.Finish, T.Poll = Begin, Finish, Poll
function T.Armed(v) if v ~= nil then armed = v end return armed end
