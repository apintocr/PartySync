local _, ns = ...

-- Pure-Lua Centralized Reactive State Store.
local Store = {
    state = {},
}
ns.Store = Store

local function DefaultState()
    return {
        session = {
            active = false,
            inParty = false,
            isLeader = false,
            channel = nil,
            leaderKey = nil,
            members = {},
            memberOrder = {},
        },
        localState = {
            providers = { primaryName = "Native Fallback", capCount = 0, totalCaps = 6, byCap = {} },
            plan = nil,
            catchUp = nil,
            waypoint = nil,
            questLog = {},
        },
        analysis = {
            diff = nil,
            chains = {},
            allChains = {},
            guided = nil,
            analyzedAt = 0,
        },
        ui = {
            hubOpen = false,
            mode = "tactical",
            selectedChainKey = nil,
            selectedStepIdx = 1,
            chainFilter = "all",
            drawerOpen = true,
            drawerTab = "map",
            inspectedMember = nil,
            questFilter = "missing_party",
            mapFocusMember = "all",
        },
        prefs = {},
        combat = {
            inCombat = false,
            queuedCount = 0,
            summary = "",
        },
    }
end

Store.state = DefaultState()

function Store:Get(slice)
    if slice == nil then
        return self.state
    end
    return self.state[slice]
end

function Store:GetState()
    return self.state
end

function Store:Set(slice, value, quiet)
    if type(slice) ~= "string" then
        return
    end
    self.state[slice] = value
    if not quiet and ns.EventBus then
        ns.EventBus:EmitCoalesced("STORE:" .. slice, value)
    end
end

function Store:Patch(slice, patch, quiet)
    if type(slice) ~= "string" or type(patch) ~= "table" then
        return
    end
    local current = self.state[slice]
    if type(current) ~= "table" then
        current = {}
        self.state[slice] = current
    end
    local changed = false
    for k, v in pairs(patch) do
        if current[k] ~= v then
            current[k] = v
            changed = true
        end
    end
    if changed and not quiet and ns.EventBus then
        ns.EventBus:EmitCoalesced("STORE:" .. slice, current)
    end
    return changed
end

function Store:Subscribe(slice, owner, fn)
    if not ns.EventBus then
        return false
    end
    return ns.EventBus:Subscribe("STORE:" .. tostring(slice), owner, fn)
end

function Store:ResetTransient()
    local prefs = self.state.prefs
    local ui = self.state.ui
    local fresh = DefaultState()
    fresh.prefs = prefs
    if type(ui) == "table" then
        fresh.ui.mode = ui.mode or fresh.ui.mode
        fresh.ui.drawerOpen = ui.drawerOpen
        fresh.ui.drawerTab = ui.drawerTab or fresh.ui.drawerTab
    end
    self.state = fresh
    if ns.EventBus then
        ns.EventBus:EmitCoalesced("STORE:session", fresh.session)
        ns.EventBus:EmitCoalesced("STORE:analysis", fresh.analysis)
    end
end
