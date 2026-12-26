local ADDON, AL = ...

-- ajout Hashiru : /al watch <sort>. Journal de tout ce qui "propose" un sort, quelle
-- que soit la source : le conseil ActionLITE (et ses bandes masquees), la
-- surbrillance ActionLITE, l'aide de rotation de Blizzard (C_AssistedCombat), les
-- glows de proc de Blizzard, et les cadres de glow poses sur les boutons qui
-- contiennent ce sort (proc, assisted highlight, alerte). Une ligne par changement.
--   /al watch volley   commencer (ou changer de sort)
--   /al watch          arreter
--   /al watch log      reafficher les 100 dernieres lignes

local W = { spell = nil, last = nil, lines = {}, glowSpell = nil, procs = {} }
AL.SpellWatch = W

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Say(msg) print("|cff89cff0[AL watch]|r " .. msg) end
local function Canon(name)
	if type(name) ~= "string" or Secret(name) then return nil end
	return (AL.englishNames and AL.englishNames[name]) or name
end
local function NameOf(id)
	if id == nil or Secret(id) then return nil end
	local ok, name = pcall(AL.SpellName, id)
	if ok then return Canon(name) end
end
local function Same(a, b) return a and b and a:lower() == b:lower() end

-- the rotation's wording for the spell (case-insensitive match against known names)
local function Resolve(text)
	if not text or text == "" then return nil end
	for name in pairs(AL.known or {}) do
		if type(name) == "string" and name:lower() == text:lower() then return name end
	end
	local rotation = AL.rotations and AL.rotations[AL.playerClass]
	for _, entry in ipairs(rotation and rotation.spells or {}) do
		if type(entry[2]) == "string" and entry[2]:lower() == text:lower() then return entry[2] end
	end
	return text:gsub("^%l", string.upper)
end

-- what ActionLITE itself is deciding (wrapped so we see exactly what the icon gets)
local alSpell, alReason
do
	local base = AL.NextSpell
	if type(base) == "function" then
		AL.NextSpell = function(...)
			local spell, reason = base(...)
			alSpell, alReason = spell, reason
			return spell, reason
		end
	end
	local baseGlow = AL.UpdateGlow
	if type(baseGlow) == "function" then
		AL.UpdateGlow = function(spell, ...)
			W.glowSpell = spell
			return baseGlow(spell, ...)
		end
	end
end

-- Blizzard proc glow events (SPELL_ACTIVATION_OVERLAY_GLOW_SHOW / HIDE)
local events = CreateFrame("Frame")
for _, ev in ipairs({ "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" }) do
	pcall(events.RegisterEvent, events, ev)
end
events:SetScript("OnEvent", function(_, event, id)
	local name = NameOf(id)
	if not name then return end
	W.procs[name] = event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" or nil
end)

local function Shown(frame)
	if type(frame) ~= "table" then return false end
	local ok, shown = pcall(frame.IsShown, frame)
	return ok and not Secret(shown) and shown == true
end

