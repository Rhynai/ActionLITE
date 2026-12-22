local ADDON, AL = ...

-- WarlockExtras (ajout ActionLITE / Hashiru) : Nightfall pour la rotation
-- Leveling. Un proc Shadow Trance rend le prochain Shadow Bolt instantane ; la
-- rotation Leveling de base ne le surveille pas. On le detecte par ce que le
-- client laisse lire (surbrillance du bouton, buff lisible) et on place Shadow
-- Bolt en tete tant que le proc est la. Jamais devine : sans signal lisible,
-- la rotation de base decide seule.

if AL.playerClass ~= "WARLOCK" then return end

local X = {}
AL.WarlockExtras = X

local SHADOW_TRANCE = 17941
local SHADOW_BOLT_FALLBACK = 686

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function Readable(v) return v ~= nil and not Secret(v) end

local function ShadowBoltID()
	local ref = AL.rangeSpellRefs and AL.rangeSpellRefs["Shadow Bolt"]
	local id = ref and ref.id
	if Readable(id) and type(id) == "number" then return id end
	return SHADOW_BOLT_FALLBACK
end

-- Create Healthstone (ajout Hashiru) : hors combat, sans cible hostile, quand le sac
-- ne contient aucune Healthstone (tous rangs, avec ou sans talent) et qu'il reste
-- au moins un Soul Shard. Sac illisible ou nombre inconnu : rien n'est propose.
local HEALTHSTONE_IDS = {
	5512, 19004, 19005, -- Minor
	5511, 19006, 19007, -- Lesser
	5509, 19008, 19009, -- Healthstone
	5510, 19010, 19011, -- Greater
	9421, 19012, 19013, -- Major
}
local healthstoneLock = 0

local STONE_SET = {}
for _, id in ipairs(HEALTHSTONE_IDS) do STONE_SET[id] = true end
function AL.IsHealthstoneItem(id) return Readable(id) and STONE_SET[id] == true end

local lastStones -- dernier nombre lisible (le sac peut devenir illisible en combat)
local useLockUntil = 0 -- Healthstone : recharge de 2 min apres usage
local USE_LOCK = 120

local function HealthstoneCount()
	local reader = GetItemCount or (C_Item and C_Item.GetItemCount)
	if type(reader) ~= "function" then return nil end
	local total = 0
	for _, id in ipairs(HEALTHSTONE_IDS) do
		local ok, n = pcall(reader, id)
		if not ok or not Readable(n) or type(n) ~= "number" or n < 0 then return nil end
		total = total + n
	end
	-- une pierre disparue en combat = utilisee : verrou de recharge
	if lastStones and total < lastStones and AL.SafeBoolean and AL.SafeBoolean(UnitAffectingCombat, "player") == true then
		useLockUntil = GetTime() + USE_LOCK
	end
	lastStones = total
	return total
end
X.HealthstoneCount = HealthstoneCount

local function ShardCount(mod)
	if not mod or type(mod.SoulShardCount) ~= "function" then return nil end
	local ok, n = pcall(mod.SoulShardCount)
	if ok and Readable(n) and type(n) == "number" then return n end
end

function X.WantHealthstone(s, inCombat, hostile, mod)
	if inCombat or hostile or type(s) ~= "table" or s.healthstone == false then return false end
	if not (AL.known and AL.known["Create Healthstone"]) then return false end
	if GetTime() < healthstoneLock then return false end
	local okC, casting = pcall(UnitCastingInfo, "player")
	if not okC or (casting ~= nil and (Secret(casting) or casting)) then return false end
	local stones = HealthstoneCount()
	if stones ~= 0 then return false end
	local shards = ShardCount(mod)
	return shards ~= nil and shards >= 1
end

