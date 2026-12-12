-- TotemRadar :: radar de alcance de tótems para WoW Forever (Interface 16001)
--
-- Cómo funciona (y sus límites, que impone el cliente):
--  * Los tótems propios se leen con GetTotemInfo(slot). Si el cliente los marca
--    como "secretos" (restricciones de combate) se conserva el último estado leído.
--  * La posición del tótem no existe en la API: se guarda la posición del jugador
--    (UnitPosition) en el instante en que aparece el tótem, que es donde cae.
--  * UnitPosition sólo devuelve coordenadas en el mundo abierto. Dentro de
--    mazmorras/bandas el cliente no da posiciones: el radar muestra temporizadores
--    y, fuera de combate, si tenés el beneficio del tótem (lectura de auras).
--  * El dibujado sólo corre mientras hay tótems activos (o el modo prueba), a 20 Hz.

local ADDON = ...
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

-------------------------------------------------------------------------------
-- Idiomas: los textos del código están en español; EN = traducción al inglés.
-------------------------------------------------------------------------------
local EN = {
	["aros: %d/%d yd · zoom %d"] = "rings: %d/%d yd · zoom %d",
	["Fuera de rango: %s"] = "Out of range: %s",
	["|cff40ff40con efecto|r"] = "|cff40ff40active|r",
	["|cffff4030sin efecto|r"] = "|cffff4030not active|r",
	["Grupo en rango de todos: %d/%d"] = "Party in range of all: %d/%d",
	["Posiciones no disponibles (instancia)."] = "Positions not available (instance).",
	["Sin posición en esta zona.\nSólo temporizadores."] = "No position in this zone.\nTimers only.",
	["Rangos actuales (yardas):"] = "Current ranges (yards):",
	["Bloqueado."] = "Locked.",
	["Desbloqueado: arrastralo."] = "Unlocked: drag it.",
	["Girar con el jugador: "] = "Rotate with player: ",
	["Mostrar grupo: "] = "Show party: ",
	["Aviso al salir de rango: "] = "Out of range warning: ",
	["Sonido: "] = "Sound: ",
	["Mostrar siempre: "] = "Always show: ",
	["Multiplicador de rango: "] = "Range multiplier: ",
	["Uso: /tr range <clave> <yardas>"] = "Usage: /tr range <key> <yards>",
	["Modo prueba: "] = "Test mode: ",
	["Configuración restablecida."] = "Settings reset.",
	["Comandos: /tr (mostrar/ocultar), lock, unlock, rotate, party, warn, sound, always, zoom <yd>, size <px>, alpha <0-1>, mult <x>, range <clave> <yd>, offset <yd>, test, reset. Rueda del ratón = zoom. Esquina de abajo a la derecha = tamaño."] = "Commands: /tr (show/hide), lock, unlock, rotate, party, warn, sound, always, zoom <yd>, size <px>, alpha <0-1>, mult <x>, range <key> <yd>, offset <yd>, test, reset, config, lang <auto|es|en>. Mouse wheel = zoom. Bottom-right corner = size.",
	["Idioma / Language"] = "Language / Idioma",
	["Automático (idioma del juego)"] = "Automatic (game language)",
	["El idioma se aplica al recargar la interfaz. ¿Recargar ahora?"] = "The language applies after reloading the UI. Reload now?",
	["Radar de alcance de tótems. Se muestra solo cuando tenés tótems activos (o con /tr)."] = "Totem range radar. It shows up only while you have active totems (or with /tr).",
	["Bloquear posición"] = "Lock position",
	["Girar con la cámara del jugador"] = "Rotate with the player's camera",
	["Mostrar miembros del grupo"] = "Show party members",
	["Avisar al salir del rango de un tótem de grupo"] = "Warn when leaving a party totem's range",
	["Sonido en el aviso"] = "Sound on warning",
	["Mostrar siempre (aunque no haya tótems)"] = "Always show (even without totems)",
	["Tamaño"] = "Size",
	["Opacidad"] = "Opacity",
	["Zoom (yardas al borde)"] = "Zoom (yards to the edge)",
	["Multiplicador de rango"] = "Range multiplier",
	["Mostrar / ocultar radar"] = "Show / hide radar",
	["Modo prueba"] = "Test mode",
	["Restablecer"] = "Reset",
	["¿Restablecer toda la configuración de TotemRadar?"] = "Reset all TotemRadar settings?",
	["Idioma: %s (se aplica al recargar: /reload)"] = "Language: %s (applies after /reload)",
	["Comandos"] = "Commands",
	["Distancia del tótem al aparecer: %s yd (se aplica a los próximos tótems)."] = "Totem distance when it appears: %s yd (applies to the next totems).",
}
local lang = "es"
local function L(s)
	if lang == "en" then return EN[s] or s end
	return s
end
local function ResolveLang(pref)
	if pref == "es" or pref == "en" then return pref end
	local loc = GetLocale and GetLocale() or "enUS"
	return (loc == "esES" or loc == "esMX") and "es" or "en"
end

local issecret = issecretvalue or function() return false end
local function Plain(v)
	if v == nil or issecret(v) then return nil end
	return v
end

local sqrt, sin, cos, floor, min, max, abs = math.sqrt, math.sin, math.cos, math.floor, math.min, math.max, math.abs
local GetTime, UnitPosition = GetTime, UnitPosition

-------------------------------------------------------------------------------
-- Datos de tótems (clásico). range = radio de efecto en yardas.
-- party = el efecto es un beneficio de grupo (se avisa al salir del rango).
-- Los nombres se resuelven al idioma del cliente desde el spellID del rango 1;
-- el nombre en inglés queda como respaldo.
-------------------------------------------------------------------------------
local FIRE, EARTH, WATER, AIR = 1, 2, 3, 4
local ELEMENT_COLOR = {
	[FIRE]  = { 1.00, 0.45, 0.15 },
	[EARTH] = { 0.75, 0.55, 0.30 },
	[WATER] = { 0.25, 0.60, 1.00 },
	[AIR]   = { 0.70, 0.85, 1.00 },
}

