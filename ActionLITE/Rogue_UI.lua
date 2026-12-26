local ADDON, AL = ...
-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5
local UI_VERSION = "0.16.5"

-- Dedicated Rogue interface. Every key written here is read directly
-- by rotation\Rogue.lua; no combat priorities are duplicated in the UI.

local function Text(value)
	if type(value) ~= "table" then return tostring(value or "") end
	local language = AL.GetUILanguage and AL.GetUILanguage() or "en"
	return value[language] or value.en or value.fr or ""
end

local function BuildRogueUI(page, ui)
	local rotation = AL.rotations and AL.rotations.ROGUE
	if rotation and rotation.NormalizeBuild then rotation.NormalizeBuild(ui.Profile()) end
	if rotation and rotation.EnsurePoisonIcons then rotation.EnsurePoisonIcons(ui.Profile()) end
	local theme = ui.Theme
	local stack = ui.Body(page)
	-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5
	AL.BuildRotationRoleCard(stack, ui, "ROGUE")
	local spellIDs = {}
	for _, entry in ipairs((rotation and rotation.spells) or {}) do
		spellIDs[entry[2]] = entry[1]
	end

	local function SpellIcon(name)
		if spellIDs[name] == 0 and AL.IconFor then return AL.IconFor(name, ui.Profile()) end
		return ui.SpellIcon(name, spellIDs[name])
	end
	local function Check(card, key, label, spell, help, full)
		return ui.SettingCheck(card, key, {
			label = Text(label),
			icon = spell and SpellIcon(spell) or nil,
			half = not full,
			tooltip = help and { Text(label), Text(help) } or nil,
			onChange = function()
				if key == "leveling" then rotation.SetBuild(key, true, ui.Profile()) end
				ui.Repaint()
			end,
		})
	end
	local function Slider(card, key, label, minimum, maximum, default, suffix, help)
		return ui.Slider(card, {
			profileKey = key,
			label = Text(label), half = true,
			min = minimum, max = maximum, step = 1, suffix = suffix or "",
			get = function() return tonumber(ui.Profile()[key]) or default end,
			set = function(value) ui.Profile()[key] = value end,
			tooltip = help and { Text(label), Text(help) } or nil,
		})
	end
	local function ComboSlider(card, key, label, default, help)
		return Slider(card, key, label, 1, 5, default, "", help)
	end
	local function Dropdown(card, key, label, options, default)
		local translated = {}
		for index, option in ipairs(options) do
			translated[index] = { label = Text(option.label), value = option.value }
		end
		return ui.StackDropdown(card, {
			profileKey = key,
			caption = Text(label),
			options = translated,
			get = function() return ui.Profile()[key] or default end,
			set = function(value) ui.Profile()[key] = value end,
			onSelect = function()
				if (key == "mainHandPoison" or key == "offHandPoison") and AL.Say then
					AL.Say("Poison selection changed: update the corresponding poison macro to the selected item.")
				end
				ui.Repaint()
			end,
		})
	end

	local steel = { 0.72, 0.62, 0.50, 1 }
	local levelingCard = ui.Card(stack, "LEVELING ROTATION", "Original class rotation", { id="levelingCard", build="leveling", group="damage" })
	Check(levelingCard, "leveling", "Leveling Rotation", "Sinister Strike", "Uses the finalized leveling rotation with every learned baseline and talent ability that is supported by the class settings. This is the only damage rotation in this release.", true)

	-- ajout Hashiru : rotation Subtlety de Fear, reactivable a la main (test).
	local sub = ui.Card(stack, "SUBTLETY (TEST)", "Opt-in Sub rotation", { id="subtletyOptIn", group="damage" })
	ui.SettingCheck(sub, "subtletyOptIn", {
		label = "Use Subtlety rotation", icon = SpellIcon("Hemorrhage"), half = false,
		tooltip = { "Use Subtlety rotation", "Switches from Leveling to Fear's withheld Subtlety rotation: Hemorrhage, Ghostly Strike into Garrote, Rupture, Death Mark, Slice and Dice, Premeditation and Shank at 0-3 points. Untick, or tick Leveling Rotation, to go back." },
		onChange = function()
			local profile = ui.Profile()
			rotation.SetBuild("subtletyOptIn", profile.subtletyOptIn == true, profile)
			ui.Repaint()
		end,
	})
	ComboSlider(sub, "subtletyDeathMarkCP", "Death Mark combo points", 4,
		"Minimum combo points for Death Mark. The Forever guide uses 4+.")
	ComboSlider(sub, "subtletyRuptureCP", "Rupture combo points", 3,
		"Minimum combo points to apply Rupture when it is missing.")
	Slider(sub, "subtletyDeathMarkHP", "Death Mark: target above", 0, 100, 50, " % HP",
		"Death Mark stores damage for six seconds, so skip it on targets about to die.")
	Slider(sub, "subtletyRuptureHP", "Rupture: target above", 0, 100, 50, " % HP",
		"Skip Rupture on targets that will die before it ticks out.")
	Check(sub, "subtletySndLast", "Slice and Dice after bleeds", "Slice and Dice",
		"On: Slice and Dice only once Rupture and Death Mark are handled (Forever guide). Off: Fear's original order, Slice and Dice first. Untick Slice and Dice in Finishers to drop it entirely.")
	Check(sub, "subtletyPremeditation", "Premeditation", "Premeditation",
		"Used in Stealth, and on cooldown in combat when the game confirms it is usable, with 3 or fewer combo points.")
	Check(sub, "subtletyGhostlyStrike", "Ghostly Strike into Garrote", "Ghostly Strike",
		"Ghostly Strike on cooldown, followed by Garrote (2 points with Initiative) when the game allows it.")
	Check(sub, "subtletyHemorrhage", "Hemorrhage builder", "Hemorrhage", "Main combo point builder.")

	local head = ui.Card(stack,
		Text({ en = "ROGUE - DPS LEVELING", fr = "VOLEUR - PROGRESSION DPS", pt = "LADINO - PROGRESSÃO DPS", es = "PÍCARO - PROGRESIÓN DPS", de = "SCHURKE - DPS-LEVELN", zh = "潜行者 - 输出升级" }),
		Text({ en = "Level 1-60 - interface " .. UI_VERSION, fr = "Niveaux 1-60 - interface " .. UI_VERSION, pt = "Níveis 1-60 - interface " .. UI_VERSION, es = "Niveles 1-60 - interfaz " .. UI_VERSION, de = "Stufe 1-60 - Interface " .. UI_VERSION, zh = "等级 1-60 - 界面 " .. UI_VERSION }), { id="head", group="status", status=true })
	local rowA = ui.BadgeRow(head, 3)
	local rowB = ui.BadgeRow(head, 3)
	local rowC = ui.BadgeRow(head, 2)
	local badges = {
		level = rowA.badges[1], energy = rowA.badges[2], combo = rowA.badges[3],
		spells = rowB.badges[1], aoe = rowB.badges[2], burst = rowB.badges[3],
		stealth = rowC.badges[1], weapon = rowC.badges[2],
	}
	ui.Help(head, Text({
		en = "Forever may protect energy and combo points. ActionLITE uses readable values first, then cast and combat-log inference without treating unknown values as zero.",
		fr = "Forever peut proteger l'energie et les points de combo. ActionLITE utilise d'abord les valeurs lisibles, puis une inference des lancers et du journal de combat sans assimiler l'inconnu a zero.",
		pt = "Forever pode proteger a energia e os pontos de combo. O ActionLITE usa primeiro os valores legíveis, depois a inferência de lançamentos e do registro de combate, sem tratar o desconhecido como zero.",
		es = "Forever puede proteger la energía y los puntos de combo. ActionLITE usa primero los valores legibles y luego la inferencia de lanzamientos y del registro de combate, sin tratar lo desconocido como cero.",
		de = "Forever kann Energie und Combopunkte schützen. ActionLITE nutzt zuerst lesbare Werte, dann Ableitungen aus Zaubern und Kampflog, ohne Unbekanntes als null zu werten.",
		zh = "Forever 可能会保护能量和连击点。ActionLITE 优先使用可读数值，然后根据施法和战斗日志推断，不会把未知值当作零。",
	}), { justify = "CENTER" })

	local opening = ui.Card(stack,
		Text({ en = "STEALTH & OPENING", fr = "FURTIVITE ET OUVERTURE", pt = "FURTIVIDADE E ABERTURA", es = "SIGILO Y APERTURA", de = "STEALTH & ERÖFFNUNG", zh = "潜行与起手" }), nil, { id="opening", group="preparation" })
	Check(opening, "stealth",
		{ en = "Suggest entering Stealth", fr = "Proposer le passage en Stealth", pt = "Sugerir entrar em Stealth", es = "Sugerir entrar en Stealth", de = "Stealth vorschlagen", zh = "建议进入 Stealth" }, "Stealth",
		{ en = "Suggest Stealth outside combat when a hostile target is within approximately 10 yards. Manual Stealth is still detected when this option is off." })
	Check(opening, "pickPocket", "Pick Pocket humanoids first", "Pick Pocket",
		"Stealthed and out of combat, on a humanoid NPC in range: suggests Pick Pocket once, and only while you stand still (it can't be cast while moving). Works with a macro such as /cast Pick Pocket then /cast Backstab on the next line. Afterwards the normal opener follows.", true)
	Dropdown(opening, "stealthRangeYards", "Suggest Stealth within", {
		{ label = "10 yards", value = 10 },
		{ label = "15 yards", value = 15 },
		{ label = "20 yards", value = 20 },
	}, 15)
	Dropdown(opening, "openerMode",
		{ en = "Preferred opener", fr = "Ouverture preferee", pt = "Abertura preferida", es = "Apertura preferida", de = "Bevorzugter Eröffner", zh = "首选起手技" }, {
			{ label = { en = "Automatic", fr = "Automatique", pt = "Automático", es = "Automático", de = "Automatisch", zh = "自动" }, value = "AUTO" },
			{ label = "Backstab", value = "BACKSTAB" },
			{ label = "Ambush", value = "AMBUSH" },
			{ label = "Garrote", value = "GARROTE" },
		}, "BACKSTAB")
	ui.Help(opening, "When Stealth setup is enabled, selecting an elite prepares Stealth before the pull; ordinary targets still use the nearby range check. Backstab and Ambush require a dagger and are never attempted with swords. Sword Rogues use Garrote for PvE Stealth openers, and Garrote still requires rear position. Cheap Shot is available only in the separate PvP opener selector.")

	local targeting = ui.Card(stack, "TARGETING", "Optional next-target support", { id="targeting", group="preparation" })
	Check(targeting, "autoTargetOnKill", "Target next enemy after a kill", "Target Next Enemy",
		"Disabled by default. When enabled, ActionLITE recommends the Target Next Enemy macro for 2.5 seconds after the selected hostile dies. It never changes targets while the current enemy is alive.", true)
	ui.Help(targeting, "In the Spells tab, assign a free Universal icon to Target Next Enemy and click Macro. Bind the created macro to the matching ActionLITE reader key. The macro only runs /targetenemy while the current target is dead or missing.")

	local poison = ui.Card(stack, "WEAPON POISONS", "Outside combat only", { id="poisons", group="preparation" })
	local poisonOptions = {
		{ label = "None", value = "NONE" },
		{ label = "Instant Poison", value = "INSTANT" },
		{ label = "Deadly Poison", value = "DEADLY" },
		{ label = "Crippling Poison", value = "CRIPPLING" },
		{ label = "Mind-Numbing Poison", value = "MIND_NUMBING" },
		{ label = "Wound Poison", value = "WOUND" },
	}
	Dropdown(poison, "mainHandPoison", "Main-hand poison", poisonOptions, "NONE")
	Dropdown(poison, "offHandPoison", "Off-hand poison", poisonOptions, "NONE")
	ui.Help(poison, "Bind the two Spells-tab actions to macros with Universal7 Unit1 (main hand) and Universal10 Unit1 (off hand). Example main-hand macro:\n#showtooltip\n/use Instant Poison\n/use 16\nFor off hand, use 17. Replace Instant Poison with the exact localized name and rank of your selected item in your bags.")
	ui.Help(poison, "A missing temporary enchant is reapplied outside combat. Recognized poison IDs can be changed when your selection changes; unknown existing enchants are left untouched so another weapon buff is not overwritten.")

	local pvp = ui.Card(stack, "PVP STEALTH OPENER", "Duels and hostile players", { id="pvp-opener", group="preparation" })
	Dropdown(pvp, "pvpOpenerMode", "Preferred player-target opener", {
		{ label = "Use normal opener", value = "NONE" },
		{ label = "Sap", value = "SAP" },
		{ label = "Backstab", value = "BACKSTAB" },
		{ label = "Cheap Shot", value = "CHEAP_SHOT" },
		{ label = "Ambush", value = "AMBUSH" },
		{ label = "Garrote", value = "GARROTE" },
	}, "NONE")
	ui.Help(pvp, "Against a confirmed attackable player, the selected learned opener takes priority while stealthed, including after a Vanish. Burst abilities are considered even when the Burst button is off. After Vanish succeeds, suggestions wait two seconds.")

	local builders = ui.Card(stack,
		Text({ en = "BUILDERS & PROCS", fr = "GENERATEURS ET PROCS", pt = "GERADORES E PROCS", es = "GENERADORES Y PROCS", de = "AUFBAUER & PROCS", zh = "生成技与触发" }), nil, { id="builders", group="damage" })
	ui.Help(builders, "Energy sliders set the minimum energy before using a builder. The spell must also be affordable.")
	-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5
	ui.Help(builders, "Leveling prefers enabled learned talent builders, then falls back to Sinister Strike. Mutilate requires two confirmed daggers. Backstab remains a Stealth opener because general usability does not prove rear position.")
	Check(builders, "mutilate", "Use Mutilate", "Mutilate",
		"When learned and both equipped weapons are confirmed daggers, use Mutilate as the primary two-point builder.")
	Check(builders, "hemorrhage", "Use Hemorrhage", "Hemorrhage",
		"When learned and usable in melee range, use Hemorrhage ahead of Sinister Strike.")
	Check(builders, "ghostlyStrike", "Use Ghostly Strike", "Ghostly Strike",
		"When learned, ready and usable in melee range, use Ghostly Strike as a cooldown builder.")
	Check(builders, "shank", "Use Shank", "Shank",
		"Learned at level 24 and requires an off-hand weapon. It is used with three or fewer combo points and at most 60 Energy, leaving room for its Energy gain and a possible two-point Boot Knife proc.")
	Slider(builders, "sinisterMinEnergy", "Sinister Strike", 20, 100, 45, " energy",
		{ en = "Minimum energy before suggesting Sinister Strike.", fr = "Energie minimale avant de proposer Sinister Strike.", pt = "Energia mínima antes de sugerir Sinister Strike.", es = "Energía mínima antes de sugerir Sinister Strike.", de = "Minimale Energie, bevor Sinister Strike vorgeschlagen wird.", zh = "建议 Sinister Strike 前所需的最低能量。" })
	Slider(builders, "backstabMinEnergy", "Backstab", 20, 100, 60, " energy",
		{ en = "Minimum energy before suggesting Backstab.", fr = "Energie minimale avant de proposer Backstab.", pt = "Energia mínima antes de sugerir Backstab.", es = "Energía mínima antes de sugerir Backstab.", de = "Minimale Energie, bevor Backstab vorgeschlagen wird.", zh = "建议 Backstab 前所需的最低能量。" })
	Check(builders, "riposte", "Riposte", "Riposte",
		{ en = "Suggested only when the learned talent becomes usable after a parry.", fr = "Propose uniquement lorsque le talent appris devient utilisable apres une parade.", pt = "Sugerido apenas quando o talento aprendido fica utilizável após um aparo.", es = "Solo se sugiere cuando el talento aprendido se vuelve utilizable tras una parada.", de = "Wird nur vorgeschlagen, wenn das erlernte Talent nach einer Parade nutzbar wird.", zh = "仅在招架后已学会的天赋变为可用时建议。" })

	local finishers = ui.Card(stack,
		Text({ en = "FINISHERS", fr = "COUPS DE GRACE", pt = "FINALIZADORES", es = "REMATES", de = "FINISHER", zh = "终结技" }), nil, { id="finishers", group="damage" })
	Check(finishers, "snd", "Slice and Dice", "Slice and Dice",
		{ en = "Only while its player buff is absent. Leveling uses exactly one combo point. Slice and Dice is a player buff, not an enemy debuff." })
	ui.Help(finishers, "Slice and Dice is used at exactly one combo point and only while its player buff is missing.")
	Check(finishers, "eviscerateAtCap", "Eviscerate at 5 points", "Eviscerate",
		"At five combo points, use Eviscerate whatever the target's health, since extra points would be wasted. Below five points, Eviscerate still waits for 50% target health.")
	Check(finishers, "deathMark", "Death Mark", "Death Mark",
		"When learned, uses five combo points on rare, elite, rare-elite, or world-boss targets above 50% health so its delayed six-second damage can finish. Other targets keep the normal Eviscerate rules.")

	Check(finishers, "rupture", "Rupture", "Rupture",
		{ en = "Optional leveling fallback for durable targets when Eviscerate is unavailable." })
	ComboSlider(finishers, "ruptureMinCP",
		{ en = "Rupture combo points", fr = "Points de combo Rupture", pt = "Pontos de combo Rupture", es = "Puntos de combo Rupture", de = "Combopunkte für Rupture", zh = "Rupture 连击点" }, 4)


	Check(finishers, "expose", "Expose Armor", "Expose Armor",
		{ en = "Disabled by default because it consumes combo points and may conflict with group armor reductions.", fr = "Desactive par defaut car il consomme les points de combo et peut entrer en conflit avec les reductions d'armure du groupe.", pt = "Desativado por padrão, pois consome pontos de combo e pode conflitar com as reduções de armadura do grupo.", es = "Desactivado por defecto porque consume puntos de combo y puede entrar en conflicto con las reducciones de armadura del grupo.", de = "Standardmäßig aus, da es Combopunkte verbraucht und mit Rüstungsreduzierungen der Gruppe kollidieren kann.", zh = "默认关闭，因为它会消耗连击点，且可能与队伍的护甲削弱效果冲突。" })
	ComboSlider(finishers, "exposeMinCP",
		{ en = "Expose Armor combo points", fr = "Points de combo Expose Armor", pt = "Pontos de combo Expose Armor", es = "Puntos de combo Expose Armor", de = "Combopunkte für Expose Armor", zh = "Expose Armor 连击点" }, 4)


	ui.Divider(finishers)
	ui.Help(finishers, "Eviscerate is used at or below 50% target health, with 1+ points on normal targets or five on rare/elite targets. At five combo points Eviscerate is used at any target health (Eviscerate at 5 points); with that option off, Sinister Strike continues above 50%.")
	ui.Help(finishers, "Optional Rupture and Expose Armor require Eviscerate to be unavailable or disabled, the selected combo-point minimum, and no active matching debuff.")

	local control = ui.Card(stack,
		Text({ en = "CONTROL & SURVIVAL", fr = "CONTROLE ET SURVIE", pt = "CONTROLE E SOBREVIVÊNCIA", es = "CONTROL Y SUPERVIVENCIA", de = "KONTROLLE & ÜBERLEBEN", zh = "控制与生存" }), nil, { id="control", group="survival" })
	Check(control, "kick", "Kick", "Kick",
		{ en = "Highest-priority interrupt when the target is casting.", fr = "Interruption prioritaire lorsque la cible incante.", pt = "Interrupção prioritária quando o alvo está conjurando.", es = "Interrupción prioritaria cuando el objetivo está lanzando.", de = "Unterbrechung mit höchster Priorität, wenn das Ziel zaubert.", zh = "目标施法时最优先的打断。" })
	Check(control, "kidney", "Kidney Shot", "Kidney Shot",
		{ en = "Fallback control when Kick cannot be used.", fr = "Controle de secours lorsque Kick ne peut pas etre utilise.", pt = "Controle de reserva quando Kick não pode ser usado.", es = "Control de respaldo cuando no se puede usar Kick.", de = "Ersatzkontrolle, wenn Kick nicht nutzbar ist.", zh = "无法使用 Kick 时的备用控制。" })
	ComboSlider(control, "kidneyMinCP",
		{ en = "Kidney Shot combo points", fr = "Points de combo Kidney Shot", pt = "Pontos de combo Kidney Shot", es = "Puntos de combo Kidney Shot", de = "Combopunkte für Kidney Shot", zh = "Kidney Shot 连击点" }, 3)
	Check(control, "gouge", "Gouge", "Gouge",
		{ en = "Creates a short recovery window when player health is low.", fr = "Cree une courte fenetre de recuperation lorsque la vie du joueur est basse.", pt = "Cria uma curta janela de recuperação quando a vida do jogador está baixa.", es = "Crea una breve ventana de recuperación cuando la salud del jugador es baja.", de = "Verschafft dir eine kurze Erholungspause, wenn deine Gesundheit niedrig ist.", zh = "玩家生命值低时创造短暂的恢复窗口。" })
	Slider(control, "gougeHP",
		{ en = "Gouge health threshold", fr = "Seuil de vie Gouge", pt = "Limite de vida Gouge", es = "Umbral de salud Gouge", de = "Gesundheitsschwelle für Gouge", zh = "Gouge 生命值阈值" }, 5, 95, 50, " % HP")
	Check(control, "evasion", "Evasion", "Evasion",
		{ en = "Defensive cooldown for dangerous melee pressure.", fr = "Temps de recharge defensif contre une forte pression de melee.", pt = "Recarga defensiva contra forte pressão corpo a corpo.", es = "Reutilización defensiva contra una fuerte presión cuerpo a cuerpo.", de = "Defensiver Cooldown gegen gefährlichen Nahkampfdruck.", zh = "应对危险近战压力的防御冷却技能。" })
	Slider(control, "evasionHP",
		{ en = "Evasion health threshold", fr = "Seuil de vie Evasion", pt = "Limite de vida Evasion", es = "Umbral de salud Evasion", de = "Gesundheitsschwelle für Evasion", zh = "Evasion 生命值阈值" }, 5, 90, 35, " % HP")
	Check(control, "escapeArtist", "Escape Artist", "Escape Artist",
		"Use the learned Gnome racial only when a root or snare is positively detected through the client loss-of-control state or a recent localized rooted error.")
	Check(control, "vanish", "Vanish", "Vanish",
		{ en = "Optional emergency escape. Disabled by default to avoid spending the cooldown automatically.", fr = "Fuite d'urgence optionnelle. Desactivee par defaut pour ne pas depenser automatiquement le temps de recharge.", pt = "Fuga de emergência opcional. Desativada por padrão para não gastar a recarga automaticamente.", es = "Huida de emergencia opcional. Desactivada por defecto para no gastar la reutilización automáticamente.", de = "Optionale Notflucht. Standardmäßig aus, damit der Cooldown nicht automatisch verbraucht wird.", zh = "可选的紧急脱离。默认关闭，以免自动消耗冷却时间。" })
	Slider(control, "vanishHP",
		{ en = "Vanish health threshold", fr = "Seuil de vie Vanish", pt = "Limite de vida Vanish", es = "Umbral de salud Vanish", de = "Gesundheitsschwelle für Vanish", zh = "Vanish 生命值阈值" }, 5, 80, 20, " % HP")

	ui.Help(control, "Health thresholds include equality: Evasion at or below its slider, Gouge/Vanish at or below theirs. The spell must be learned, enabled and ready.")

	local aoe = ui.Card(stack,
		Text({ en = "AREA DAMAGE", fr = "AOE ET BURST", pt = "AOE E BURST", es = "AOE Y BURST", de = "AOE & BURST", zh = "AOE 与爆发" }), nil, { id="aoe", group="aoe" })
	Check(aoe, "aoe",
		{ en = "Enable AoE mode", fr = "Activer le mode AoE", pt = "Ativar modo AoE", es = "Activar modo AoE", de = "AoE-Modus aktivieren", zh = "启用 AoE 模式" })
	Slider(aoe, "aoeMinEnemies",
		{ en = "Minimum enemies", fr = "Ennemis minimum", pt = "Mínimo de inimigos", es = "Enemigos mínimos", de = "Mindestanzahl Gegner", zh = "最少敌人数" }, 2, 5, 2, "")
	Check(aoe, "bladeFlurry", "Blade Flurry", "Blade Flurry",
		{ en = "AoE use requires AoE On and the selected confirmed melee enemy count, independent of the Burst health slider. Burst On may also use it against a target above the Burst health threshold." })
	local burstLimits=ui.Card(stack,"BURST LIMITS",nil,{id="burst-limits",group="burst"})
	Check(burstLimits, "eureka", "Use Eureka!", "Eureka!",
		"Uses the learned Gnome racial with Burst On (and during PvP burst), after a hostile melee target is confirmed and the Burst target-health threshold passes.")
	Slider(burstLimits, "burstMinTargetHP",
		{ en = "Burst minimum target health", fr = "Vie cible minimum pour Burst", pt = "Vida mínima do alvo para Burst", es = "Salud mínima del objetivo para Burst", de = "Min. Zielgesundheit für Burst", zh = "Burst 最低目标生命值" }, 0, 100, 40, " %")
	ui.Help(aoe, Text({
		en = "AoE requires a confirmed melee enemy count at or above the slider. An unavailable count does not meet the minimum. Manual Burst remains independent; its target-health slider applies even when HP is protected.",
		fr = "AoE exige un nombre confirme d'ennemis en melee atteignant le seuil. Un nombre inconnu ne suffit pas. Burst manuel reste independant et respecte son seuil de vie cible, meme protegee.",
		pt = "AoE exige uma contagem confirmada de inimigos corpo a corpo que alcance o limite. Uma contagem indisponível não é suficiente. Burst manual é independente e respeita o limite de vida do alvo, mesmo protegida.",
		es = "AoE requiere una cantidad confirmada de enemigos cuerpo a cuerpo que alcance el umbral. Una cantidad desconocida no cumple el mínimo. Burst manual es independiente y respeta el umbral de salud del objetivo, incluso protegida.",
		de = "AoE erfordert eine bestätigte Anzahl von Gegnern in Nahkampfreichweite ab dem Schiebereglerwert. Eine unbekannte Anzahl reicht nicht aus. Manueller Burst bleibt unabhängig und beachtet die Zielgesundheitsschwelle auch bei geschützten Werten.",
		zh = "AoE 需要确认近战敌人数达到滑块阈值。未知数量不能满足最低要求。手动 Burst 独立启用，并在生命值受保护时仍遵守目标生命值阈值。",
	}))

	local last = {}
	local function SetBadge(key, value, color)
		if last[key] == value then return end
		last[key] = value
		badges[key]:SetBadge(value, color)
	end

	local function Paint()
		local state = rotation and rotation.GetUIState and ui.State() or {}
		local profile = ui.Profile()
		SetBadge("level", AL.L("LEVEL") .. " " .. tostring(state.level or "?"), steel)
		if type(state.energy) == "number" then
			SetBadge("energy", "ENERGY " .. tostring(state.energy), theme.gold)
		else
			SetBadge("energy", "ENERGY ?", theme.warn or theme.gold)
		end
		if type(state.combo) == "number" then
			SetBadge("combo", "CP " .. tostring(state.combo) .. "/5", theme.gold)
		else
			SetBadge("combo", "CP ?/5", theme.warn or theme.gold)
		end
		SetBadge("spells", tostring(state.knownCount or 0) .. " " .. AL.L("SPELLS"):upper(), steel)
		SetBadge("aoe", profile.aoe and AL.L("AOE_ON") or AL.L("AOE_OFF"),
			profile.aoe and theme.ok or theme.textFaint)
		SetBadge("burst", AL.burst and AL.L("BURST_ON") or AL.L("BURST_OFF"),
			AL.burst and theme.gold or theme.textFaint)
		SetBadge("stealth", state.stealthed and "STEALTH" or "VISIBLE",
			state.stealthed and theme.ok or theme.textFaint)
		local weapon = state.mainHandDagger == true and "DAGGER"
			or (state.mainHandDagger == false and "NON-DAGGER" or "WEAPON ?")
		SetBadge("weapon", weapon, state.mainHandDagger == true and theme.ok or steel)
		rowA:Layout()
		rowB:Layout()
		rowC:Layout()
	end

	ui.Paint(Paint)
	Paint()
	local elapsed = 0
	page:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed < 0.20 then return end
		elapsed = 0
		Paint()
	end)
end

if AL.RegisterClassUI then
	AL.RegisterClassUI("ROGUE", BuildRogueUI, UI_VERSION)
end
if AL.rotations and AL.rotations.ROGUE then
	AL.rotations.ROGUE.uiVersion = UI_VERSION
end
