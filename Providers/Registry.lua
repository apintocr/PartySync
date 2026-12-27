local _, ns = ...

-- Capability-Driven Provider Abstraction Registry.
-- Core services & UI resolve capabilities here instead of binding to QuestonForever directly.
local ALL_CAPS = { "plan", "catchup", "waypoint", "chains", "partyProgress", "uiHost" }

local ProviderRegistry = {
    deps = { "EventBus", "Store", "Scheduler" },
    ALL_CAPS = ALL_CAPS,
    providers = {},
    order = {},
    attached = {},
}
ns.ProviderRegistry = ProviderRegistry

function ProviderRegistry:Register(provider)
    if type(provider) ~= "table" or type(provider.id) ~= "string" then
        return false
    end
    if not self.providers[provider.id] then
        self.order[#self.order + 1] = provider.id
    end
    self.providers[provider.id] = provider
    table.sort(self.order, function(a, b)
        local pa = self.providers[a].priority or 0
        local pb = self.providers[b].priority or 0
        if pa ~= pb then
            return pa > pb
        end
        return a < b
    end)
    if ns.Kernel and ns.Kernel:IsActive() then
        self:Refresh()
    end
    return true
end

function ProviderRegistry:IsAvailable(provider)
    if not provider or type(provider.IsAvailable) ~= "function" then
        return false
    end
    local ok, yes = pcall(provider.IsAvailable, provider)
    return ok and yes == true
end

function ProviderRegistry:Refresh()
    local ctx = {
        eventBus = ns.EventBus,
        scheduler = ns.Scheduler,
        platform = ns.Platform,
        logger = ns.Logger,
    }
    local active = ns.Kernel and ns.Kernel:IsActive() or false
    for i = 1, #self.order do
        local id = self.order[i]
        local p = self.providers[id]
        local avail = active and self:IsAvailable(p)
        if avail and not self.attached[id] then
            self.attached[id] = true
            if type(p.OnAttach) == "function" then
                local ok, err = pcall(p.OnAttach, p, ctx)
                if not ok and ns.Logger then
                    ns.Logger:Error("Provider OnAttach '" .. id .. "': " .. tostring(err))
                end
            end
        elseif (not avail) and self.attached[id] then
            self.attached[id] = nil
            if type(p.OnDetach) == "function" then
                local ok, err = pcall(p.OnDetach, p)
                if not ok and ns.Logger then
                    ns.Logger:Error("Provider OnDetach '" .. id .. "': " .. tostring(err))
                end
            end
        end
    end

    if ns.Store then
        ns.Store:Patch("localState", { providers = self:GetSummary() })
    end
end

function ProviderRegistry:GetCapability(capName)
    for i = 1, #self.order do
        local p = self.providers[self.order[i]]
        if self:IsAvailable(p) and type(p.capabilities) == "table" and type(p.capabilities[capName]) == "table" then
            return p.capabilities[capName], p
        end
    end
    return nil, nil
end

function ProviderRegistry:GetAllCapabilities(capName)
    local out = {}
    for i = 1, #self.order do
        local p = self.providers[self.order[i]]
        if self:IsAvailable(p) and type(p.capabilities) == "table" and type(p.capabilities[capName]) == "table" then
            out[#out + 1] = { cap = p.capabilities[capName], provider = p }
        end
    end
    return out
end

function ProviderRegistry:GetProviderById(id)
    local p = id and self.providers[id] or nil
    if p and self:IsAvailable(p) then
        return p
    end
    return nil
end

function ProviderRegistry:GetCapabilitiesMask()
    local present = {}
    for i = 1, #ALL_CAPS do
        local cap = ALL_CAPS[i]
        if self:GetCapability(cap) then
            present[#present + 1] = cap
        end
    end
    return table.concat(present, ",")
end

function ProviderRegistry:GetSummary()
    local byCap = {}
    local capCount = 0
    local primaryName = "Native Fallback"
    local primaryPriority = -1

    for i = 1, #ALL_CAPS do
        local cap = ALL_CAPS[i]
        local _, provider = self:GetCapability(cap)
        if provider then
            capCount = capCount + 1
            byCap[cap] = provider.id
            if (provider.priority or 0) > primaryPriority then
                primaryPriority = provider.priority or 0
                primaryName = provider.displayName or provider.id
            end
        end
    end

    return {
        primaryName = primaryName,
        capCount = capCount,
        totalCaps = #ALL_CAPS,
        byCap = byCap,
    }
end

function ProviderRegistry:OnInit()
    -- Read-only capability scan so Header displays accurate caps even while solo/dormant.
    -- Does NOT attach any provider event callbacks until OnWake().
    if ns.Store then
        ns.Store:Patch("localState", { providers = self:GetSummary() })
    end
end

function ProviderRegistry:OnWake()
    self:Refresh()
end

function ProviderRegistry:OnSleep()
    for id in pairs(self.attached) do
        local p = self.providers[id]
        self.attached[id] = nil
        if p and type(p.OnDetach) == "function" then
            pcall(p.OnDetach, p)
        end
    end
    if ns.Store then
        ns.Store:Patch("localState", { providers = self:GetSummary() })
    end
end

function ProviderRegistry:Reset()
    self.providers = {}
    self.order = {}
    self.attached = {}
end

if ns.Kernel then
    ns.Kernel:Register("ProviderRegistry", ProviderRegistry)
end