local TOTEMS = {
	{ key = "stoneskin",   id = 8071,  en = "Stoneskin Totem",          range = 30, el = EARTH, party = true,  aura = "Stoneskin" },
	{ key = "earthbind",   id = 2484,  en = "Earthbind Totem",          range = 10, el = EARTH },
	{ key = "stoneclaw",   id = 5730,  en = "Stoneclaw Totem",          range = 8,  el = EARTH },
	{ key = "soe",         id = 8075,  en = "Strength of Earth Totem",  range = 30, el = EARTH, party = true,  aura = "Strength of Earth" },
	{ key = "tremor",      id = 8143,  en = "Tremor Totem",             range = 30, el = EARTH, party = true },
	{ key = "searing",     id = 3599,  en = "Searing Totem",            range = 20, el = FIRE },
	{ key = "firenova",    id = 1535,  en = "Fire Nova Totem",          range = 10, el = FIRE },
	{ key = "magma",       id = 8190,  en = "Magma Totem",              range = 8,  el = FIRE },
	{ key = "frostres",    id = 8181,  en = "Frost Resistance Totem",   range = 30, el = FIRE,  party = true,  aura = "Frost Resistance" },
	{ key = "flametongue", id = 8227,  en = "Flametongue Totem",        range = 30, el = FIRE,  party = true },
	{ key = "healstream",  id = 5394,  en = "Healing Stream Totem",     range = 30, el = WATER, party = true,  aura = "Healing Stream" },
	{ key = "manaspring",  id = 5675,  en = "Mana Spring Totem",        range = 30, el = WATER, party = true,  aura = "Mana Spring" },
	{ key = "fireres",     id = 8184,  en = "Fire Resistance Totem",    range = 30, el = WATER, party = true,  aura = "Fire Resistance" },
	{ key = "poison",      id = 8166,  en = "Poison Cleansing Totem",   range = 30, el = WATER, party = true },
	{ key = "disease",     id = 8170,  en = "Disease Cleansing Totem",  range = 30, el = WATER, party = true },
	{ key = "manatide",    id = 16190, en = "Mana Tide Totem",          range = 30, el = WATER, party = true },
	{ key = "natureres",   id = 10595, en = "Nature Resistance Totem",  range = 30, el = AIR,   party = true,  aura = "Nature Resistance" },
	{ key = "windfury",    id = 8512,  en = "Windfury Totem",           range = 30, el = AIR,   party = true,  aura = "Windfury Totem" },
	{ key = "graceofair",  id = 8835,  en = "Grace of Air Totem",       range = 30, el = AIR,   party = true,  aura = "Grace of Air" },
	{ key = "windwall",    id = 15107, en = "Windwall Totem",           range = 30, el = AIR,   party = true,  aura = "Windwall" },
	{ key = "tranquil",    id = 25908, en = "Tranquil Air Totem",       range = 30, el = AIR,   party = true,  aura = "Tranquil Air" },
	{ key = "grounding",   id = 8177,  en = "Grounding Totem",          range = 0,  el = AIR },
	{ key = "sentry",      id = 6495,  en = "Sentry Totem",             range = 0,  el = AIR },
}
local BY_KEY, BY_NAME = {}, {}

local function BaseName(name)
	if type(name) ~= "string" then return nil end
	-- "Mana Spring Totem IV" -> "Mana Spring Totem"; "Totem X (Rank 3)" -> "Totem X"
	name = name:gsub("%s*%(.-%)%s*$", "")
	name = name:gsub("%s+[IVXL]+$", "")
	return name
end

local function BuildNameIndex()
	wipe(BY_NAME)
	for _, def in ipairs(TOTEMS) do
		BY_KEY[def.key] = def
		BY_NAME[def.en] = def
		local loc = C_Spell and C_Spell.GetSpellName and Plain(C_Spell.GetSpellName(def.id))
		if type(loc) == "string" then
			def.name = loc
			BY_NAME[BaseName(loc)] = def
		else
			def.name = def.en
		end
	end
end

local function MatchTotem(name, spellID)
	spellID = Plain(spellID)
	if spellID and C_Spell and C_Spell.GetSpellName then
		local sn = Plain(C_Spell.GetSpellName(spellID))
		local def = sn and BY_NAME[BaseName(sn)]
		if def then return def end
	end
	name = Plain(name)
	return name and BY_NAME[BaseName(name)] or nil
end

-------------------------------------------------------------------------------
-- Configuración guardada
-------------------------------------------------------------------------------
local DEFAULTS = {
	point = { "CENTER", "CENTER", 320, -80 },
	size = 190,          -- lado del radar en píxeles
	yards = 40,          -- yardas desde el centro hasta el borde
	locked = false,
	rotate = true,       -- girar con la cámara del jugador (arriba = adonde mirás)
	showParty = true,
	warn = true,
	sound = true,
	alwaysShow = false,
	rangeMult = 1.0,
	ranges = {},         -- [key] = yardas (sobrescribe la tabla)
	alpha = 0.95,
	lang = "auto",
	offset = 3,          -- yardas entre el chamán y el tótem que aparece
}
local db

local function CopyDefaults(src, dst)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			CopyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

