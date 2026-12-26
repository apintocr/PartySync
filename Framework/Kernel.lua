local _, ns = ...

-- Micro-Framework Kernel: dependency-ordered module lifecycle, solo dormancy,
-- and Legacy QuestonPartySync Conflict Guard.
local Kernel = {
    specs = {},
    instances = {},
    order = {},
    booted = false,
    active = false,
    hubOpen = false,
    testHold = false,
    legacyConflict = false,
    eventFrame = nil,
}
ns.Kernel = Kernel

function Kernel:Register(name, spec)
    if type(name) ~= "string" or type(spec) ~= "table" then
        return
    end
    self.specs[name] = spec
    self.instances[name] = spec
end

function Kernel:Get(name)
    return self.instances[name]
end

function Kernel:BuildOrder()
    local resolved = {}
    local visiting = {}
    local ordered = {}

    local function Visit(name)
        if resolved[name] then
            return
        end
        if visiting[name] then
            error("Circular Kernel dependency involving " .. tostring(name))
        end
        local spec = self.specs[name]
        if not spec then
            return
        end
        visiting[name] = true
        for _, dep in ipairs(spec.deps or {}) do
            Visit(dep)
        end
        visiting[name] = nil
        resolved[name] = true
        ordered[#ordered + 1] = name
    end

    local names = {}
    for name in pairs(self.specs) do
        names[#names + 1] = name
    end
    table.sort(names)
    for i = 1, #names do
        Visit(names[i])
    end
    self.order = ordered
    return ordered
end

function Kernel:CheckLegacyConflict()
    if not (ns.Platform and ns.Platform.AddOns) then
        return false
    end
    if ns.Platform.AddOns:IsLoaded("QuestonPartySync") then
        self.legacyConflict = true
        ns.Platform.AddOns:Disable("QuestonPartySync")
        if ns.Logger then
            ns.Logger:Warn(ns.L.LEGACY_CONFLICT_WARN)
        end
        return true
    end
    return false
end

function Kernel:Boot()
    if self.booted then
        return
    end
    self.booted = true

    self:CheckLegacyConflict()
    if ns.Scheduler and type(ns.Scheduler.Initialize) == "function" then
        ns.Scheduler:Initialize()
    end

    self:BuildOrder()
    for i = 1, #self.order do
        local name = self.order[i]
        local mod = self.specs[name]
        if type(mod.OnInit) == "function" then
            local deps = {}
            for _, d in ipairs(mod.deps or {}) do
                deps[d] = self.instances[d] or ns[d]
            end
            local ok, err = pcall(mod.OnInit, mod, deps)
            if not ok and ns.Logger then
                ns.Logger:Error("Kernel OnInit '" .. name .. "': " .. tostring(err))
            end
        end
    end

    if not self.eventFrame and type(CreateFrame) == "function" then
        local f = CreateFrame("Frame")
        self.eventFrame = f
        f:RegisterEvent("GROUP_ROSTER_UPDATE")
        f:RegisterEvent("PARTY_LEADER_CHANGED")
        f:RegisterEvent("PLAYER_ENTERING_WORLD")
        f:SetScript("OnEvent", function(_, event)
            Kernel:Evaluate(event)
        end)
    end

    self:Evaluate("boot")
end

function Kernel:ShouldBeActive()
    local prefs = ns.Store and ns.Store:Get("prefs") or ns.db
    if prefs and prefs.enabled == false then
        return false
    end
    if self.testHold or self.hubOpen then
        return true
    end
    return ns.Platform ~= nil and ns.Platform.Group ~= nil and ns.Platform.Group:IsInParty() == true
end

function Kernel:Evaluate(reason)
    local want = self:ShouldBeActive()
    local inParty = ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty() or false
    local isLeader = ns.Platform and ns.Platform.Group and ns.Platform.Group:IsLeader() or false
    local channel = ns.Platform and ns.Platform.Group and ns.Platform.Group:GetChannel() or nil

    if ns.Store then
        ns.Store:Patch("session", {
            active = want,
            inParty = inParty,
            isLeader = isLeader,
            channel = channel,
        })
    end

    if want == self.active then
        if want and ns.EventBus then
            ns.EventBus:EmitCoalesced("GROUP_CHANGED", reason or "roster")
        end
        return self.active
    end

    self.active = want
    if ns.Logger then
        ns.Logger:Debug("KERNEL", string.format("Lifecycle -> %s (%s)", want and "AWAKE" or "DORMANT", tostring(reason or "")))
    end

    if want then
        for i = 1, #self.order do
            local name = self.order[i]
            local mod = self.specs[name]
            if type(mod.OnWake) == "function" then
                local ok, err = pcall(mod.OnWake, mod, reason)
                if not ok and ns.Logger then
                    ns.Logger:Error("Kernel OnWake '" .. name .. "': " .. tostring(err))
                end
            end
        end
    else
        for i = #self.order, 1, -1 do
            local name = self.order[i]
            local mod = self.specs[name]
            if type(mod.OnSleep) == "function" then
                local ok, err = pcall(mod.OnSleep, mod, reason)
                if not ok and ns.Logger then
                    ns.Logger:Error("Kernel OnSleep '" .. name .. "': " .. tostring(err))
                end
            end
        end
    end

    if ns.EventBus then
        ns.EventBus:EmitCoalesced("KERNEL_STATE", { active = want, reason = reason })
    end
    return self.active
end

function Kernel:SetHubOpen(open)
    self.hubOpen = open == true
    return self:Evaluate(open and "hub_open" or "hub_close")
end

function Kernel:SetTestHold(on)
    self.testHold = on == true
    return self:Evaluate(on and "test_start" or "test_end")
end

function Kernel:IsActive()
    return self.active == true
end