-- Use Healthstone (ajout Hashiru) : en combat, sous le seuil de vie. La vie est
-- masquee en combat sur Forever : on ne la lit pas, on laisse le client choisir
-- l'icone par courbe de couleur (meme mecanisme que Shoot/Life Tap et les soins
-- Priest/Druid de 1.1.7). Deux couches : Healthstone sous le seuil, sinon la
-- suggestion normale. Sac/recharge inconnus : rien n'est propose.
local USE = "Use Healthstone"
X.USE = USE
AL.IconOverrides = AL.IconOverrides or {}
AL.IconOverrides[USE] = function()
	local reader = GetItemCount or (C_Item and C_Item.GetItemCount)
	local iconOf = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
	if type(reader) == "function" and type(iconOf) == "function" then
		for i = #HEALTHSTONE_IDS, 1, -1 do
			local id = HEALTHSTONE_IDS[i]
			local ok, n = pcall(reader, id)
			if ok and Readable(n) and type(n) == "number" and n > 0 then
				local okI, icon = pcall(iconOf, id)
				if okI and Readable(icon) and icon then return icon end
			end
		end
	end
	return "Interface\\Icons\\INV_Stone_04"
end

local function HaveStone()
	local n = HealthstoneCount()
	if n ~= nil then return n > 0 end
	return lastStones ~= nil and lastStones > 0
end

local function StoneOnCooldown()
	if GetTime() < useLockUntil then return true end
	local reader = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
	if type(reader) ~= "function" then return false end
	for _, id in ipairs(HEALTHSTONE_IDS) do
		local ok, start, duration = pcall(reader, id)
		if ok and Readable(start) and Readable(duration) and type(start) == "number" and type(duration) == "number"
			and start > 0 and duration > 2 then
			return true
		end
	end
	return false
end

local function PlayerBusy()
	local ok, name = pcall(UnitCastingInfo, "player")
	if not ok or (name ~= nil and (Secret(name) or name)) then return true end
	ok, name = pcall(UnitChannelInfo, "player")
	if not ok or (name ~= nil and (Secret(name) or name)) then return true end
	return false
end

function X.CanUseHealthstone(s, inCombat)
	if not inCombat or type(s) ~= "table" or s.useHealthstone == false then return false end
	return HaveStone() and not StoneOnCooldown() and not PlayerBusy()
end