-------------------------------------------------------------------------------
-- Rangos reales: descripción del hechizo + sets + talento
-------------------------------------------------------------------------------
-- Radio que dice la descripción del hechizo en el juego ("... within 30 yards").
local function TooltipRange(def)
	if not (C_Spell and C_Spell.GetSpellDescription) then return nil end
	local ok, desc = pcall(C_Spell.GetSpellDescription, def.id)
	desc = ok and Plain(desc)
	if type(desc) ~= "string" or desc == "" then return nil end
	for _, pat in ipairs({ "(%d+) yards", "(%d+) yard", "(%d+) yd", "(%d+) yardas", "(%d+) metros", "(%d+) m%f[^%w]" }) do
		local n = tonumber(desc:match(pat))
		if n and n >= 5 and n <= 60 then return n end
	end
end

-- Sets de banda que agrandan los tótems de beneficio (3 piezas: +10 yd).
local SETS = {
	-- The Spiritcaller (sanación): Fuego y Agua
	{ ids = { 280951, 280944, 280950, 280949, 280947, 280945 }, need = 3, add = 10, el = { [1] = true, [3] = true } },
	-- The Spiritcaller's Rage (daño): Aire y Tierra
	{ ids = { 280957, 280956, 280955, 280952, 280954, 280953 }, need = 3, add = 10, el = { [2] = true, [4] = true } },
}
-- Talento que agranda el Tótem de Nexo Terrestre (+1 yd por punto).
local EARTHBIND_TALENTS = { ["earthbound"] = true, ["ligado a la tierra"] = true, ["vinculado a la tierra"] = true }

local bonusByEl = { 0, 0, 0, 0 }   -- yardas extra por elemento (sólo tótems de beneficio)
local earthbindBonus = 0

local function ScanBonuses()
	for i = 1, 4 do bonusByEl[i] = 0 end
	local worn = {}
	for slot = 1, 19 do
		local id = Plain(GetInventoryItemID("player", slot))
		if id then worn[id] = true end
	end
	for _, set in ipairs(SETS) do
		local n = 0
		for _, id in ipairs(set.ids) do if worn[id] then n = n + 1 end end
		if n >= set.need then
			for el in pairs(set.el) do bonusByEl[el] = bonusByEl[el] + set.add end
		end
	end
	earthbindBonus = 0
	if GetNumTalentTabs and GetTalentInfo then
		for tab = 1, (GetNumTalentTabs() or 0) do
			for i = 1, (GetNumTalents and GetNumTalents(tab) or 30) do
				local ok, name, _, _, _, rank = pcall(GetTalentInfo, tab, i)
				name, rank = ok and Plain(name), ok and Plain(rank)
				if type(name) == "string" and EARTHBIND_TALENTS[name:lower()] and rank then earthbindBonus = rank end
			end
		end
	end
	for _, def in ipairs(TOTEMS) do def.tip = TooltipRange(def) end
end

local function RangeOf(def)
	local r = db.ranges[def.key]
	if not r then
		r = def.tip or def.range
		if r > 0 then
			if def.party then r = r + (bonusByEl[def.el] or 0) end
			if def.key == "earthbind" then r = r + earthbindBonus end
		end
	end
	return r * (db.rangeMult or 1)
end

local function Print(msg)
	print("|cff4fc3f7TotemRadar|r: " .. msg)
end

-------------------------------------------------------------------------------
-- Estado
-------------------------------------------------------------------------------
local active = {}        -- [slot] = { def, name, icon, start, dur, a, b, map, inRange }
local testMode = false
local NUM_SLOTS = 4
-- dirección en que aparece cada tótem respecto de adonde mira el chamán (radianes,
-- positivo = hacia la izquierda): 1 fuego, 2 tierra, 3 agua, 4 aire
local SLOT_ANGLE = { math.pi / 4, -math.pi / 4, -3 * math.pi / 4, 3 * math.pi / 4 }

local function PlayerPos()
	local a, b, _, map = UnitPosition("player")
	a, b, map = Plain(a), Plain(b), Plain(map)
	if a and b then return a, b, map end
end

local function UnitPos(unit)
	local a, b, _, map = UnitPosition(unit)
	a, b, map = Plain(a), Plain(b), Plain(map)
	if a and b then return a, b, map end
end

local function AurasReadable()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
		if ok and secret then return false end
	end
	return true
end

-- Respaldo sin posición: ¿tengo el beneficio de este tótem? nil = no se sabe.
local function PlayerHasTotemBuff(def)
	if not def.aura or not AurasReadable() then return nil end
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return nil end
	local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", def.aura, "HELPFUL")
	if not ok then return nil end
	return aura ~= nil
end

-------------------------------------------------------------------------------
-- Interfaz
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame", "TotemRadarFrame", UIParent, "BackdropTemplate")
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()

local radar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
radar:SetPoint("TOP", 0, -4)
radar:SetClipsChildren(true)
radar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
radar:SetBackdropColor(0.03, 0.05, 0.08, 0.82)
radar:SetBackdropBorderColor(0.25, 0.35, 0.45, 1)

local scaleRings = {}
for i = 1, 2 do
	local t = radar:CreateTexture(nil, "BACKGROUND", nil, 1)
	t:SetTexture(MEDIA .. "ring.tga")
	t:SetVertexColor(1, 1, 1, 0.10)
	scaleRings[i] = t
end
local scaleLabel = radar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
scaleLabel:SetPoint("BOTTOMRIGHT", -4, 3)

local playerArrow = radar:CreateTexture(nil, "OVERLAY", nil, 7)
playerArrow:SetTexture("Interface\\Minimap\\MinimapArrow")
playerArrow:SetSize(22, 22)
playerArrow:SetPoint("CENTER")

local noPosText = radar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
noPosText:SetPoint("CENTER", 0, -30)
noPosText:SetWidth(170)
noPosText:SetTextColor(0.8, 0.8, 0.8)
noPosText:Hide()

