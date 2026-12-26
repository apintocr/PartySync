local addonName, ns = ...

ns.addonName = addonName

local bootFrame = CreateFrame("Frame")
bootFrame:RegisterEvent("ADDON_LOADED")
bootFrame:RegisterEvent("PLAYER_LOGIN")
bootFrame:SetScript("OnEvent", function(selfFrame, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        selfFrame:UnregisterEvent("ADDON_LOADED")
        PartySyncDB = ns.Schema:SanitizeDB(PartySyncDB)
        ns.db = PartySyncDB
        ns.Store:Set("prefs", ns.db, true)
        ns.Store:Patch("ui", {
            mode = ns.db.guidedDefault and "guided" or (ns.db.mode or "tactical"),
        }, true)
    elseif event == "PLAYER_LOGIN" then
        selfFrame:UnregisterEvent("PLAYER_LOGIN")
        ns.Kernel:Boot()
    end
end)

function _G.PartySync_OnAddonCompartmentClick(_, buttonNameOrData)
    local btn = buttonNameOrData
    if type(buttonNameOrData) == "table" then
        btn = buttonNameOrData.buttonName
    end
    if btn == "RightButton" then
        if ns.MinimapButton then
            ns.MinimapButton:OpenMenu(UIParent)
        end
    elseif ns.HubView then
        ns.HubView:Toggle()
    end
end

function _G.PartySync_RunBinding(action)
    if action == "sync" then
        if ns.SyncService then ns.SyncService:ActionForRole() end
    elseif action == "hub" then
        if ns.HubView then ns.HubView:Toggle() end
    elseif action == "menu" then
        if ns.MinimapButton then ns.MinimapButton:OpenMenu(UIParent) end
    elseif action == "plan" then
        if ns.SyncService then ns.SyncService:PushPlan(false) end
    elseif action == "waypoint" then
        if ns.SyncService then ns.SyncService:PushWaypoint(false) end
    end
end
