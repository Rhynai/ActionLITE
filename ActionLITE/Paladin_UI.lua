local ADDON, AL = ...
local UI_VERSION = "0.17.1"

-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5

-- Dedicated Paladin interface. Only UI text is localized here;
-- internal spell names and profile keys remain unchanged.

local function Text(value)
	if type(value) ~= "table" then return tostring(value or "") end
	local language = AL.GetUILanguage and AL.GetUILanguage() or "en"
	return value[language] or value.en or value.fr or ""
end

local function BuildPaladinUI(page, ui)
	local rotation = AL.rotations and AL.rotations.PALADIN
	if rotation and rotation.NormalizeBuild then rotation.NormalizeBuild(ui.Profile()) end
	local theme = ui.Theme
	local stack = ui.Body(page)
	-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5
	AL.BuildRotationRoleCard(stack, ui, "PALADIN")
	local spellIDs = {}
	for _, entry in ipairs((rotation and rotation.spells) or {}) do
		spellIDs[entry[2]] = entry[1]
	end

	local function SpellIcon(name)
		return ui.SpellIcon(name, spellIDs[name])
	end

	local function Check(card, key, label, spell, help, full, changed)
		return ui.SettingCheck(card, key, {
			label = Text(label),
			icon = spell and SpellIcon(spell) or nil,
			half = not full,
			tooltip = help and { Text(label), Text(help) } or nil,
			onChange = changed or ui.Repaint,
		})
	end

	local function Slider(card, key, label, minimum, maximum, default, suffix, help)
		return ui.Slider(card, {
			profileKey = key,
			label = Text(label), half = true,
			min = minimum, max = maximum, step = maximum <= 5 and 1 or ((default - minimum) % 5 == 0 and 5 or 1), suffix = suffix or "",
			get = function()
                local raw = ui.Profile()[key]
                if issecretvalue and issecretvalue(raw) then return default end
                local value = tonumber(raw)
                if not value or value ~= value or value == math.huge or value == -math.huge then return default end
                return math.max(minimum, math.min(maximum, math.floor(value + 0.5)))
            end,
			set = function(value) ui.Profile()[key] = value end,
			tooltip = help and { Text(label), Text(help) } or nil,
		})
	end

	local function Dropdown(card, key, label, options, default, changed)
		local translated = {}
		for index, option in ipairs(options) do
			translated[index] = { label = Text(option.label), value = option.value }
		end
		return ui.StackDropdown(card, {
			profileKey = key,
			caption = Text(label),
			options = translated,
			get = function()
				local value = ui.Profile()[key]
				if issecretvalue and issecretvalue(value) then return default end
				for _, option in ipairs(translated) do
					if value == option.value then return value end
				end
				return default
			end,
			set = function(value)
				if key ~= "paladinRole" then ui.Profile()[key] = value end
				if changed then changed(value) end
			end,
			onSelect = ui.Repaint,
		})
	end

	local levelingCard = ui.Card(stack, "LEVELING ROTATION", "Original class rotation", { id="levelingCard", build="leveling", group="damage" })
	Check(levelingCard, "leveling", "Leveling Rotation", "Judgement", "Uses the finalized leveling rotation and every learned spell permitted by the settings. Leveling Rotation is the only damage or tank rotation in this release.", true,
		function() rotation.SetBuild("leveling", ui.Profile().leveling == true, ui.Profile()); ui.Repaint() end)

	local burstCard=ui.Card(stack,"BURST",nil,{id="burst",group="burst"})
	local tankTools = ui.Card(stack, "LEVELING TANK TOOLS", "Learned defensive talents", { id="tank-tools", group="survival" })
	Check(tankTools, "holyShield", "Maintain Holy Shield", "Holy Shield",
		"Leveling Tank only. Uses the learned spell with an equipped shield before a nearby pull and on cooldown in melee.", true)
	Slider(tankTools, "holyShieldMinMana", "Holy Shield minimum mana", 0, 100, 10, " %")
	Check(tankTools, "templarsBulwark", "Use Templar's Bulwark", "Templar's Bulwark",
		"Leveling Tank only. Uses the learned emergency absorb at or below its health threshold while Forbearance is absent.", true)
	Slider(tankTools, "templarsBulwarkHP", "Templar's Bulwark at or below health", 5, 80, 35, " %")

	local steel = { 0.72, 0.62, 0.50, 1 }
	local head = ui.Card(stack,
		Text({ en = "PALADIN - LIVE STATUS", fr = "PALADIN - ETAT EN DIRECT", pt = "PALADINO - STATUS AO VIVO", es = "PALADÍN - ESTADO EN VIVO", de = "PALADIN - LIVE-STATUS", zh = "圣骑士 - 实时状态" }),
		Text({ en = "Level 1-60 - interface " .. UI_VERSION, fr = "Niveaux 1-60 - interface " .. UI_VERSION, pt = "Níveis 1-60 - interface " .. UI_VERSION, es = "Niveles 1-60 - interfaz " .. UI_VERSION, de = "Stufe 1-60 - Interface " .. UI_VERSION, zh = "等级 1-60 - 界面 " .. UI_VERSION }), { id="head", group="status", status=true })
	local rowA = ui.BadgeRow(head, 3)
	local rowB = ui.BadgeRow(head, 3)
	local rowC = ui.BadgeRow(head, 3)
	local rowD = ui.BadgeRow(head, 2)
	local badges = {
		level = rowA.badges[1], mana = rowA.badges[2], spells = rowA.badges[3],
		role = rowB.badges[1], seal = rowB.badges[2], aura = rowB.badges[3],
		blessing = rowC.badges[1], enemies = rowC.badges[2], shield = rowC.badges[3],
		aoe = rowD.badges[1], burst = rowD.badges[2],
	}
	ui.Help(head, Text({
		en = "Forever may protect mana, auras and enemy counts in combat. Unknown values remain unknown; they are never converted to zero.",
		fr = "Forever peut proteger le mana, les auras et le nombre d'ennemis en combat. Une valeur inconnue reste inconnue et n'est jamais convertie en zero.",
		pt = "Forever pode proteger mana, auras e contagem de inimigos em combate. Valores desconhecidos continuam desconhecidos; nunca são convertidos em zero.",
		es = "Forever puede proteger el maná, las auras y el número de enemigos en combate. Los valores desconocidos siguen desconocidos; nunca se convierten en cero.",
		de = "Forever kann Mana, Auren und Gegnerzahl im Kampf schützen. Unbekannte Werte bleiben unbekannt; sie werden nie zu null.",
		zh = "Forever 可能在战斗中保护法力、光环和敌人数量。未知数值保持未知，绝不会被转换为零。",
	}), { justify = "CENTER" })

	local preparation = ui.Card(stack,
		Text({ en = "BLESSINGS, AURAS & SEALS", fr = "BENEDICTIONS, AURAS ET SCEAUX", pt = "BÊNÇÃOS, AURAS E SELOS", es = "BENDICIONES, AURAS Y SELLOS", de = "SEGEN, AUREN & SIEGEL", zh = "祝福、光环和圣印" }), nil, { id="preparation", group="preparation" })
	Check(preparation, "buffs",
		{ en = "Maintain selected preparation", fr = "Maintenir la preparation choisie", pt = "Manter a preparação escolhida", es = "Mantener la preparación elegida", de = "Gewählte Vorbereitung halten", zh = "维持所选准备" },
		"Blessing of Might",
		{ en = "Maintains the selected blessing, aura, tank threat buff and seal.", fr = "Maintient la benediction, l'aura, le buff de menace Tank et le sceau selectionnes.", pt = "Mantém a bênção, a aura, o buff de ameaça de tanque e o selo escolhidos.", es = "Mantiene la bendición, el aura, el beneficio de amenaza de tanque y el sello elegidos.", de = "Hält den gewählten Segen, die Aura, den Tank-Bedrohungsbuff und das Siegel aufrecht.", zh = "维持所选的祝福、光环、坦克仇恨增益和圣印。" }, true)
	Dropdown(preparation, "blessingMode",
		{ en = "Preferred blessing", fr = "Benediction preferee", pt = "Bênção preferida", es = "Bendición preferida", de = "Bevorzugter Segen", zh = "首选祝福" }, {
			{ label = { en = "Automatic by role", fr = "Automatique selon le role", pt = "Automático pela função", es = "Automático según el rol", de = "Automatisch nach Rolle", zh = "按职责自动" }, value = "AUTO" },
			{ label = "Blessing of Might", value = "MIGHT" },
			{ label = "Blessing of Wisdom", value = "WISDOM" },
			{ label = "Blessing of Kings", value = "KINGS" },
		}, "AUTO")
	Dropdown(preparation, "auraMode",
		{ en = "Preferred aura", fr = "Aura preferee", pt = "Aura preferida", es = "Aura preferida", de = "Bevorzugte Aura", zh = "首选光环" }, {
			{ label = { en = "Automatic by role", fr = "Automatique selon le role", pt = "Automático pela função", es = "Automático según el rol", de = "Automatisch nach Rolle", zh = "按职责自动" }, value = "AUTO" },
			{ label = "Retribution Aura", value = "RETRIBUTION" },
			{ label = "Devotion Aura", value = "DEVOTION" },
			{ label = "Concentration Aura", value = "CONCENTRATION" },
		}, "AUTO")
	Dropdown(preparation, "seal",
		{ en = "Preferred seal", fr = "Sceau prefere", pt = "Selo preferido", es = "Sello preferido", de = "Bevorzugtes Siegel", zh = "首选圣印" }, {
			{ label = { en = "Automatic by role and weapon", fr = "Automatique selon le role et l'arme", pt = "Automático pela função e arma", es = "Automático según rol y arma", de = "Automatisch nach Rolle und Waffe", zh = "按职责和武器自动" }, value = "AUTO" },
			{ label = "Seal of Command", value = "COMMAND" },
			{ label = "Seal of Righteousness", value = "RIGHTEOUSNESS" },
			{ label = "Seal of Light", value = "LIGHT" },
			{ label = "Seal of Wisdom", value = "WISDOM" },
			{ label = "Seal of Fury", value = "FURY" },
		}, "AUTO")
	ui.Help(preparation, Text({
		en = "Protection Auto prefers learned Seal of Fury. Righteous Fury remains a separate threat buff.",
		fr = "En Protection, Auto prefere Seal of Fury appris. Righteous Fury reste un buff de menace distinct.",
		pt = "Em Proteção, Auto prefere Seal of Fury aprendido. Righteous Fury continua como um buff de ameaça separado.",
		es = "En Protección, Auto prefiere Seal of Fury aprendido. Righteous Fury sigue siendo un beneficio de amenaza separado.",
		de = "Schutz-Auto bevorzugt das erlernte Seal of Fury. Righteous Fury bleibt ein eigener Bedrohungsbuff.",
		zh = "防护自动模式优先使用已学会的 Seal of Fury。Righteous Fury 仍是独立的仇恨增益。",
	}))
	Check(preparation, "tankRighteousFury", "Righteous Fury", "Righteous Fury",
		{ en = "Leveling Tank only. Maintains the level-10 threat buff whenever it is learned. Its live mana cost includes Legacy's free-cast effect.", fr = "Tank de progression uniquement. Maintient le buff de menace de niveau 10 lorsqu'il est appris.", pt = "Somente Tanque de progressão. Mantém o buff de ameaça de nível 10 quando aprendido.", es = "Solo Tanque de progresión. Mantiene el beneficio de amenaza de nivel 10 cuando está aprendido.", de = "Nur Level-Tank. Hält den Bedrohungsbuff ab Stufe 10 aufrecht, sobald er erlernt ist.", zh = "仅限升级坦克。学会后维持10级可用的仇恨增益。" }, true)

	local offense = ui.Card(stack,
		Text({ en = "OFFENSIVE PRIORITY", fr = "PRIORITE OFFENSIVE", pt = "PRIORIDADE OFENSIVA", es = "PRIORIDAD OFENSIVA", de = "OFFENSIVPRIORITÄT", zh = "进攻优先级" }), nil, { id="offense", group="damage" })
	Check(offense, "holyShock", "Use Holy Shock", "Holy Shock", "Leveling: uses learned Holy Shock when its normal priority, range and mana requirements are met.")
	Slider(offense, "holyShockMinMana", "Holy Shock minimum mana", 0, 100, 10, " %")
	Check(offense, "hammerOfWrath", "Use Hammer of Wrath", "Hammer of Wrath", "Leveling: casts when target health is at or below 20%, the spell is learned and ready, and mana meets the configured minimum. Movement is allowed only when the learned spell reports an instant cast from Champion of the Light.")
	Slider(offense, "hammerOfWrathMinMana", "Hammer of Wrath minimum mana", 0, 100, 10, " %")
	Check(offense, "holystrike", "Holy Strike", "Holy Strike",
		{ en = "Main melee strike when learned, ready and affordable.", fr = "Attaque de melee principale lorsqu'elle est apprise, disponible et abordable.", pt = "Golpe corpo a corpo principal quando aprendido, pronto e com mana suficiente.", es = "Golpe cuerpo a cuerpo principal cuando está aprendido, listo y es asequible.", de = "Hauptangriff im Nahkampf, wenn erlernt, bereit und bezahlbar.", zh = "已学会、可用且资源足够时的主要近战攻击。" })
	Check(offense, "judgement", "Judgement", "Judgement",
		{ en = "Used as a ranged opener and on cooldown while a seal is active.", fr = "Utilise comme ouverture a distance puis des qu'il est disponible avec un sceau actif.", pt = "Usado como abertura à distância e sempre que disponível com um selo ativo.", es = "Se usa como apertura a distancia y en cuanto está disponible con un sello activo.", de = "Als Fernkampf-Opener und sofort bei Bereitschaft genutzt, solange ein Siegel aktiv ist.", zh = "用作远程起手，并在圣印激活时冷却就绪即使用。" })
	Slider(offense, "holyStrikeMinMana",
		{ en = "Holy Strike minimum mana", fr = "Mana minimum Holy Strike", pt = "Mana mínima Holy Strike", es = "Maná mínimo Holy Strike", de = "Holy Strike Mindest-Mana", zh = "Holy Strike 最低法力" }, 0, 100, 10, " %")
	Slider(offense, "judgementMinMana",
		{ en = "Judgement minimum mana", fr = "Mana minimum Judgement", pt = "Mana mínima Judgement", es = "Maná mínimo Judgement", de = "Judgement Mindest-Mana", zh = "Judgement 最低法力" }, 0, 100, 15, " %")
	Slider(offense, "judgementMinTargetHP",
		{ en = "Judgement minimum target health", fr = "Vie cible minimum pour Judgement", pt = "Vida mínima do alvo para Judgement", es = "Vida mínima del objetivo para Judgement", de = "Judgement Mindest-Zielgesundheit", zh = "Judgement 目标最低生命值" }, 0, 100, 20, " %")
	Check(offense, "exorcism",
		{ en = "Exorcism against undead/demons", fr = "Exorcism sur morts-vivants/demons", pt = "Exorcism contra mortos-vivos/demônios", es = "Exorcism contra no-muertos/demonios", de = "Exorcism gegen Untote/Dämonen", zh = "对亡灵/恶魔使用 Exorcism" }, "Exorcism")
	Slider(offense, "exorcismMinMana",
		{ en = "Exorcism minimum mana", fr = "Mana minimum Exorcism", pt = "Mana mínima Exorcism", es = "Maná mínimo Exorcism", de = "Exorcism Mindest-Mana", zh = "Exorcism 最低法力" }, 0, 100, 25, " %")
	Slider(offense, "exorcismMinTargetHP",
		{ en = "Exorcism minimum target health", fr = "Vie cible minimum pour Exorcism", pt = "Vida mínima do alvo para Exorcism", es = "Vida mínima del objetivo para Exorcism", de = "Exorcism Mindest-Zielgesundheit", zh = "Exorcism 目标最低生命值" }, 0, 100, 25, " %")


	local aoe = ui.Card(stack,
		Text({ en = "AREA DAMAGE", fr = "AOE ET BURST", pt = "AOE E BURST", es = "AOE Y BURST", de = "AOE & BURST", zh = "AOE 和爆发" }), nil, { id="aoe", group="aoe" })
	Check(aoe, "aoe", { en = "Enable AoE mode", fr = "Activer le mode AoE", pt = "Ativar modo AoE", es = "Activar modo AoE", de = "AoE-Modus aktivieren", zh = "启用 AoE 模式" }, nil,
		{ en = "Allows Consecration only after the enemy threshold is confirmed.", fr = "Autorise Consecration uniquement lorsque le seuil d'ennemis est confirme.", pt = "Permite Consecration apenas após confirmar o limite de inimigos.", es = "Permite Consecration solo tras confirmar el umbral de enemigos.", de = "Erlaubt Consecration erst, wenn die Gegnerschwelle bestätigt ist.", zh = "仅在确认敌人数量阈值后才允许 Consecration。" })
	Check(aoe, "consecration", "Consecration", "Consecration")
	Check(aoe, "hammerOfTheRighteous", "Use Hammer of the Righteous", "Hammer of the Righteous",
		"Leveling Rotation, AoE On only. Uses this attack when learned, in melee and the engaged-enemy threshold is met.")
	Slider(aoe, "hammerOfTheRighteousMinMana", "Hammer of the Righteous minimum mana", 0, 100, 10, " %")
	Check(aoe, "holyWrath", "Use Holy Wrath", "Holy Wrath",
		"Leveling Rotation, AoE On only. Requires a learned rank, an undead or demon target, the engaged-enemy threshold, sufficient mana and a stationary player.")
	Slider(aoe, "holyWrathMinMana", "Holy Wrath minimum mana", 0, 100, 35, " %")
	Slider(aoe, "aoeMinEnemies",
		{ en = "Minimum enemies", fr = "Ennemis minimum", pt = "Mínimo de inimigos", es = "Mínimo de enemigos", de = "Mindestanzahl Gegner", zh = "最少敌人数" }, 2, 5, 2, "")
	Slider(aoe, "consecrationMinMana",
		{ en = "DPS Consecration minimum mana", fr = "Mana minimum Consecration DPS", pt = "Mana mínima Consecration DPS", es = "Maná mínimo Consecration DPS", de = "DPS-Consecration Mindest-Mana", zh = "DPS Consecration 最低法力" }, 0, 100, 35, " %")
	Slider(aoe, "tankConsecrationMinMana",
		{ en = "Tank Consecration minimum mana", fr = "Mana minimum Consecration Tank", pt = "Mana mínima Consecration Tanque", es = "Maná mínimo Consecration Tanque", de = "Tank-Consecration Mindest-Mana", zh = "坦克 Consecration 最低法力" }, 0, 100, 20, " %")
	Slider(burstCard, "burstMinTargetHP",
		{ en = "Burst minimum target health", fr = "Vie cible minimum pour Burst", pt = "Vida mínima do alvo para Burst", es = "Vida mínima del objetivo para Burst", de = "Burst Mindest-Zielgesundheit", zh = "爆发目标最低生命值" }, 0, 100, 40, " %")
	Check(burstCard, "divineFavor", "Use Divine Favor", "Divine Favor",
		"Leveling Rotation with Burst On. Prepares a guaranteed critical Holy Shock when learned, enabled, ready, in range and above the Holy Shock mana threshold. The Burst target-health slider controls activation.", true)
	Check(burstCard, "swiftJudgement", "Use Swift Judgement", "Swift Judgement",
		"Leveling Rotation with Burst On. Uses the learned instant seal release with an active seal and its own cooldown.", true)
	ui.Help(aoe, Text({
		en = "If the enemy count is protected, Consecration is withheld instead of being guessed on a single target.",
		fr = "Si le nombre d'ennemis est protege, Consecration est retenu au lieu d'etre suppose sur une cible unique.",
		pt = "Se a contagem de inimigos estiver protegida, Consecration é retido em vez de ser presumido em um alvo único.",
		es = "Si el número de enemigos está protegido, Consecration se retiene en lugar de suponerse sobre un objetivo único.",
		de = "Ist die Gegnerzahl geschützt, wird Consecration zurückgehalten, statt bei einem Einzelziel geraten zu werden.",
		zh = "如果敌人数量受保护，将暂缓 Consecration，而不是按单体目标猜测。",
	}))

	local healingEngine = ui.Card(stack, "HEALING ROTATION", nil, { id="healing-engine", group="survival" })
	-- Pre-launch Bluepost 03NOV2026 Hotfix v1.1.5
	ui.Help(healingEngine, "Select Heals in Rotation Role. In a five-player dungeon the client must assign the Paladin the Healer role; tick open-world groups to heal a questing party too (raids stay excluded). Automatic heals are expected to cast on focus; mouseover is reserved for manual healing overrides.")
	Slider(healingEngine, "healingInitiateHP", "Initiate healing at HP", 5, 100, 80, " %")
	Slider(healingEngine, "healingEmergencyHP", "Emergency healing", 5, 100, 30, " %")
	Check(healingEngine, "healingOpenWorld", { en = "Also heal in open-world groups (questing duo)", fr = "Soigner aussi en groupe hors donjon (duo de quete)", pt = "Curar também em grupos fora de masmorra", es = "Sanar también en grupos fuera de mazmorra", de = "Auch in Gruppen außerhalb von Dungeons heilen", zh = "在野外小队中也启用治疗" }, nil, nil, true)
	Check(healingEngine, "healingShowName", { en = "Show who to heal on the icon", fr = "Afficher qui soigner sur l'icone", pt = "Mostrar quem curar no ícone", es = "Mostrar a quién sanar en el icono", de = "Zu heilendes Ziel auf dem Symbol zeigen", zh = "在图标上显示治疗对象" }, nil, nil, true)
	Dropdown(healingEngine, "healingAura", "Healing aura", {
		{ label = "Concentration Aura", value = "CONCENTRATION" },
		{ label = "Devotion Aura", value = "DEVOTION" },
		{ label = "Retribution Aura", value = "RETRIBUTION" },
	}, "CONCENTRATION")
	Check(healingEngine, "healingOathOfLight", "Maintain Oath of Light on tank", "Oath of Light",
		"Healing Rotation only. When learned and enabled, maintains the five-minute buff on the group member identified as the tank. Only one Oath target is tracked at a time.", true)
	ui.Help(healingEngine, "Maintains the selected learned aura and Blessing of Kings, using Greater Blessing of Kings when learned. Automatic seal mode prefers Seal of Wisdom, then Seal of Light, before using Judgement above 80% mana. Flash of Light handles routine injuries. Holy Shock and Holy Light are reserved for urgent care, except that a confirmed Infusion of Light enables Holy Light at the normal healing threshold. Light's Vigil is friendly-only and reserved for multiple emergency injuries. Selecting a friendly group member requests the strongest available direct heal.")

	local survival = ui.Card(stack,
		Text({ en = "HEALING & SURVIVAL", fr = "SOINS ET SURVIE", pt = "CURA E SOBREVIVÊNCIA", es = "SANACIÓN Y SUPERVIVENCIA", de = "HEILUNG & ÜBERLEBEN", zh = "治疗和生存" }), nil, { id="survival", group="survival" })

	Check(survival, "oocHeal",
		{ en = "Holy Light out of combat", fr = "Holy Light hors combat", pt = "Holy Light fora de combate", es = "Holy Light fuera de combate", de = "Holy Light außerhalb des Kampfes", zh = "非战斗时使用 Holy Light" }, "Holy Light",
		{ en = "Heal yourself below the selected health threshold. Enabled by default at 80%. Uses the healing mana minimum and the learned spell cost.", fr = "Soignez-vous sous le seuil choisi. Activé par défaut à 80 %. Respecte le mana minimum des soins et le coût du rang appris.", pt = "Cura você abaixo da vida escolhida. Ativado por padrão em 80%. Respeita a mana mínima de cura e o custo do nível aprendido.", es = "Te sana por debajo de la salud elegida. Activado por defecto al 80%. Respeta el maná mínimo de sanación y el coste aprendido.", de = "Heilt dich unter der gewählten Gesundheit. Standardmäßig bei 80% aktiviert. Beachtet Mindestmana und Kosten des erlernten Rangs.", zh = "生命值低于所选阈值时治疗自己。默认启用，阈值为80%。遵循治疗最低法力值和已学等级的消耗。" }, true)
	Slider(survival, "oocHealHP",
		{ en = "Out-of-combat heal below health", fr = "Soins hors combat sous ce niveau de vie", pt = "Curar fora de combate abaixo desta vida", es = "Sanar fuera de combate por debajo de esta salud", de = "Außerhalb des Kampfes unter Gesundheit heilen", zh = "非战斗治疗生命值低于" }, 5, 100, 80, " % HP")
	Check(survival, "emergency",
		{ en = "Enable survival suggestions", fr = "Activer les suggestions de survie", pt = "Ativar sugestões de sobrevivência", es = "Activar sugerencias de supervivencia", de = "Überlebensvorschläge aktivieren", zh = "启用生存建议" }, nil,
		{ en = "Master switch for combat healing, immunities and Lay on Hands. Out-of-combat healing has its own checkbox.", fr = "Interrupteur des soins en combat, immunités et Lay on Hands. Les soins hors combat ont leur propre case.", pt = "Chave para cura em combate, imunidades e Lay on Hands. A cura fora de combate tem sua própria opção.", es = "Interruptor de sanación en combate, inmunidades y Lay on Hands. La sanación fuera de combate tiene su propia opción.", de = "Schalter für Heilung im Kampf, Immunitäten und Lay on Hands. Heilung außerhalb des Kampfes hat eine eigene Option.", zh = "战斗治疗、无敌和 Lay on Hands 的总开关。非战斗治疗有独立开关。" }, true)
	Check(survival, "flashHeal", "Flash of Light", "Flash of Light")
	Slider(survival, "flashHealHP",
		{ en = "Flash of Light health threshold", fr = "Seuil de vie Flash of Light", pt = "Limite de vida Flash of Light", es = "Umbral de vida Flash of Light", de = "Flash of Light Gesundheitsschwelle", zh = "Flash of Light 生命阈值" }, 5, 95, 55, " % HP")
	Check(survival, "holyHeal", "Holy Light", "Holy Light")
	Slider(survival, "holyHealHP",
		{ en = "Holy Light health threshold", fr = "Seuil de vie Holy Light", pt = "Limite de vida Holy Light", es = "Umbral de vida Holy Light", de = "Holy Light Gesundheitsschwelle", zh = "Holy Light 生命阈值" }, 5, 90, 35, " % HP")
	Slider(survival, "healMinMana",
		{ en = "Healing minimum mana", fr = "Mana minimum pour les soins", pt = "Mana mínima para cura", es = "Maná mínimo para sanar", de = "Heilung Mindest-Mana", zh = "治疗最低法力" }, 0, 100, 10, " %")
	Check(survival, "divineProtection", "Divine Protection", "Divine Protection")
	Slider(survival, "divineProtectionHP",
		{ en = "Divine Protection health threshold", fr = "Seuil de vie Divine Protection", pt = "Limite de vida Divine Protection", es = "Umbral de vida Divine Protection", de = "Divine Protection Gesundheitsschwelle", zh = "Divine Protection 生命阈值" }, 5, 80, 30, " % HP")
	Check(survival, "divineShield", "Divine Shield", "Divine Shield",
		{ en = "Leveling DPS only. It is never suggested while the Leveling Tank role is active.", fr = "DPS de progression uniquement. Jamais propose avec le role Tank.", pt = "Somente DPS de progressão. Nunca é sugerido com a função Tanque.", es = "Solo DPS de progresión. Nunca se sugiere con el rol Tanque.", de = "Nur Level-DPS. Bei aktiver Tank-Rolle nie vorgeschlagen.", zh = "仅限升级 DPS。坦克职责激活时绝不会建议。" })
	Slider(survival, "divineShieldHP",
		{ en = "Divine Shield health threshold", fr = "Seuil de vie Divine Shield", pt = "Limite de vida Divine Shield", es = "Umbral de vida Divine Shield", de = "Divine Shield Gesundheitsschwelle", zh = "Divine Shield 生命阈值" }, 5, 60, 18, " % HP")
	Check(survival, "layOnHands", "Lay on Hands", "Lay on Hands")
	Slider(survival, "layOnHandsHP",
		{ en = "Lay on Hands health threshold", fr = "Seuil de vie Lay on Hands", pt = "Limite de vida Lay on Hands", es = "Umbral de vida Lay on Hands", de = "Lay on Hands Gesundheitsschwelle", zh = "Lay on Hands 生命阈值" }, 1, 50, 10, " % HP")

	local utility = ui.Card(stack,
		Text({ en = "CONTROL & RECOVERY", fr = "CONTROLE ET RECUPERATION", pt = "CONTROLE E RECUPERAÇÃO", es = "CONTROL Y RECUPERACIÓN", de = "KONTROLLE & ERHOLUNG", zh = "控制和恢复" }), nil, { id="utility", group="survival" })
	Check(utility, "hammer",
		{ en = "Hammer of Justice on casting targets", fr = "Hammer of Justice sur les cibles qui incantent", pt = "Hammer of Justice em alvos conjurando", es = "Hammer of Justice en objetivos lanzando", de = "Hammer of Justice auf zaubernde Ziele", zh = "对施法目标使用 Hammer of Justice" }, "Hammer of Justice")
	Check(utility, "drink", { en = "Drink reminder", fr = "Rappel de boisson", pt = "Lembrete de bebida", es = "Recordatorio de bebida", de = "Trink-Erinnerung", zh = "喝水提醒" })
	Slider(utility, "drinkMana",
		{ en = "Drink at or below mana", fr = "Boire à ce niveau de mana ou en dessous", pt = "Beber com mana igual ou abaixo de", es = "Beber con maná igual o inferior", de = "Trinken bei oder unter Mana", zh = "法力等于或低于此值时喝水" }, 0, 80, 30, " %")
	ui.Help(utility, Text({
		en = "Purify, Blessing of Freedom and Blessing of Protection remain available in the Spells tab, but are not guessed without a readable player debuff.",
		fr = "Purify, Blessing of Freedom et Blessing of Protection restent disponibles dans l'onglet Sorts, mais ne sont pas devines sans debuff joueur lisible.",
		pt = "Purify, Blessing of Freedom e Blessing of Protection continuam disponíveis na aba Feitiços, mas não são presumidos sem um debuff legível no jogador.",
		es = "Purify, Blessing of Freedom y Blessing of Protection siguen disponibles en la pestaña Hechizos, pero no se suponen sin un perjuicio legible en el jugador.",
		de = "Purify, Blessing of Freedom und Blessing of Protection bleiben im Tab Zauber verfügbar, werden aber ohne lesbaren Spieler-Debuff nicht geraten.",
		zh = "Purify、Blessing of Freedom 和 Blessing of Protection 仍可在法术标签页中使用，但无法读取玩家减益时不会猜测使用。",
	}))

	local last = {}
	local function SetBadge(key, value, color)
		if last[key] == value then return end
		last[key] = value
		badges[key]:SetBadge(value, color)
	end

	local function ShortName(value, fallback)
		if not value then return fallback end
		return value:gsub("Seal of ", ""):gsub(" Aura", ""):gsub("Blessing of ", "")
	end

	local function Paint()
		local state = rotation and rotation.GetUIState and ui.State() or {}
		local profile = ui.Profile()
		SetBadge("level", (AL.L and AL.L("LEVEL") or "LEVEL") .. " " .. tostring(state.level or "?"), steel)
		SetBadge("mana", type(state.mana) == "number" and ("MANA " .. math.floor(state.mana + 0.5) .. "%") or "MANA ?",
			type(state.mana) == "number" and theme.gold or (theme.warn or theme.gold))
		SetBadge("spells", tostring(state.knownCount or 0) .. " " .. (AL.L and AL.L("SPELLS"):upper() or "SPELLS"), steel)
		SetBadge("role", profile.healingEngine and "DUNGEON HEAL"
			or state.role == "TANK" and "LEVELING TANK" or "LEVELING DPS",
			state.role == "TANK" and (theme.warn or theme.gold) or theme.ok)
		SetBadge("seal", "SEAL " .. ShortName(state.seal, "?"), state.seal and theme.gold or steel)
		SetBadge("aura", "AURA " .. ShortName(state.aura, "?"), state.aura and theme.gold or steel)
		SetBadge("blessing", "BUFF " .. ShortName(state.blessing, "?"), state.blessing and theme.gold or steel)
		SetBadge("enemies", "ENEMIES " .. tostring(state.enemyCount or "?"), steel)
		local shield = state.hasShield == true and "SHIELD"
			or (state.hasShield == false and "NO SHIELD" or "SHIELD ?")
		SetBadge("shield", shield, state.hasShield == true and theme.ok or steel)
		SetBadge("aoe", profile.aoe and (AL.L and AL.L("AOE_ON") or "AOE ON")
			or (AL.L and AL.L("AOE_OFF") or "AOE OFF"), profile.aoe and theme.ok or theme.textFaint)
		SetBadge("burst", AL.burst and (AL.L and AL.L("BURST_ON") or "BURST ON")
			or (AL.L and AL.L("BURST_OFF") or "BURST OFF"), AL.burst and theme.gold or theme.textFaint)
		rowA:Layout()
		rowB:Layout()
		rowC:Layout()
		rowD:Layout()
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
	AL.RegisterClassUI("PALADIN", BuildPaladinUI, UI_VERSION)
end
if AL.rotations and AL.rotations.PALADIN then
	AL.rotations.PALADIN.uiVersion = UI_VERSION
end