-- Un juego de piezas por ranura de tótem
local slotArt = {}
for slot = 1, NUM_SLOTS do
	local art = {}
	art.disc = radar:CreateTexture(nil, "BACKGROUND", nil, 2)
	art.disc:SetTexture(MEDIA .. "disc.tga")
	art.ring = radar:CreateTexture(nil, "BORDER")
	art.ring:SetTexture(MEDIA .. "ring.tga")
	art.icon = radar:CreateTexture(nil, "ARTWORK")
	art.icon:SetSize(16, 16)
	art.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	slotArt[slot] = art
end

local partyDots = {}
for i = 1, 4 do
	local d = radar:CreateTexture(nil, "OVERLAY", nil, 5)
	d:SetTexture(MEDIA .. "dot.tga")
	d:SetSize(9, 9)
	d:Hide()
	partyDots[i] = d
end

-- Líneas de texto por tótem
local lines = {}
for slot = 1, NUM_SLOTS do
	local row = CreateFrame("Frame", nil, frame)
	row:SetHeight(16)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(14, 14)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
	row.name:SetJustifyH("LEFT")
	row.info = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.info:SetPoint("RIGHT", -2, 0)
	row.info:SetJustifyH("RIGHT")
	row.name:SetPoint("RIGHT", row.info, "LEFT", -4, 0)
	row:Hide()
	lines[slot] = row
end
local partyLine = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
partyLine:SetJustifyH("LEFT")

-- Aviso central al salir del rango
local alert = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
alert:SetPoint("CENTER", 0, 160)
alert:SetTextColor(1, 0.3, 0.2)
alert:Hide()
local alertToken = 0

local function ShowAlert(text)
	alert:SetText(text)
	alert:Show()
	alertToken = alertToken + 1
	local mine = alertToken
	C_Timer.After(2.5, function() if alertToken == mine then alert:Hide() end end)
	if db.sound then PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

local function Layout()
	local s = db.size
	radar:SetSize(s, s)
	frame:SetWidth(s + 8)
	local y = -(s + 8)
	for slot = 1, NUM_SLOTS do
		local row = lines[slot]
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 4, y - (slot - 1) * 16)
		row:SetPoint("TOPRIGHT", -4, y - (slot - 1) * 16)
	end
	partyLine:ClearAllPoints()
	partyLine:SetPoint("TOPLEFT", 6, y - NUM_SLOTS * 16 - 2)
	frame:SetHeight(s + 8 + NUM_SLOTS * 16 + 20)
	frame:SetAlpha(db.alpha)
	frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	frame:SetBackdropColor(0, 0, 0, 0.55)
	frame:SetBackdropBorderColor(0, 0, 0, 0.9)
	local ppy = (s / 2) / db.yards
	-- aros de escala cada 10 yardas (los dos más útiles: 10 y 20... o 20 y 30)
	local r1, r2 = 10, 20
	if db.yards > 45 then r1, r2 = 20, 40 end
	scaleRings[1]:SetSize(r1 * 2 * ppy, r1 * 2 * ppy); scaleRings[1]:SetPoint("CENTER")
	scaleRings[2]:SetSize(r2 * 2 * ppy, r2 * 2 * ppy); scaleRings[2]:SetPoint("CENTER")
	scaleLabel:SetText((L("aros: %d/%d yd · zoom %d")):format(r1, r2, db.yards))
end

local function SavePoint()
	local p, _, rp, x, y = frame:GetPoint(1)
	db.point = { p, rp, floor(x + 0.5), floor(y + 0.5) }
end

frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePoint() end)
frame:EnableMouseWheel(true)
frame:SetScript("OnMouseWheel", function(_, delta)
	db.yards = max(15, min(80, db.yards - delta * 5))
	Layout()
end)

-- esquina para cambiar el tamaño arrastrando (el radar queda cuadrado)
local grip = CreateFrame("Button", nil, frame)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -1, 1)
grip:SetFrameLevel(frame:GetFrameLevel() + 10)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function(self, button)
	if button ~= "LeftButton" or db.locked then return end
	self:SetScript("OnUpdate", function()
		local x = GetCursorPosition() / frame:GetEffectiveScale()
		local left = frame:GetLeft()
		if not left then return end
		db.size = floor(max(120, min(400, x - left - 8)) + 0.5)
		Layout()
	end)
end)
grip:SetScript("OnMouseUp", function(self)
	self:SetScript("OnUpdate", nil)
	SavePoint()
end)

-------------------------------------------------------------------------------
-- Lectura de tótems
-------------------------------------------------------------------------------
local function ReadTotems()
	for slot = 1, NUM_SLOTS do
		local ok, have, name, start, dur, icon, _, spellID = pcall(GetTotemInfo, slot)
		if ok then
			have, start, dur = Plain(have), Plain(start), Plain(dur)
			if have == nil then
				-- valor secreto: conservar lo que ya sabíamos
			elseif have and start and start > 0 then
				local cur = active[slot]
				if not cur or cur.start ~= start then
					local def = MatchTotem(name, spellID)
					local a, b, map = PlayerPos()
					-- el tótem no cae donde está el chamán: cada elemento aparece a unas yardas,
					-- en su propia dirección respecto de adonde mira (fuego adelante a la izquierda,
					-- tierra adelante a la derecha, agua atrás a la derecha, aire atrás a la izquierda)
					local off = db.offset or 0
					if a and off > 0 and GetPlayerFacing then
						local okF, f = pcall(GetPlayerFacing)
						f = okF and Plain(f)
						if f then
							local ang = f + SLOT_ANGLE[slot]
							a, b = a + off * cos(ang), b + off * sin(ang)
						end
					end
					active[slot] = {
						def = def, name = Plain(name) or (def and def.name) or "?",
						icon = Plain(icon) or (def and C_Spell.GetSpellTexture(def.id)),
						start = start, dur = dur or 0, a = a, b = b, map = map, inRange = true,
					}
				end
			else
				active[slot] = nil
			end
		end
	end
	-- caducados por tiempo (por si el cliente no informa la desaparición)
	local now = GetTime()
	for slot, t in pairs(active) do
		if t.dur and t.dur > 0 and now > t.start + t.dur + 0.5 then active[slot] = nil end
	end