local function ButtonGlows(spell)
	local buttons = AL.GlowButtonsFor and AL.GlowButtonsFor(spell) or {}
	local found = {}
	for _, btn in ipairs(buttons) do
		local name = (btn.GetName and btn:GetName()) or "button"
		local kinds = {}
		if Shown(btn.overlay) then kinds[#kinds + 1] = "proc" end
		if Shown(btn.SpellActivationAlert) then kinds[#kinds + 1] = "alert" end
		if Shown(btn.AssistedCombatHighlightFrame) then kinds[#kinds + 1] = "assisted" end
		if Shown(btn.AssistedCombatRotationFrame) then kinds[#kinds + 1] = "rotation" end
		if #kinds > 0 then found[#found + 1] = name .. "(" .. table.concat(kinds, "+") .. ")" end
	end
	return #buttons, found
end

local function Snapshot()
	local spell = W.spell
	local parts, involved = {}, false
	local fighting = AL.SafeBoolean and AL.SafeBoolean(UnitAffectingCombat, "player")
	parts[#parts + 1] = fighting == true and "combat" or (fighting == false and "no combat" or "combat ?")

	-- ActionLITE main suggestion
	local main = Canon(alSpell)
	parts[#parts + 1] = "AL: " .. tostring(main or "none") .. " (" .. tostring(Secret(alReason) and "?" or alReason) .. ")"
	if Same(main, spell) then involved = true end
	-- layered rows (hidden-resource bands)
	local visual = AL.rotationSecretVisual
	if visual and visual.plan and visual.plan.rows then
		local rows = {}
		for _, row in ipairs(visual.plan.rows) do rows[#rows + 1] = tostring(Canon(row.spell) or "none") end
		parts[#parts + 1] = "bands: " .. table.concat(rows, "/")
		for _, row in ipairs(visual.plan.rows) do if Same(Canon(row.spell), spell) then involved = true end end
	end
	-- ActionLITE glow
	local glow = Canon(W.glowSpell)
	if Same(glow, spell) then involved = true; parts[#parts + 1] = "AL glow: " .. glow end
	-- Blizzard's rotation helper
	if C_AssistedCombat and type(C_AssistedCombat.GetNextCastSpell) == "function" then
		local ok, id = pcall(C_AssistedCombat.GetNextCastSpell)
		local name = ok and NameOf(id) or nil
		parts[#parts + 1] = "Blizzard helper: " .. tostring(name or (ok and id == nil and "none") or "?")
		if Same(name, spell) then involved = true end
	end
	-- Blizzard proc glow
	for name in pairs(W.procs) do
		if Same(name, spell) then involved = true; parts[#parts + 1] = "Blizzard proc glow: on" end
	end
	-- glow frames on the spell's buttons
	local count, glows = ButtonGlows(spell)
	parts[#parts + 1] = spell .. " buttons: " .. count
	if #glows > 0 then involved = true; parts[#parts + 1] = "glowing: " .. table.concat(glows, ", ") end
	return table.concat(parts, " | "), involved
end

local ticker = CreateFrame("Frame")
local elapsed = 0
ticker:SetScript("OnUpdate", function(_, dt)
	if not W.spell then return end
	elapsed = elapsed + dt
	if elapsed < 0.15 then return end
	elapsed = 0
	local ok, line, involved = pcall(Snapshot)
	if not ok then line, involved = "watch error: " .. tostring(line), true end
	-- only lines that involve the spell, plus the moment it stops being involved
	local key = involved and line or "(not involved)"
	if key == W.last then return end
	local wasInvolved = W.last ~= nil and W.last ~= "(not involved)"
	W.last = key
	if not involved and not wasInvolved then return end
	local stamp = date("%H:%M:%S")
	local text = involved and line or (W.spell .. ": nothing suggests it now")
	Say(stamp .. "  " .. text)
	W.lines[#W.lines + 1] = stamp .. "  " .. text
	if #W.lines > 100 then table.remove(W.lines, 1) end
end)

function W.Start(text)
	W.spell, W.last, W.lines = Resolve(text), nil, {}
	Say("watching |cffffcc00" .. W.spell .. "|r: a line is printed whenever anything suggests or highlights it. /al watch to stop, /al watch log to replay.")
end
function W.Stop()
	if W.spell then Say("stopped watching " .. W.spell) end
	W.spell = nil
end

do
	local orig = SlashCmdList and SlashCmdList.ACTIONLITE
	if type(orig) == "function" then
		SlashCmdList.ACTIONLITE = function(msg, ...)
			local raw = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", "") or ""
			local cmd, rest = raw:match("^(%S+)%s*(.*)$")
			if cmd and cmd:lower() == "watch" then
				if rest == "" then W.Stop()
				elseif rest:lower() == "log" then
					if #W.lines == 0 then Say("nothing logged yet") end
					for _, line in ipairs(W.lines) do Say(line) end
				else W.Start(rest) end
				return
			end
			return orig(msg, ...)
		end
	end
end