local hsPlan
function X.HealthstonePlan(s, spell, reason, basePlan)
	local pct = math.max(5, math.min(90, tonumber(s.healthstoneHP) or 35))
	local cut = AL.ResourceThresholdCut and AL.ResourceThresholdCut(pct, false) or pct / 100
	local below = { kind = "health", unit = "player", low = 0, high = cut }
	local above = { kind = "health", unit = "player", low = cut, high = 2 }
	below.key = "health:0:" .. tostring(cut)
	above.key = "health:" .. tostring(cut) .. ":2"
	local plan = { at = GetTime(), rows = {}, masks = {}, spells = {}, source = "Healthstone health threshold" }
	plan.rows[1] = { spell = USE, reason = "health below " .. pct .. "%", masks = { below } }
	if basePlan and type(basePlan.rows) == "table" then
		for _, row in ipairs(basePlan.rows) do
			local masks = { above }
			for _, m in ipairs(row.masks or {}) do masks[#masks + 1] = m end
			if #masks > 4 then return nil end -- 4 couches max par icone
			plan.rows[#plan.rows + 1] = { spell = row.spell, reason = row.reason, idle = row.idle, masks = masks }
		end
	else
		plan.rows[2] = { spell = spell, reason = reason, idle = spell == nil, masks = { above } }
	end
	for _, row in ipairs(plan.rows) do
		for _, m in ipairs(row.masks) do
			m.key = m.key or (m.kind .. ":" .. tostring(m.low) .. ":" .. tostring(m.high))
			plan.masks[m.key] = m
		end
		if row.spell then plan.spells[row.spell] = true end
	end
	plan.baseSpell, plan.baseReason = spell, reason
	return plan
end

local function HsPct(s) return math.max(5, math.min(90, tonumber(s.healthstoneHP) or 35)) end

-- Couches de vie (ajout Hashiru). Sur Forever la vie du joueur est masquee en
-- combat ; la rotation Leveling a pourtant des seuils de vie (Life Tap, Drain Life,
-- Health Funnel, Hellfire, Healthstone). On appelle la rotation une fois par
-- tranche de vie (valeur d'echantillon), puis chaque resultat devient une couche
-- dont l'opacite est decidee par le client via la courbe de couleur. Lua ne voit
-- jamais la vraie valeur. Les plans de mana existants sont combines (masques ET).
local function Cut(p)
	return AL.ResourceThresholdCut and AL.ResourceThresholdCut(p, false) or p / 100
end

-- Mode groupe (ajout Hashiru) : en donjon un soigneur rend la vie, donc Life Tap
-- part plus tot (mana sous lifeTapPartyMana) et plus bas en vie (au-dessus de
-- lifeTapPartyMinHP) ; Drain Life ne sert plus qu'en dessous de ce plancher.
function X.InGroup()
	local ok, g = pcall(IsInGroup)
	return ok and Readable(g) and g == true or false
end
function AL.WarlockTapSettings(s)
	local mana = tonumber(s.lifeTapMana) or 25
	local minHP = tonumber(s.lifeTapMinHP) or 60
	local drain = tonumber(s.drainLifeHP) or 70
	local ooc = 80
	if s.lifeTapParty ~= false and X.InGroup() then
		mana = math.max(mana, tonumber(s.lifeTapPartyMana) or 70)
		minHP = tonumber(s.lifeTapPartyMinHP) or 40
		drain = math.min(drain, minHP)
		ooc = minHP
		return mana, minHP, drain, ooc, " (party)"
	end
	return mana, minHP, drain, ooc, ""
end

function X.HealthBands(s, inCombat)
	local tapMana, tapMinHP, drainHP, oocHP = AL.WarlockTapSettings(s)
	local raw = {
		tapMinHP, drainHP, oocHP,
		tonumber(s.healthFunnelMinPlayerHP) or 60, tonumber(s.hellfireMinHP) or 70,
	}
	if X.CanUseHealthstone(s, inCombat) then raw[#raw + 1] = HsPct(s) end
	table.sort(raw)
	local edges, last = { 0 }, 0
	for _, p in ipairs(raw) do
		if p > last and p < 100 then edges[#edges + 1] = p; last = p end
	end
	edges[#edges + 1] = 100
	local bands = {}
	for i = 1, #edges - 1 do
		local lo, hi = edges[i], edges[i + 1]
		bands[i] = { lo = lo, hi = hi, sample = (lo + hi) / 2,
			low = lo == 0 and 0 or Cut(lo), high = hi >= 100 and 2 or Cut(hi) }
	end
	return bands
end

local function WithHealth(sample, fn, ...)
	local real = AL.HealthPercent
	AL.HealthPercent = function(unit, ...)
		if unit == "player" then return sample end
		return real(unit, ...)
	end
	local res = { pcall(fn, ...) }
	AL.HealthPercent = real
	if not res[1] then error(res[2], 0) end
	return res[2], res[3]
end

function X.HealthLayers(s, inCombat, hostile, inner, basePlanFn, ...)
	local bands = X.HealthBands(s, inCombat)
	local useStone = X.CanUseHealthstone(s, inCombat)
	local results = {}
	for i, b in ipairs(bands) do
		local spell, reason, plan
		if useStone and b.sample < HsPct(s) then
			spell, reason = USE, "health below " .. HsPct(s) .. "%"
		else
			spell, reason = WithHealth(b.sample, inner, s, inCombat, hostile, ...)
			plan = basePlanFn and basePlanFn(spell, reason) or nil
		end
		results[i] = { spell = spell, reason = reason, plan = plan, band = b }
	end
	local top = results[#results]
	local same = true
	for _, r in ipairs(results) do
		if r.spell ~= top.spell or r.reason ~= top.reason or r.plan or top.plan then same = false break end
	end
	if same then return nil, top.spell, top.reason end
	-- fusion des tranches voisines identiques (sans plan de mana)
	local merged = {}
	for _, r in ipairs(results) do
		local prev = merged[#merged]
		if prev and not prev.plan and not r.plan and prev.spell == r.spell and prev.reason == r.reason then
			prev.high = r.band.high
		else
			merged[#merged + 1] = { spell = r.spell, reason = r.reason, plan = r.plan, low = r.band.low, high = r.band.high }
		end
	end
	local plan = { at = GetTime(), rows = {}, masks = {}, spells = {}, source = "health layers" }
	for _, m in ipairs(merged) do
		local hm = { kind = "health", unit = "player", low = m.low, high = m.high }
		hm.key = "health:" .. tostring(m.low) .. ":" .. tostring(m.high)
		if m.plan and type(m.plan.rows) == "table" then
			for _, row in ipairs(m.plan.rows) do
				local masks = { hm }
				for _, mk in ipairs(row.masks or {}) do masks[#masks + 1] = mk end
				if #masks > 4 then return nil, top.spell, top.reason end
				plan.rows[#plan.rows + 1] = { spell = row.spell, reason = row.reason, idle = row.idle, masks = masks }
			end
		else
			plan.rows[#plan.rows + 1] = { spell = m.spell, reason = m.reason, idle = m.spell == nil, masks = { hm } }
		end
	end
	for _, row in ipairs(plan.rows) do
		for _, mk in ipairs(row.masks) do
			mk.key = mk.key or (mk.kind .. ":" .. tostring(mk.low) .. ":" .. tostring(mk.high))
			plan.masks[mk.key] = mk
		end
		if row.spell then plan.spells[row.spell] = true end
	end
	-- l'icone de base, la surbrillance et la touche suivent la tranche pleine vie
	plan.baseSpell, plan.baseReason = top.spell, top.reason
	X.lastHealthLayers = plan
	return plan, top.spell, top.reason
end


-- Searing/Demonic Brand (ajout Hashiru). Searing Pain pose un debuff a 2/4/6 charges ;
-- les coups du familier qui declenchent le brand (autos et Lash of Pain) arrivent en
-- degats d'ombre (ecole 32) sur la cible et en consomment une ; les coups physiques
-- (ecole 1) n'y touchent pas (vu sur 4 captures, combat contre l'ours : 9 charges). Les auras de la cible sont masquees en combat, mais restent
-- lisibles en combat :
--   SPELL_UPDATE_COOLDOWN 1293696 = brand pose/rafraichi
--   SPELL_UPDATE_COOLDOWN 1293697 = une charge consommee (degats bonus)
--   UNIT_AURA cible : presence des cles updated/removed (valeurs masquees)
--   Lash of Pain (7814, ou nom "Lash of Pain") = sort du familier qui consomme
--   (le mana du familier n'est PLUS un signal : Soothing Kiss et la regen en
--   depensent/rendent sans toucher au brand)
--   UNIT_COMBAT cible ecole 32 = coup d'ombre (proc du brand / Lash of Pain)
-- Charge consommee = 1293697, ou (sort du familier ou coup d'ombre) + aura modifiee
-- dans la meme image ; "removed" = brand fini. Secours : 10 s.
local BRAND_TALENT, BRAND_AURA, BRAND_PROC, LASH_OF_PAIN = 1293695, 1293696, 1293697, 7814
local BRAND_DURATION = 10
local B = { stacks = 0, expires = 0, guid = nil, seen = false }
X.Brand, AL.BrandWatch = B, B

-- cle de la cible : GUID lisible, sinon "secret" (donjons : identite masquee).
-- Avec "secret", le changement de cible remet l'etat a zero (on ne peut pas
-- savoir si on revient sur le meme mob).
local function TargetGUIDX()
	local ok, g = pcall(UnitGUID, "target")
	if not ok then return nil end
	if Secret(g) then return "secret" end
	if type(g) == "string" and g ~= "" then return g end
end
local function Has(v) return (issecretvalue ~= nil and issecretvalue(v)) or v ~= nil end

function B.MaxStacks()
	local s = AL.S and AL.S()
	local n = s and tonumber(s.brandStacks) or 2
	return math.max(1, math.min(6, math.floor(n)))
end
-- on a un etat pour la cible actuelle (sinon : rien de su, la rotation decide)
function B.Known()
	return B.guid ~= nil and B.guid == TargetGUIDX()
end
function B.Active()
	return B.Known() and B.stacks > 0 and GetTime() < B.expires
end
function B.TalentKnown()
	if B.seen then return true end
	local ok, v = pcall(IsPlayerSpell, BRAND_TALENT)
	return ok and Readable(v) and v == true
end

local lashNames = {}
function B.IsLash(id)
	if lashNames[id] ~= nil then return lashNames[id] end
	local ok, n = pcall(AL.SpellName, id)
	n = ok and Readable(n) and type(n) == "string" and ((AL.englishNames and AL.englishNames[n]) or n) or nil
	lashNames[id] = n == "Lash of Pain"
	return lashNames[id]
end

local frameFlags
local function Flag(key)
	local now = GetTime()
	if not frameFlags or frameFlags.at ~= now then
		if frameFlags then B.Process() end
		frameFlags = { at = now }
	end
	frameFlags[key] = true
end
function B.Process()
	local f = frameFlags
	frameFlags = nil
	if not f then return end
	if f.apply then
		B.stacks, B.expires, B.guid, B.seen = B.MaxStacks(), GetTime() + BRAND_DURATION, TargetGUIDX(), true
		if AL.Log then AL.Log("combat", "debug", "Brand applied: " .. B.stacks .. " stacks") end
		return
	end
	if not B.Active() then return end
	local lash = f.lash or (B.lastLash ~= nil and GetTime() - B.lastLash <= 0.3)
	local consumed = f.proc or ((lash or f.shadowHit) and (f.updated or f.removed))
	if not consumed then return end
	if f.removed and not f.added then B.stacks = 0 else B.stacks = B.stacks - 1 end
	if B.stacks <= 0 then B.stacks = 0 end
	if AL.Log then AL.Log("combat", "debug", "Brand stack used: " .. B.stacks .. " left") end
end

local brandFrame = CreateFrame("Frame")
for _, ev in ipairs({ "SPELL_UPDATE_COOLDOWN", "UNIT_AURA", "UNIT_COMBAT", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_ENABLED" }) do
	pcall(brandFrame.RegisterEvent, brandFrame, ev)
end
brandFrame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5)
	if event == "SPELL_UPDATE_COOLDOWN" then
		if not Readable(a1) then return end
		if a1 == BRAND_AURA then Flag("apply")
		elseif a1 == BRAND_PROC then Flag("proc")
		elseif a1 == LASH_OF_PAIN or B.IsLash(a1) then B.lastLash = GetTime(); Flag("lash") end
	elseif event == "UNIT_AURA" then
		if a1 ~= "target" or type(a2) ~= "table" then return end
		local ok = pcall(function()
			if Has(a2.updatedAuraInstanceIDs) then Flag("updated") end
			if Has(a2.removedAuraInstanceIDs) then Flag("removed") end
			if Has(a2.addedAuras) then Flag("added") end
		end)
	elseif event == "UNIT_COMBAT" then
		if a1 == "target" and Readable(a5) and a5 == 32 and Readable(a2) and a2 == "WOUND" then Flag("shadowHit") end
	elseif event == "PLAYER_TARGET_CHANGED" then
		B.Process()
		if B.guid == "secret" then B.stacks, B.guid = 0, nil end
	elseif event == "PLAYER_REGEN_ENABLED" then
		B.Process(); B.stacks, B.guid = 0, nil
	end
end)
brandFrame:SetScript("OnUpdate", function()
	if frameFlags and frameFlags.at ~= GetTime() then B.Process() end
end)

-- Searing Pain pour le brand : appele par la chaine Leveling (Warlock.lua)
function B.Wanted(s, casting)
	if type(s) ~= "table" or s.demoBrand == false then return false end
	if not B.TalentKnown() then return false end
	if not (AL.Ok and AL.Ok("Searing Pain")) then return false end
	local okP, pet = pcall(UnitExists, "pet")
	if not okP or not Readable(pet) or pet ~= true then return false end
	if casting == "Searing Pain" then return false end
	-- ajout Hashiru : rafraichir AVANT la chute (le temps de lancer + le trajet de
	-- Searing Pain), et sur la derniere charge, au lieu d'attendre qu'il tombe
	if B.Known() and B.Active() then
		local lead = math.max(0, math.min(6, tonumber(s.brandRefreshSec) or 2.5))
		local left = B.expires - GetTime()
		if left > lead and B.stacks > 1 then return false end
	end
	return true
end

local glowing = {}
local consumedAt = 0

-- true = proc vu ; nil = rien de lisible
function X.NightfallUp()
	local id = ShadowBoltID()
	local api = C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed
	if type(api) == "function" then
		local ok, v = pcall(api, id)
		if ok and Readable(v) and v then return true, "glow" end
	end
	if glowing[id] then return true, "glow event" end
	-- juste apres un Shadow Bolt, le proc est consomme : pas de buff garde en cache
	if GetTime() - consumedAt < 1.5 then return nil end
	local auraApi = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
	if type(auraApi) == "function" then
		local ok, d = pcall(auraApi, SHADOW_TRANCE)
		if ok and d ~= nil and not Secret(d) then return true, "buff" end
	end
	if AL.HasBuff then
		local ok, up = pcall(AL.HasBuff, "player", "Shadow Trance")
		if ok and up == true then return true, "buff" end
	end
	return nil
end

local function CastingShadowBolt()
	local ok, name = pcall(UnitCastingInfo, "player")
	if not ok or not Readable(name) or type(name) ~= "string" then return false end
	return ((AL.englishNames and AL.englishNames[name]) or name) == "Shadow Bolt"
end

local function Wrap()
	local mod = AL.rotations and AL.rotations.WARLOCK
	if not mod or mod.nightfallWrapped or type(mod.NextSpell) ~= "function" then return false end
	mod.nightfallWrapped = true
	mod.defaults = mod.defaults or {}
	if mod.defaults.nightfallProc == nil then mod.defaults.nightfallProc = true end
	if mod.defaults.healthstone == nil then mod.defaults.healthstone = true end
	if mod.defaults.useHealthstone == nil then mod.defaults.useHealthstone = true end
	if mod.defaults.healthstoneHP == nil then mod.defaults.healthstoneHP = 35 end
	if mod.defaults.lifeTapMinHP == nil then mod.defaults.lifeTapMinHP = 60 end
	if mod.defaults.drainLifeHP == nil then mod.defaults.drainLifeHP = 70 end
	if mod.defaults.drainLifeSustain == nil then mod.defaults.drainLifeSustain = true end
	if mod.defaults.brandStacks == nil then mod.defaults.brandStacks = 2 end
	if mod.defaults.brandRefreshSec == nil then mod.defaults.brandRefreshSec = 2.5 end
	if mod.defaults.lifeTapParty == nil then mod.defaults.lifeTapParty = true end
	if mod.defaults.lifeTapPartyMana == nil then mod.defaults.lifeTapPartyMana = 70 end
	if mod.defaults.lifeTapPartyMinHP == nil then mod.defaults.lifeTapPartyMinHP = 40 end
	if mod.defaults.demoBrand == nil then mod.defaults.demoBrand = true end
	local base = mod.NextSpell
	local basePlanFn = mod.SecretVisualPlan
	mod.SecretVisualPlan = function(spell, reason)
		local p = hsPlan
		if p and GetTime() - p.at <= 0.3 and spell == p.baseSpell and reason == p.baseReason then return p end
		if basePlanFn then return basePlanFn(spell, reason) end
	end
	local function Inner(s, inCombat, hostile, ...)
		-- hors combat : buffs et familier de la rotation d'abord, puis la Healthstone
		if not inCombat and not hostile then
			local spell, reason = base(s, inCombat, hostile, ...)
			if spell then return spell, reason end
			if X.WantHealthstone(s, inCombat, hostile, mod) then
				return "Create Healthstone", "no Healthstone in bags"
			end
			return spell, reason
		end
		if inCombat and hostile and type(s) == "table" and s.nightfallProc ~= false
			and AL.known and AL.known["Shadow Bolt"] and s.shadowBolt ~= false
			and not CastingShadowBolt() then
			local up, how = X.NightfallUp()
			if up then return "Shadow Bolt", "Nightfall: instant Shadow Bolt (" .. how .. ")" end
		end
		-- Leveling : Searing Pain (brand) est la 1re etape de la chaine dans Warlock.lua
		return base(s, inCombat, hostile, ...)
	end
	mod.NextSpell = function(s, inCombat, hostile, ...)
		hsPlan = nil
		local leveling = type(s) == "table" and (not mod.NormalizeBuild or mod.NormalizeBuild(s) == "leveling")
		local realHP = AL.HealthPercent
		local hp = realHP and realHP("player")
		if leveling and hp == nil and type(s) == "table" then
			-- vie masquee : on echantillonne la rotation par tranche de vie
			local plan, spell, reason = X.HealthLayers(s, inCombat, hostile, Inner, basePlanFn, ...)
			if plan then hsPlan = plan end
			return spell, reason
		end
		local spell, reason = Inner(s, inCombat, hostile, ...)
		if not X.CanUseHealthstone(s, inCombat) then return spell, reason end
		if hp ~= nil then
			if hp < HsPct(s) then return USE, "health below " .. HsPct(s) .. "%" end
			return spell, reason
		end
		-- constructions de talents : couche Healthstone seule
		local basePlan = basePlanFn and basePlanFn(spell, reason)
		hsPlan = X.HealthstonePlan(s, spell, reason, basePlan)
		return spell, reason
	end
	return true
end

local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW")
pcall(events.RegisterEvent, events, "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE")
pcall(events.RegisterEvent, events, "PLAYER_REGEN_ENABLED")
pcall(events.RegisterEvent, events, "PLAYER_LOGIN")
if not pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player") then
	pcall(events.RegisterEvent, events, "UNIT_SPELLCAST_SUCCEEDED")
end
events:SetScript("OnEvent", function(_, event, a1, _, a3)
	if event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" then
		if Readable(a1) then glowing[a1] = true end
	elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
		if Readable(a1) then glowing[a1] = nil end
	elseif event == "PLAYER_REGEN_ENABLED" then
		wipe(glowing)
	elseif event == "PLAYER_LOGIN" then
		Wrap()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		if a1 == "player" and Readable(a3) then
			local okN, n = pcall(AL.SpellName, a3)
			n = okN and Readable(n) and type(n) == "string" and ((AL.englishNames and AL.englishNames[n]) or n) or nil
			-- le sac se met a jour juste apres : ne pas reproposer entre-temps
			if n == "Create Healthstone" then healthstoneLock = GetTime() + 2
			elseif n and n:find("Healthstone", 1, true) then
				useLockUntil = GetTime() + USE_LOCK
				if lastStones and lastStones > 0 then lastStones = lastStones - 1 end
			end
		end
		if a1 == "player" and Readable(a3) and a3 == ShadowBoltID() then
			consumedAt = GetTime()
			glowing[a3] = nil
		end
	end
end)
Wrap()
X.Wrap = Wrap