end

local function StartTest()
	local a, b, map = PlayerPos()
	local now = GetTime()
	local picks = { "searing", "soe", "manaspring", "windfury" }
	for slot, key in ipairs(picks) do
		local def = BY_KEY[key]
		active[slot] = { def = def, name = def.name, icon = C_Spell.GetSpellTexture(def.id), start = now, dur = 120,
			a = a and (a + (slot - 2.5) * 4), b = b and (b + (slot % 2) * 5), map = map, inRange = true, test = true }
	end
end

-------------------------------------------------------------------------------
-- Dibujado
-------------------------------------------------------------------------------
local function IsMe(unit)
	local ok, same = pcall(UnitIsUnit, unit, "player")
	return ok and Plain(same) == true
end

local function GroupUnits(out)
	wipe(out)
	if IsInRaid() then
		local mySub
		local n = GetNumGroupMembers()
		for i = 1, n do
			if IsMe("raid" .. i) then mySub = select(3, GetRaidRosterInfo(i)) break end
		end
		if mySub then
			for i = 1, n do
				local u = "raid" .. i
				if select(3, GetRaidRosterInfo(i)) == mySub and not IsMe(u) then out[#out + 1] = u end
			end
		end
	else
		for i = 1, 4 do
			if UnitExists("party" .. i) then out[#out + 1] = "party" .. i end
		end
	end
	return out
end

local units = {}
local curPa, curPb, curCf, curSf, curRotate = 0, 0, 1, 0, true

-- Convierte una posición del mundo a desplazamiento en el radar (yardas).
-- UnitPosition: 1er valor crece hacia el norte, 2º hacia el oeste.
local function ToRadar(a, b)
	local east = -(b - curPb)
	local north = a - curPa
	if curRotate then
		return east * curCf + north * curSf, -east * curSf + north * curCf
	end
	return east, north
end

local function FormatTime(sec)
	if sec >= 60 then return ("%d:%02d"):format(floor(sec / 60), floor(sec % 60)) end
	return ("%ds"):format(floor(sec))
end

local function Redraw()
	local s = db.size
	local ppy = (s / 2) / db.yards
	local pa, pb, pmap = PlayerPos()
	local facing = 0
	if db.rotate and GetPlayerFacing then
		local ok, f = pcall(GetPlayerFacing)
		facing = ok and Plain(f) or 0
	end
	curPa, curPb, curCf, curSf, curRotate = pa or 0, pb or 0, cos(facing), sin(facing), db.rotate
	playerArrow:SetRotation(db.rotate and 0 or facing)

	local now = GetTime()
	local anyPos = false
	for slot = 1, NUM_SLOTS do
		local t, art, row = active[slot], slotArt[slot], lines[slot]
		if t then
			local def = t.def
			local range = def and RangeOf(def) or 0
			local col = def and ELEMENT_COLOR[def.el] or ELEMENT_COLOR[EARTH]
			local hasPos = pa and t.a and t.map == pmap
			local dist
			if hasPos then
				anyPos = true
				local dx, dy = ToRadar(t.a, t.b)
				dist = sqrt((t.a - pa) ^ 2 + (t.b - pb) ^ 2)
				t.inRange = range > 0 and dist <= range
				art.icon:SetTexture(t.icon)
				art.icon:ClearAllPoints(); art.icon:SetPoint("CENTER", radar, "CENTER", dx * ppy, dy * ppy); art.icon:Show()
				if range > 0 then
					local d = range * 2 * ppy
					art.ring:SetSize(d, d); art.ring:ClearAllPoints(); art.ring:SetPoint("CENTER", radar, "CENTER", dx * ppy, dy * ppy)
					art.disc:SetSize(d, d); art.disc:ClearAllPoints(); art.disc:SetPoint("CENTER", radar, "CENTER", dx * ppy, dy * ppy)
					if t.inRange then
						art.ring:SetVertexColor(col[1], col[2], col[3], 0.95)
						art.disc:SetVertexColor(col[1], col[2], col[3], 0.18)
					else
						art.ring:SetVertexColor(1, 0.15, 0.1, 0.95)
						art.disc:SetVertexColor(1, 0.1, 0.1, 0.12)
					end
					art.ring:Show(); art.disc:Show()
				else
					art.ring:Hide(); art.disc:Hide()
				end
			else
				art.ring:Hide(); art.disc:Hide(); art.icon:Hide()
				if def and def.party then
					local has = PlayerHasTotemBuff(def)
					if has ~= nil then t.inRange = has end
				end
			end

			-- aviso al salir del rango de un tótem de grupo
			if def and def.party and db.warn and not t.test then
				if t.wasIn and t.inRange == false then
					ShowAlert((L("Fuera de rango: %s")):format(t.icon and ("|T" .. t.icon .. ":32|t") or def.name))
				end
				t.wasIn = t.inRange
			end

			local left = t.dur and t.dur > 0 and max(0, t.start + t.dur - now) or 0
			row.icon:SetTexture(t.icon)
			row.name:SetText("")   -- sólo el ícono, sin el nombre
			local rangeText
			if dist then
				local c = (range == 0) and "|cffaaaaaa" or (t.inRange and "|cff40ff40" or "|cffff4030")
				rangeText = range > 0 and ("%s%d/%d yd|r"):format(c, floor(dist + 0.5), floor(range + 0.5)) or ("|cffaaaaaa%d yd|r"):format(floor(dist + 0.5))
			elseif def and def.party and t.inRange ~= nil and AurasReadable() and def.aura then
				rangeText = t.inRange and L("|cff40ff40con efecto|r") or L("|cffff4030sin efecto|r")
			else
				rangeText = "|cff888888—|r"
			end
			row.info:SetText(rangeText .. "  " .. FormatTime(left))
			row:Show()
		else
			art.ring:Hide(); art.disc:Hide(); art.icon:Hide()
			row:Hide()
		end
	end
	noPosText:SetShown(not pa)
	playerArrow:SetShown(pa ~= nil)

	-- miembros del grupo
	local shown, inAll, total = 0, 0, 0
	if db.showParty and pa then
		GroupUnits(units)
		for i = 1, 4 do
			local u, dot = units[i], partyDots[i]
			local ua, ub, umap
			if u and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) then ua, ub, umap = UnitPos(u) end
			if ua and umap == pmap then
				total = total + 1
				local okAll, any, n = true, false, 0
				for slot = 1, NUM_SLOTS do
					local t = active[slot]
					if t and t.def and t.def.party and t.a and t.map == pmap then
						n = n + 1
						local r = RangeOf(t.def)
						if sqrt((t.a - ua) ^ 2 + (t.b - ub) ^ 2) <= r then any = true else okAll = false end
					end
				end
				if n == 0 then dot:SetVertexColor(0.8, 0.8, 0.8)
				elseif okAll then dot:SetVertexColor(0.25, 1, 0.25); inAll = inAll + 1
				elseif any then dot:SetVertexColor(1, 0.85, 0.2)
				else dot:SetVertexColor(1, 0.2, 0.15) end
				local dx, dy = ToRadar(ua, ub)
				dot:ClearAllPoints(); dot:SetPoint("CENTER", radar, "CENTER", dx * ppy, dy * ppy); dot:Show()
				shown = shown + 1
			else
				dot:Hide()
			end
		end
	else
		for i = 1, 4 do partyDots[i]:Hide() end
	end
	if total > 0 then
		partyLine:SetText((L("Grupo en rango de todos: %d/%d")):format(inAll, total))
	else
		partyLine:SetText(pa and "" or L("Posiciones no disponibles (instancia)."))
	end
end

-------------------------------------------------------------------------------
-- Bucle y visibilidad
-------------------------------------------------------------------------------
local isShaman = select(2, UnitClass("player")) == "SHAMAN"
local forceShow = false
local acc, pollAcc = 0, 0

local function AnyActive()
	return next(active) ~= nil
end

local function UpdateVisibility()
	local want = testMode or forceShow or (isShaman and (db.alwaysShow or AnyActive()))
	frame:SetShown(want and true or false)
end

frame:SetScript("OnUpdate", function(_, elapsed)
	acc = acc + elapsed
	pollAcc = pollAcc + elapsed
	if pollAcc >= 0.1 then
		pollAcc = 0
		if not testMode then ReadTotems() end
	end
	if acc >= 0.05 then
		acc = 0
		Redraw()
		UpdateVisibility()
	end
end)

-- Detector liviano que sólo despierta el radar cuando aparece un tótem.
local watcher = CreateFrame("Frame")
local function Wake()
	ReadTotems()
	UpdateVisibility()
end
watcher:RegisterEvent("ADDON_LOADED")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(watcher.RegisterEvent, watcher, "PLAYER_TOTEM_UPDATE")
watcher:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
-- piezas de set, talentos y descripciones de hechizos cambian los rangos
for _, ev in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "SPELLS_CHANGED" }) do
	pcall(watcher.RegisterEvent, watcher, ev)
