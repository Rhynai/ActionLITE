local ADDON, AL = ...

-- ResistWatch (ajout ActionLITE / Hashiru) : sur Forever le journal de combat
-- n'existe pas, donc Core ne voit jamais un DoT ou un debuff resiste et garde son
-- minuteur jusqu'au bout. Signal lisible en combat :
--  * UNIT_COMBAT sur la cible : l'action (WOUND, RESIST, MISS...) est lisible ;
--    un echec juste apres notre cast efface le minuteur.
-- Le comptage d'icones de debuff sur la barre d'info a ete retire : sur le client
-- Forever (1.60.1.70790) il ne monte jamais, meme quand le debuff prend, et un
-- rafraichissement n'ajoute pas d'icone -> boucle Immolate / Shadow Bolt.
-- Le minuteur efface, la rotation repropose le sort. Une fausse alerte (tir auto
-- ou baguette rate au meme moment) ne coute qu'une relance.

local W = {}
AL.ResistWatch = W

local WINDOW = 0.6
-- IMMUNE n'est plus un echec "a relancer" : voir MarkImmune plus bas
local SPELL_FAIL = { RESIST = true, EVADE = true, REFLECT = true }
local RANGED_FAIL = { RESIST = true, EVADE = true, REFLECT = true, MISS = true, DODGE = true }
-- debuffs suivis par Core qui peuvent etre resistes ; Stings = attaques a distance
local WATCHED = {
	["Corruption"] = SPELL_FAIL, ["Curse of Agony"] = SPELL_FAIL, ["Bane of Agony"] = SPELL_FAIL,
	["Immolate"] = SPELL_FAIL, ["Siphon Life"] = SPELL_FAIL, ["Fear"] = SPELL_FAIL,
	["Curse of the Elements"] = SPELL_FAIL, ["Curse of Weakness"] = SPELL_FAIL,
	["Curse of Recklessness"] = SPELL_FAIL, ["Curse of Tongues"] = SPELL_FAIL,
	["Curse of Exhaustion"] = SPELL_FAIL,
	-- Hunter's Mark retire : aucun degat, donc la trainee lui attribuait les esquives
	-- du familier et les rates d'Auto Shot -> Mark propose en boucle
	["Serpent Sting"] = RANGED_FAIL, ["Scorpid Sting"] = RANGED_FAIL,
}
W.WATCHED = WATCHED

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Readable(v) return v ~= nil and not Secret(v) end

-- GUID lisible, sinon "secret" (donjons) ; nil seulement sans cible. Les attentes
-- sont videes au changement de cible, donc "secret" ne melange pas deux mobs.
local function TargetGUID()
	local ok, g = pcall(UnitGUID, "target")
	if not ok then return nil end
	if Secret(g) then return "secret" end
	if type(g) == "string" and g ~= "" then return g end
end

local function EnglishName(spellID)
	if not Readable(spellID) then return nil end
	local ok, name = pcall(AL.SpellName, spellID)
	if not ok or not Readable(name) or type(name) ~= "string" then return nil end
	return (AL.englishNames and AL.englishNames[name]) or name
end

-- Immunite (ajout Hashiru) : un IMMUNE sur la cible juste apres notre sort bloque ce
-- sort et ceux de la meme ecole sur CETTE cible (liste noire de Core, portee = ennemi
-- choisi), au lieu de vider le minuteur et de relancer en boucle. Ex. boss de feu :
-- Immolate IMMUNE -> plus d'Immolate, Searing Pain, Soul Fire... sur lui.
local IMMUNE_WINDOW = 1.5 -- Shadow Bolt voyage avant de toucher
local SCHOOLS = {
	Fire = { "Immolate", "Searing Pain", "Soul Fire", "Conflagrate", "Rain of Fire", "Hellfire" },
	Shadow = { "Shadow Bolt", "Corruption", "Curse of Agony", "Bane of Agony", "Siphon Life",
		"Drain Life", "Drain Soul", "Death Coil", "Shadowburn", "Curse of Doom", "Bane of Doom" },
	Nature = { "Serpent Sting" },
}
local SCHOOL_OF = {}
for school, list in pairs(SCHOOLS) do for _, n in ipairs(list) do SCHOOL_OF[n] = school end end
W.SCHOOLS, W.immune = SCHOOLS, {}
local immunePending

local pending = {}
W.pending, W.lastFail = pending, nil

local function Fail(name, why)
	local p = pending[name]
	pending[name] = nil
	if not p or p.guid ~= TargetGUID() then return end
	local timer = AL.targetDebuffs and AL.targetDebuffs[name]
	if timer and (not timer.targetGUID or not Readable(timer.targetGUID) or timer.targetGUID == p.guid) then
		AL.targetDebuffs[name] = nil
	end
	W.lastFail = { name = name, why = why, at = GetTime() }
	if AL.Log then AL.Log("combat", "warn", name .. " did not land (" .. why .. "), will reapply", why) end
	if ActionLiteDB and ActionLiteDB.debug then
		pcall(print, "|cff89cff0AL resist|r " .. name .. " (" .. why .. ") - will reapply")
	end
