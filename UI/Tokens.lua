local _, ns = ...

-- Single source of truth for Chronicle-inspired visual tokens.
-- NO other file under UI/ should hardcode raw RGB numeric triples.
local MEDIA_BASE = "Interface\\AddOns\\PartySync\\Media\\"

local Tokens = {
    MEDIA = {
        icon = MEDIA_BASE .. "Icon",
        beadDot = MEDIA_BASE .. "BeadDot",
        beadRing = MEDIA_BASE .. "BeadRing",
        beadGlow = MEDIA_BASE .. "BeadGlow",
        badgeChain = MEDIA_BASE .. "BadgeChain",
        badgeShare = MEDIA_BASE .. "BadgeShare",
        badgeWait = MEDIA_BASE .. "BadgeWait",
    },
    COLORS = {
        -- Grounds
        ground = { 0.094, 0.078, 0.063, 0.96 },     -- warm leather-obsidian #181410
        header = { 0.060, 0.050, 0.042, 0.96 },     -- darker chrome bar
        well = { 0.043, 0.038, 0.033, 0.88 },       -- recessed well
        card = { 0.133, 0.110, 0.086, 0.92 },       -- elevated card
        cardActive = { 0.215, 0.172, 0.098, 0.96 }, -- active brass tint card
        -- Borders & Dividers
        brass = { 0.420, 0.337, 0.208, 0.95 },      -- antique brass hairline #6b5635
        brassBright = { 0.788, 0.635, 0.322, 1.0 }, -- highlighted brass #c9a252
        divider = { 0.420, 0.337, 0.208, 0.38 },
        -- Text
        gold = { 0.965, 0.835, 0.486, 1.0 },        -- #f6d57c
        goldSoft = { 0.902, 0.722, 0.298, 1.0 },    -- #e6b84c
        ivory = { 0.929, 0.902, 0.839, 1.0 },       -- #ede6d6
        muted = { 0.710, 0.655, 0.557, 1.0 },       -- #b5a78e
        dim = { 0.557, 0.510, 0.431, 1.0 },         -- #8e826e
        -- Semantic States
        emerald = { 0.290, 0.871, 0.502, 1.0 },     -- #4ade80 synced / done
        emeraldBg = { 0.184, 0.659, 0.400, 0.24 },
        amber = { 0.961, 0.690, 0.255, 1.0 },       -- #f5b041 behind / in log
        amberBg = { 0.722, 0.490, 0.122, 0.28 },
        crimson = { 0.941, 0.443, 0.404, 1.0 },     -- #f07167 missing / diverged
        crimsonBg = { 0.620, 0.165, 0.169, 0.30 },
        azure = { 0.357, 0.659, 0.910, 1.0 },       -- #5ba8e8 combat / info
        azureBg = { 0.078, 0.145, 0.212, 0.94 },
        slate = { 0.580, 0.550, 0.500, 1.0 },       -- locked / fallback
        slateBg = { 0.165, 0.153, 0.141, 0.90 },
        -- Buttons
        btnPrimary = { 0.545, 0.388, 0.141, 1.0 },
        btnPrimaryText = { 1.0, 0.965, 0.863, 1.0 },
        btnSecondary = { 0.165, 0.137, 0.106, 0.95 },
        highlight = { 1.0, 0.82, 0.25, 0.15 },
        padFocus = { 0.404, 0.835, 1.0, 0.95 },
        -- Special
        white = { 1.0, 1.0, 1.0, 1.0 },
        black = { 0.0, 0.0, 0.0, 0.65 },
        transparent = { 0.0, 0.0, 0.0, 0.0 },
    },
    PAD = 10,
    GAP = 8,
    HEADER_H = 44,
    FOOTER_H = 26,
}
ns.Tokens = Tokens

function Tokens:Get(name)
    return self.COLORS[name] or self.COLORS.ivory
end

function Tokens:RGB(name)
    local c = self:Get(name)
    return c[1], c[2], c[3]
end

function Tokens:RGBA(name, alpha)
    local c = self:Get(name)
    return c[1], c[2], c[3], alpha or c[4] or 1
end

function Tokens:Hex(name)
    local r, g, b = self:RGB(name)
    return string.format("%02x%02x%02x",
        math.floor(math.max(0, math.min(1, r)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, g)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, b)) * 255 + 0.5))
end

function Tokens:Text(fontString, name, alpha)
    if fontString and type(fontString.SetTextColor) == "function" then
        fontString:SetTextColor(self:RGBA(name, alpha))
    end
end

function Tokens:Fill(texture, name, alpha)
    if texture and type(texture.SetColorTexture) == "function" then
        texture:SetColorTexture(self:RGBA(name, alpha))
    end
end

function Tokens:Tint(texture, name, alpha)
    if texture and type(texture.SetVertexColor) == "function" then
        texture:SetVertexColor(self:RGBA(name, alpha))
    end
end

function Tokens:StatusToken(status)
    if status == "synced" or status == "done" then return "emerald" end
    if status == "behind" or status == "catchup" or status == "log" then return "amber" end
    if status == "diverged" or status == "everyone" or status == "missing" then return "crimson" end
    return "slate"
end

function Tokens:BeadTokens(state)
    if state == "done" then return "emerald", "emeraldBg" end
    if state == "log" then return "amber", "amberBg" end
    if state == "missing" then return "crimson", "crimsonBg" end
    return "slate", "slateBg"
end