end
local rescanSoon = false
local function RescanLater()
	if rescanSoon then return end
	rescanSoon = true
	C_Timer.After(1, function() rescanSoon = false; if db then ScanBonuses() end end)
end
watcher:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_EQUIPMENT_CHANGED" or event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "SPELLS_CHANGED" then
		RescanLater()
		return
	end
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		TotemRadarDB = TotemRadarDB or {}
		db = TotemRadarDB
		CopyDefaults(DEFAULTS, db)
		lang = ResolveLang(db.lang)
		noPosText:SetText(L("Sin posición en esta zona.\nSólo temporizadores."))
		BuildNameIndex()
		frame:ClearAllPoints()
		frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
		Layout()
		watcher:UnregisterEvent("ADDON_LOADED")
		return
	end
	if not db then return end
	if event == "PLAYER_ENTERING_WORLD" then
		isShaman = select(2, UnitClass("player")) == "SHAMAN"
		BuildNameIndex()
		RescanLater()
	end
	if isShaman then
		-- el tótem aparece un instante después del lanzamiento
		C_Timer.After(0.2, Wake)
		Wake()
	end
end)

-------------------------------------------------------------------------------
-- Comandos
-------------------------------------------------------------------------------
local function ListTotems()
	Print(L("Rangos actuales (yardas):"))
	for _, def in ipairs(TOTEMS) do
		if def.range > 0 then
			print(("  %s |cff888888(%s)|r: %d"):format(def.name, def.key, floor(RangeOf(def) + 0.5)))
		end
	end
end

function TotemRadar_OnCompartmentClick()
	forceShow = not forceShow
	UpdateVisibility()
end

