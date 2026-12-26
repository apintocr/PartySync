local _, ns = ...

-- QuestonForever UI Hook Driver (strictly hooksecurefunc + HookScript, never SetScript).
-- Also registers the composite "queston" provider (priority 100) with ProviderRegistry.
local UIHookDriver = {
    hooked = false,
    barHideHooked = false,
    listeners = {},
}
ns.QuestonUIHookDriver = UIHookDriver

local B = ns.QuestonBridge

function UIHookDriver:GetPlanBarHost()
    local Q = B:Get()
    local builder = Q and Q.PlanBuilder or nil
    local bar = builder and rawget(builder, "bar") or nil
    if not bar or not bar:IsShown() then
        return nil, nil
    end
    local steps = Q and Q.GuideSteps or nil
    local rightBand = steps and steps.rightBand or nil
    local bandContent = rightBand and (rightBand.content or rightBand) or nil
    local useBand = bandContent ~= nil and type(rightBand.IsShown) == "function" and rightBand:IsShown()
    return (useBand and bandContent or bar), useBand
end

function UIHookDriver:HookPlanBar(owner, onRefresh, onHide)
    self.listeners[owner] = { onRefresh = onRefresh, onHide = onHide }
    if self.hooked then
        return true
    end
    local Q = B:Get()
    local builder = Q and Q.PlanBuilder or nil
    if not builder or type(builder.DrawBar) ~= "function" then
        return false
    end

    self.hooked = true
    pcall(hooksecurefunc, builder, "DrawBar", function()
        local bar = rawget(builder, "bar")
        if bar and not UIHookDriver.barHideHooked and type(bar.HookScript) == "function" then
            UIHookDriver.barHideHooked = true
            pcall(bar.HookScript, bar, "OnHide", function()
                for _, cb in pairs(UIHookDriver.listeners) do
                    if type(cb.onHide) == "function" then
                        pcall(cb.onHide)
                    end
                end
            end)
        end
        for _, cb in pairs(UIHookDriver.listeners) do
            if type(cb.onRefresh) == "function" then
                pcall(cb.onRefresh)
            end
        end
    end)
    return true
end

function UIHookDriver:RegisterRowDecorator(id, spec)
    local Q = B:Get()
    local api = Q and Q.API
    if type(api) ~= "table" or tonumber(api.version or 0) < 1 or type(api.RegisterRowDecorator) ~= "function" then
        return false
    end
    local ok = pcall(api.RegisterRowDecorator, api, id, spec)
    return ok == true
end

function UIHookDriver:RequestTrackerRefresh()
    local Q = B:Get()
    if Q and type(Q.RequestRefresh) == "function" then
        pcall(Q.RequestRefresh, Q, "partysync-ui")
        return true
    end
    return false
end

-- Register composite Queston Forever provider (priority 100)
local QuestonProvider = {
    id = "queston",
    displayName = "Queston Forever",
    priority = 100,
    capabilities = {
        plan = ns.QuestonPlanDriver,
        catchup = ns.QuestonCatchUpDriver,
        waypoint = ns.QuestonWaypointDriver,
        chains = ns.QuestonChainDriver,
        partyProgress = ns.QuestonPartyProgressDriver,
        uiHost = UIHookDriver,
    },
}

function QuestonProvider:IsAvailable()
    return B:IsAvailable()
end

function QuestonProvider:OnAttach(ctx)
    B:Attach(ctx)
end

function QuestonProvider:OnDetach()
    B:Detach()
end

ns.QuestonProvider = QuestonProvider

if ns.ProviderRegistry then
    ns.ProviderRegistry:Register(QuestonProvider)
end
