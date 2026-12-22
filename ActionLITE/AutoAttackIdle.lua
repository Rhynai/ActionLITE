local ADDON, AL = ...

-- AutoAttackIdle (ajout ActionLITE / Hashiru) : "Attack" est le repli de plusieurs
-- rotations ("melee / pool rage"). Quand l'attaque automatique tourne deja, ce
-- conseil n'a rien a faire presser : on montre l'icone d'attente (la meme que
-- "Channeling"), sans touche ni surbrillance. L'icone Attack reste quand le joueur
-- ne frappe pas encore. La logique des rotations n'est pas modifiee.
--
-- Etat lu par deux signaux : PLAYER_ENTER_COMBAT / PLAYER_LEAVE_COMBAT (debut / fin
-- de l'attaque automatique) et IsCurrentSpell(6603) quand il est lisible.

local A = {}
AL.AutoAttackIdle = A

local ATTACK = "Attack"
local ATTACK_ID = 6603
local ATTACK_ICON = 135274 -- INV_Sword_04
local WAIT_ICON = "Interface\\Icons\\INV_Stone_WeightStone_07"

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local swinging = false -- d'apres les evenements

-- true = l'attaque automatique tourne ; false = non (ou rien de lisible)
function A.On()
	for _, reader in pairs({ IsCurrentSpell, C_Spell and C_Spell.IsCurrentSpell }) do
		if type(reader) == "function" then
			local ok, active = pcall(reader, ATTACK_ID)
			if ok and active ~= nil and not Secret(active) then return active == true end
		end
	end
	return swinging
end
AL.AutoAttackOn = A.On

AL.IconOverrides = AL.IconOverrides or {}
AL.IconOverrides[ATTACK] = function()
	if A.On() then return WAIT_ICON end
	return ATTACK_ICON
end

-- pas de touche ni de surbrillance pour un conseil qui n'a rien a faire presser
-- ajout Hashiru : meme chose pour le tir automatique (Auto Shot du Hunter, Shoot a
-- la baguette). Etat lu par START/STOP_AUTOREPEAT_SPELL et IsAutoRepeatSpell.
local AUTO_SHOT, SHOOT = "Auto Shot", "Shoot"
local AUTO_SHOT_ICON = 132317
local repeating = false
function A.ShootingOn()
	-- Une reponse lisible du client fait foi, y compris "false" : avant, un "false"
	-- lisible retombait sur le drapeau d'evenements, qui pouvait rester bloque a true
	-- (STOP_AUTOREPEAT_SPELL manque) et afficher l'icone d'attente hors combat.
	if type(IsAutoRepeatSpell) == "function" then
		local readable = false
		for _, spell in ipairs({ AUTO_SHOT, SHOOT, 75, 5019 }) do
			local ok, active = pcall(IsAutoRepeatSpell, spell)
			if ok and active ~= nil and not Secret(active) then
				readable = true
				if active then return true end
			end
		end
		if readable then repeating = false return false end
	end
	-- Repli (rien de lisible) : sans cible hostile vivante, le tir ne peut pas tourner.
	if repeating then
		local ok, exists = pcall(UnitExists, "target")
		if ok and not Secret(exists) and exists ~= true then repeating = false end
	end
	return repeating
end
AL.AutoShotOn = A.ShootingOn
local baseAutoShotIcon = AL.IconOverrides[AUTO_SHOT]
AL.IconOverrides[AUTO_SHOT] = function()
	if A.ShootingOn() then return WAIT_ICON end
	if baseAutoShotIcon then return baseAutoShotIcon() end
	return AUTO_SHOT_ICON
end
-- Shoot (baguette) n'est PAS touche : Wand.lua s'en occupe deja, et pendant le tir
-- "Shoot" veut dire "arreter la baguette pour lancer X" (ex. remettre un DoT).
-- L'afficher en icone d'attente cachait ce signal (DoT jamais reposes).

-- vrai si le conseil n'a rien a faire presser (attaque ou tir deja en cours)
local function Idle(spell)
	if spell == ATTACK then return A.On() end
	if spell == AUTO_SHOT then return A.ShootingOn() end
	return false
end
A.Idle = Idle

local baseKeybind = AL.KeybindFor
if type(baseKeybind) == "function" then
	AL.KeybindFor = function(spell, ...)
		if Idle(spell) then return nil end
		return baseKeybind(spell, ...)
	end
end
local baseGlow = AL.UpdateGlow
if type(baseGlow) == "function" then
	AL.UpdateGlow = function(spell, ...)
		if Idle(spell) then spell = nil end
		return baseGlow(spell, ...)
	end
end

local frame = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD",
	"PLAYER_TARGET_CHANGED" }) do
	pcall(frame.RegisterEvent, frame, ev)
end
for _, ev in ipairs({ "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL" }) do
	pcall(frame.RegisterEvent, frame, ev)
end
frame:SetScript("OnEvent", function(_, event)
	if event == "START_AUTOREPEAT_SPELL" then repeating = true return end
	if event == "STOP_AUTOREPEAT_SPELL" then repeating = false return end
	-- changer de cible coupe le tir automatique : ne pas garder un etat perime
	if event == "PLAYER_TARGET_CHANGED" then repeating = false return end
	swinging = event == "PLAYER_ENTER_COMBAT"
	if event == "PLAYER_DEAD" or event == "PLAYER_ENTERING_WORLD" then repeating = false end
end)

-- ajout Hashiru : /al toggle <sort> (meme effet que la macro ActionLite_Toggle) et
-- /al off (liste des sorts coupes pour cette classe)
do
	local orig = SlashCmdList and SlashCmdList.ACTIONLITE
	if type(orig) == "function" then
		SlashCmdList.ACTIONLITE = function(msg, ...)
			local raw = type(msg) == "string" and msg:gsub("^%s+", "") or ""
			local cmd, rest = raw:match("^(%S+)%s*(.*)$")
			cmd = cmd and cmd:lower()
			if cmd == "toggle" and rest and rest ~= "" then
				pcall(ActionLite_Toggle, rest)
				return
			elseif cmd == "kickignore" then
				local function Say(m) print("|cff89cff0[ActionLITE]|r " .. m) end
				if rest == nil or rest == "" then
					local list = AL.KickIgnoreList and AL.KickIgnoreList() or {}
					Say("never interrupted: " .. (#list > 0 and table.concat(list, ", ") or "none"))
					Say("add/remove: /al kickignore <spell name>  |  the target's current cast: /al kickignore target")
					return
				end
				local name = rest
				if rest:lower() == "target" then
					name = AL.TargetCastName and AL.TargetCastName()
					if not name then Say("the target isn't casting anything readable right now") return end
				end
				local on = AL.ToggleKickIgnore and AL.ToggleKickIgnore(name)
				if on == true then Say("|cffffcc00" .. name .. "|r will |cffff2020not|r be interrupted")
				elseif on == false then Say("|cffffcc00" .. name .. "|r will be interrupted again") end
				return
			elseif cmd == "off" and (rest == nil or rest == "") then
				local s = AL.S and AL.S()
				local list = {}
				for name, v in pairs(type(s) == "table" and s.spells or {}) do
					if v == false then list[#list + 1] = name end
				end
				table.sort(list)
				print("|cff89cff0[ActionLITE]|r turned off: " .. (#list > 0 and table.concat(list, ", ") or "none"))
				return
			end
			return orig(msg, ...)
		end
	end
end