end

local function MarkImmune(name, guid)
	guid = guid or TargetGUID()
	local school = SCHOOL_OF[name]
	local list = school and SCHOOLS[school] or { name }
	if guid == "secret" then guid = nil end
	local scope = { captured = true, targetGUID = guid, combat = true, combatFallback = guid == nil }
	for _, n in ipairs(list) do
		pending[n] = nil
		if AL.targetDebuffs then AL.targetDebuffs[n] = nil end
		if AL.BlacklistSpell then pcall(AL.BlacklistSpell, n, nil, "target immune to " .. (school or name), scope) end
	end
	immunePending = nil
	if guid then W.immune[guid] = school or name end
	W.lastFail = { name = name, why = "IMMUNE", at = GetTime() }
	local what = school and (school .. " spells") or name
	if AL.Log then AL.Log("combat", "warn", name .. " IMMUNE: skipping " .. what .. " on this target", "IMMUNE") end
	if ActionLiteDB and ActionLiteDB.debug then
		pcall(print, "|cff89cff0AL immune|r " .. name .. " - skipping " .. what .. " on this target")
	end
end
W.MarkImmune = MarkImmune

local function OnCast(spellID)
	local name = EnglishName(spellID)
	if not name or not (WATCHED[name] or SCHOOL_OF[name]) then return end
	local guid = TargetGUID()
	if not guid then return end
	immunePending = { name = name, at = GetTime(), guid = guid }
	if WATCHED[name] then pending[name] = { at = GetTime(), guid = guid, tags = WATCHED[name] } end
end

local function OnTargetCombat(action)
	if not Readable(action) or type(action) ~= "string" then return end
	local now = GetTime()
	if action == "IMMUNE" then
		local ip = immunePending
		if ip and now - ip.at <= IMMUNE_WINDOW and ip.guid == TargetGUID() then MarkImmune(ip.name, ip.guid) end
		return
	end
	for name, p in pairs(pending) do
		if now - p.at <= WINDOW and p.tags[action] then Fail(name, action) end
	end
end

-- fenetre passee sans echec lisible : le debuff est considere pose
local function CheckPending()
	local now = GetTime()
	for name, p in pairs(pending) do
		if now - p.at > WINDOW then pending[name] = nil end
	end
end
W.CheckPending = CheckPending

-- la trainee de casts (CastTrail) a marque ce sort en rouge : meme signal que le
-- joueur voit, donc le minuteur est efface et la rotation repropose le DoT
-- Seul un type d'echec qui correspond au sort compte (sort : RESIST/IMMUNE/...,
-- Stings : aussi MISS/DODGE) ; parade/blocage du familier ou rate de baguette non.
function AL.OnCastOutcome(spellID, outcome, targetGUID, missType)
	if outcome ~= "miss" then return end
	local name = EnglishName(spellID)
	if not name then return end
	if missType == "IMMUNE" and (WATCHED[name] or SCHOOL_OF[name]) then
		local cur = TargetGUID()
		if Readable(targetGUID) and cur and targetGUID ~= cur then return end
		-- meme regle que UNIT_COMBAT : seulement juste apres NOTRE cast de ce sort
		local ip = immunePending
		if not ip or ip.name ~= name or GetTime() - ip.at > IMMUNE_WINDOW then return end
		MarkImmune(name, cur)
		return
	end
	if not WATCHED[name] then return end
	if not Readable(missType) or type(missType) ~= "string" or not WATCHED[name][missType] then return end
	local cur = TargetGUID()
	if Readable(targetGUID) and cur and targetGUID ~= cur then return end
	pending[name] = nil
	local timer = AL.targetDebuffs and AL.targetDebuffs[name]
	if not timer then return end
	AL.targetDebuffs[name] = nil
	W.lastFail = { name = name, why = missType, at = GetTime() }
	if AL.Log then AL.Log("combat", "warn", name .. " did not land (" .. missType .. "), will reapply", missType) end
end

local frame = CreateFrame("Frame")
if not pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player") then
	pcall(frame.RegisterEvent, frame, "UNIT_SPELLCAST_SUCCEEDED")
end
if not pcall(frame.RegisterUnitEvent, frame, "UNIT_COMBAT", "target") then
	pcall(frame.RegisterEvent, frame, "UNIT_COMBAT")
end
pcall(frame.RegisterEvent, frame, "PLAYER_TARGET_CHANGED")
pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, unit, a2, a3)
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		if unit == "player" then pcall(OnCast, a3) end
	elseif event == "UNIT_COMBAT" then
		if unit == "target" then pcall(OnTargetCombat, a2) end
	elseif event == "PLAYER_TARGET_CHANGED" then
		wipe(pending)
		immunePending = nil
	elseif event == "PLAYER_REGEN_ENABLED" then
		wipe(W.immune)
	end
end)
frame:SetScript("OnUpdate", function()
	if next(pending) then pcall(CheckPending) end
end)