SLASH_TOTEMRADAR1 = "/tr"
SLASH_TOTEMRADAR2 = "/totemradar"
SlashCmdList.TOTEMRADAR = function(msg)
	local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)$")
	cmd = cmd:lower()
	if cmd == "lock" then db.locked = true; Print(L("Bloqueado."))
	elseif cmd == "unlock" then db.locked = false; Print(L("Desbloqueado: arrastralo."))
	elseif cmd == "rotate" then db.rotate = not db.rotate; Print(L("Girar con el jugador: ") .. tostring(db.rotate))
	elseif cmd == "party" then db.showParty = not db.showParty; Print(L("Mostrar grupo: ") .. tostring(db.showParty))
	elseif cmd == "warn" then db.warn = not db.warn; Print(L("Aviso al salir de rango: ") .. tostring(db.warn))
	elseif cmd == "sound" then db.sound = not db.sound; Print(L("Sonido: ") .. tostring(db.sound))
	elseif cmd == "always" then db.alwaysShow = not db.alwaysShow; Print(L("Mostrar siempre: ") .. tostring(db.alwaysShow))
	elseif cmd == "zoom" and tonumber(rest) then db.yards = max(15, min(80, tonumber(rest))); Layout()
	elseif cmd == "size" and tonumber(rest) then db.size = max(120, min(400, tonumber(rest))); Layout()
	elseif cmd == "alpha" and tonumber(rest) then db.alpha = max(0.2, min(1, tonumber(rest))); Layout()
	elseif cmd == "mult" and tonumber(rest) then db.rangeMult = max(0.5, min(2, tonumber(rest))); Print(L("Multiplicador de rango: ") .. db.rangeMult)
	elseif cmd == "range" then
		local key, yd = rest:match("^(%S+)%s+(%d+)$")
		if key and BY_KEY[key] then db.ranges[key] = tonumber(yd); Print(BY_KEY[key].name .. " = " .. yd .. " yd")
		else ListTotems(); Print(L("Uso: /tr range <clave> <yardas>")) end
	elseif cmd == "offset" and tonumber(rest) then
		db.offset = max(0, min(6, tonumber(rest)))
		Print((L("Distancia del tótem al aparecer: %s yd (se aplica a los próximos tótems).")):format(db.offset))
	elseif cmd == "test" then
		testMode = not testMode
		if testMode then StartTest() else wipe(active); ReadTotems() end
		Print(L("Modo prueba: ") .. tostring(testMode))
	elseif cmd == "reset" then
		TotemRadarDB = {}; db = TotemRadarDB; CopyDefaults(DEFAULTS, db)
		frame:ClearAllPoints(); frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4]); Layout()
		Print(L("Configuración restablecida."))
	elseif cmd == "config" or cmd == "options" or cmd == "opciones" then
		TotemRadar_OpenOptions()
	elseif cmd == "lang" or cmd == "idioma" then
		local v = (rest or ""):lower()
		if v ~= "es" and v ~= "en" then v = "auto" end
		db.lang = v
		Print((L("Idioma: %s (se aplica al recargar: /reload)")):format(v))
	elseif cmd == "" or cmd == "show" or cmd == "toggle" then
		forceShow = not forceShow
	else
		Print(L("Comandos: /tr (mostrar/ocultar), lock, unlock, rotate, party, warn, sound, always, zoom <yd>, size <px>, alpha <0-1>, mult <x>, range <clave> <yd>, offset <yd>, test, reset. Rueda del ratón = zoom. Esquina de abajo a la derecha = tamaño."))
	end
	UpdateVisibility()
end

-------------------------------------------------------------------------------
-- Opciones (menú del juego › Opciones › AddOns › TotemRadar)
-------------------------------------------------------------------------------
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = { 0.31, 0.76, 0.97 }
local options = CreateFrame("Frame")
options:Hide()
local optCategory
local controls = {}

local function Skin(f, r, g, b, a)
	if not f.SetBackdrop then Mixin(f, BackdropTemplateMixin) end
	f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	f:SetBackdropColor(r or 0.08, g or 0.09, b or 0.11, a or 0.95)
	f:SetBackdropBorderColor(0.28, 0.32, 0.38, 1)
end

