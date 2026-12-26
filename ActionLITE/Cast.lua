local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    print("Cast.lua is being loaded")
end)
-- ActionLITE one-key cast: press one key, cast whatever AL.lastSuggestion is.
-- This is the Meta Engine's "this3" secure-button intent, driven by
-- AL.lastSuggestion instead of A.X:Show(icon).
local ADDON, AL = ...

local btn = CreateFrame("Button", "ActionLiteCastButton", UIParent, "SecureActionButtonTemplate")
btn:SetAttribute("type", "spell")
btn:RegisterForClicks("AnyUp")     -- cast on key release; change to "AnyDown" for press
btn:Hide()
_G.ActionLiteCastButton = btn

-- PreClick runs inside the secure click chain, so SetAttribute here is
-- allowed even in combat (this is the sanctioned path every one-button
-- addon uses). It reads the suggestion Display.lua already set and hands
-- the client the spell to cast.
btn:SetScript("PreClick", function(self)
    local name = AL.lastSuggestion
    if type(name) ~= "string" or name == "" then
        -- lastSuggestion may be stale/nil; ask the rotation now
        local ok, fresh, reason = pcall(AL.NextSpell)
        if ok and type(fresh) == "string" and fresh ~= "" then
            name = fresh
        end
    end
    if type(name) ~= "string" or name == "" then return end
    if issecretvalue and issecretvalue(name) then return end
    if not AL.Allowed(name) then return end
    local id = AL.SpellIdentifier(name)
    if id == nil or (issecretvalue and issecretvalue(id)) then return end
    self:SetAttribute("spell", id)
end)

-- Expose for a macro or keybinding.
function AL.CastSuggestion()
    if not AL.lastSuggestion then return end
    btn:Click()
end