local function Check(label, key, y, onChange)
	local c = CreateFrame("CheckButton", nil, options, "BackdropTemplate")
	c:SetSize(18, 18); c:SetPoint("TOPLEFT", 20, y)
	Skin(c, 0.05, 0.06, 0.08, 1)
	local mark = c:CreateTexture(nil, "ARTWORK")
	mark:SetPoint("TOPLEFT", 4, -4); mark:SetPoint("BOTTOMRIGHT", -4, 4)
	mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	c:SetCheckedTexture(mark)
	local t = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	t:SetPoint("LEFT", c, "RIGHT", 8, 0); t:SetText(label)
	c:SetScript("OnClick", function(self)
		db[key] = self:GetChecked() and true or false
		if onChange then onChange() end
		UpdateVisibility()
	end)
	function c:Refresh() self:SetChecked(db[key] and true or false) end
	controls[#controls + 1] = c
	return c
end

local function Slider(label, key, minV, maxV, step, y, fmt)
	local holder = CreateFrame("Frame", nil, options)
	holder:SetSize(320, 40); holder:SetPoint("TOPLEFT", 20, y)
	local t = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	t:SetPoint("TOPLEFT"); t:SetText(label)
	local val = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	val:SetPoint("TOPRIGHT")
	local s = CreateFrame("Slider", nil, holder, "BackdropTemplate")
	s:SetOrientation("HORIZONTAL")
	s:SetSize(320, 10); s:SetPoint("TOPLEFT", 0, -20)
	Skin(s, 0.05, 0.06, 0.08, 1)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	thumb:SetSize(10, 16)
	s:SetThumbTexture(thumb)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", function(self, d) self:SetValue(self:GetValue() + d * step) end)
	local function Show(v) val:SetText((fmt or "%d"):format(v)) end
	s:SetScript("OnValueChanged", function(_, v, user)
		v = floor(v / step + 0.5) * step
		Show(v)
		if holder.loading then return end
		db[key] = v
		Layout()
	end)
	function holder:Refresh()
		self.loading = true
		s:SetValue(db[key] or minV)
		Show(db[key] or minV)
		self.loading = false
	end
	controls[#controls + 1] = holder
	return holder
end

local function Button(text, w, onClick)
	local b = CreateFrame("Button", nil, options, "BackdropTemplate")
	b:SetSize(w, 24)
	Skin(b, 0.13, 0.15, 0.18, 1)
	local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	t:SetPoint("CENTER"); t:SetText(text)
	b.text = t
	b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
	b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(0.28, 0.32, 0.38, 1) end)
	b:SetScript("OnClick", onClick)
	return b
end

StaticPopupDialogs["TOTEMRADAR_CONFIRM"] = {
	text = "%s", button1 = YES or "Yes", button2 = NO or "No",
	OnAccept = function(_, data) if data and data.fn then data.fn() end end,
	timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
local function Confirm(text, fn) StaticPopup_Show("TOTEMRADAR_CONFIRM", text, nil, { fn = fn }) end

local function BuildOptions()
	if options.built then return end
	options.built = true
	local icon = options:CreateTexture(nil, "ARTWORK")
	icon:SetSize(40, 40); icon:SetPoint("TOPLEFT", 16, -16)
	icon:SetTexture("Interface\\Icons\\Spell_Nature_StoneSkinTotem"); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local title = options:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2); title:SetText("TotemRadar")
	title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
	local sub = options:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4); sub:SetPoint("RIGHT", -16, 0); sub:SetJustifyH("LEFT")
	sub:SetText(L("Radar de alcance de tótems. Se muestra solo cuando tenés tótems activos (o con /tr)."))

	local y = -76
	Check(L("Bloquear posición"), "locked", y); y = y - 28
	Check(L("Girar con la cámara del jugador"), "rotate", y); y = y - 28
	Check(L("Mostrar miembros del grupo"), "showParty", y); y = y - 28
	Check(L("Avisar al salir del rango de un tótem de grupo"), "warn", y); y = y - 28
	Check(L("Sonido en el aviso"), "sound", y); y = y - 28
	Check(L("Mostrar siempre (aunque no haya tótems)"), "alwaysShow", y); y = y - 40
	Slider(L("Tamaño"), "size", 120, 400, 10, y, "%d px"); y = y - 50
	Slider(L("Opacidad"), "alpha", 0.2, 1, 0.05, y, "%.2f"); y = y - 50
	Slider(L("Zoom (yardas al borde)"), "yards", 15, 80, 5, y, "%d yd"); y = y - 50
	Slider(L("Multiplicador de rango"), "rangeMult", 0.5, 2, 0.05, y, "x%.2f"); y = y - 56

	-- idioma
	local lt = options:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	lt:SetPoint("TOPLEFT", 20, y); lt:SetText(L("Idioma / Language"))
	y = y - 22
	local langBtns = {}
	local choices = { { "auto", L("Automático (idioma del juego)"), 200 }, { "es", "Español", 90 }, { "en", "English", 90 } }
	local prev
	for _, ch in ipairs(choices) do
		local b = Button(ch[2], ch[3], function()
			db.lang = ch[1]
			for _, o in ipairs(langBtns) do o:Refresh() end
			if ResolveLang(ch[1]) ~= lang then
				Confirm(L("El idioma se aplica al recargar la interfaz. ¿Recargar ahora?"), function() ReloadUI() end)
			end
		end)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 20, y) end
		function b:Refresh()
			local on = (db.lang or "auto") == ch[1]
			self:SetBackdropColor(on and ACCENT[1] * 0.35 or 0.13, on and ACCENT[2] * 0.35 or 0.15, on and ACCENT[3] * 0.35 or 0.18, 1)
		end
		langBtns[#langBtns + 1] = b
		controls[#controls + 1] = b
		prev = b
	end
	y = y - 44

	local show = Button(L("Mostrar / ocultar radar"), 170, function() forceShow = not forceShow; UpdateVisibility() end)
	show:SetPoint("TOPLEFT", 20, y)
	local test = Button(L("Modo prueba"), 120, function()
		testMode = not testMode
		if testMode then StartTest() else wipe(active); ReadTotems() end
		UpdateVisibility()
	end)
	test:SetPoint("LEFT", show, "RIGHT", 6, 0)
	local reset = Button(L("Restablecer"), 110, function()
		Confirm(L("¿Restablecer toda la configuración de TotemRadar?"), function()
			TotemRadarDB = {}; db = TotemRadarDB; CopyDefaults(DEFAULTS, db)
			frame:ClearAllPoints(); frame:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4]); Layout()
			for _, c in ipairs(controls) do c:Refresh() end
			Print(L("Configuración restablecida."))
		end)
	end)
	reset:SetPoint("LEFT", test, "RIGHT", 6, 0)
	local cmds = options:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	cmds:SetPoint("TOPLEFT", 20, y - 36); cmds:SetPoint("RIGHT", -16, 0); cmds:SetJustifyH("LEFT")
	cmds:SetText("/tr  ·  /tr config  ·  /tr test  ·  /tr lang es|en|auto  ·  /tr range <key> <yd>")
end

options:SetScript("OnShow", function()
	if not db then return end
	BuildOptions()
	for _, c in ipairs(controls) do c:Refresh() end
end)

local optLoader = CreateFrame("Frame")
optLoader:RegisterEvent("PLAYER_LOGIN")
optLoader:SetScript("OnEvent", function()
	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, options, "TotemRadar")
		if ok and cat then optCategory = cat; pcall(Settings.RegisterAddOnCategory, cat) end
	elseif InterfaceOptions_AddCategory then
		options.name = "TotemRadar"
		InterfaceOptions_AddCategory(options)
		optCategory = options
	end
end)

function TotemRadar_OpenOptions()
	if optCategory and Settings and Settings.OpenToCategory and optCategory.GetID then
		Settings.OpenToCategory(optCategory:GetID())
	elseif InterfaceOptionsFrame_OpenToCategory then
		InterfaceOptionsFrame_OpenToCategory(options)
	end
end