-- Zartock Dispel Indicator
--
-- Draws a thick, coloured highlight over the default party and raid frames
-- while the unit has a dispellable debuff. Its border and glow can pulse, or
-- turn into dashes that travel around the frame ("ripple").
--
-- The built-in highlight lives in Blizzard_PrivateAurasUI, whose frames are
-- forbidden to addons, so it cannot be restyled. Instead each raid frame gets
-- its own "AuraContainer" (Blizzard_AuraContainer) with a single aura slot.
-- The game decides, on the secure side, when that slot is shown and which
-- dispel colour its textures get; this addon only supplies the artwork and
-- the animation.
--
-- Slot buttons are locked against addon access once they exist, so all of
-- their styling happens in the initializeFrame callback. That is why changed
-- settings need a /reload to reach the real frames.

local ADDON_NAME, ns = ...

ns.DISPEL_ORDER = { "Magic", "Curse", "Disease", "Poison", "Bleed" };

ns.DEFAULTS = {
    thickness = 4,          -- border thickness in pixels
    fillAlpha = 0.25,       -- opacity of the tint over the whole frame (0 = off)
    animation = "pulse",    -- "pulse", "ripple" or "none"
    pulseDuration = 0.4,    -- seconds for one fade; a full pulse is two fades, as is one ripple step
    pulseMinAlpha = 0.3,    -- how far the border and glow fade out during a pulse
    dashLength = 12,        -- length of a ripple dash in pixels; the gaps are as long
    glowSize = 10,          -- how far the soft glow reaches outside the frame, in pixels (0 = off)
    glowAlpha = 0.8,        -- opacity of the glow
    show = "mine",          -- "mine" = debuffs I can dispel, "all" = any dispellable debuff
    abolishIcon = true,     -- show an icon while Abolish Disease / Abolish Poison is on the unit
    abolishIconSize = 16,   -- size of that icon in pixels

    -- Brighter than the stock debuff colours, which are hard to tell apart on
    -- dark health bars (stock Disease is brown, stock Poison is dark green).
    colors = {
        Magic   = { 0.20, 0.60, 1.00 },
        Curse   = { 0.80, 0.25, 1.00 },
        Disease = { 1.00, 0.65, 0.10 },
        Poison  = { 0.20, 1.00, 0.20 },
        Bleed   = { 1.00, 0.15, 0.15 },
    },
};

local FILTERS = {
    mine = "HARMFUL|RAID",        -- harmful auras the player can dispel
    all  = "HARMFUL|DISPELLABLE", -- harmful auras anyone could dispel
};

local SLOT_KEY = "ZartockDispel";
local ABOLISH_SLOT_KEY = "ZartockAbolish";

-- Buffs that remove a debuff now and more over time, so a manual dispel may
-- not be needed while one of them is on the unit. Matching buffs by spell ID
-- is allowed on group members even while auras are secret.
local ABOLISH_SPELL_IDS = {
    [552] = true,  -- Abolish Disease (priest)
    [2893] = true, -- Abolish Poison (druid)
};

-- Inset of the Abolish icon from the frame's top-right corner.
local ABOLISH_ICON_INSET = 2;
local WHITE = "Interface\\Buttons\\WHITE8X8";

-- A white blob whose opacity falls off from the centre. Each glow piece shows
-- part of it: corners use a quadrant, edges a single line through the centre.
local GLOW = "Interface\\AddOns\\" .. ADDON_NAME .. "\\glow.tga";

-- point = the piece's own anchor, to = where on the frame it attaches,
-- coords = left, right, top, bottom texture coordinates.
local GLOW_CORNERS = {
    { point = "BOTTOMRIGHT", to = "TOPLEFT",     coords = { 0, 0.5, 0, 0.5 } },
    { point = "BOTTOMLEFT",  to = "TOPRIGHT",    coords = { 0.5, 1, 0, 0.5 } },
    { point = "TOPRIGHT",    to = "BOTTOMLEFT",  coords = { 0, 0.5, 0.5, 1 } },
    { point = "TOPLEFT",     to = "BOTTOMRIGHT", coords = { 0.5, 1, 0.5, 1 } },
};

-- Edges stretch between two frame corners (from/to) and grow outwards.
local GLOW_EDGES = {
    { points = { "BOTTOMLEFT", "BOTTOMRIGHT" }, to = { "TOPLEFT", "TOPRIGHT" },       horizontal = true,  coords = { 0.5, 0.5, 0, 0.5 } },
    { points = { "TOPLEFT", "TOPRIGHT" },       to = { "BOTTOMLEFT", "BOTTOMRIGHT" }, horizontal = true,  coords = { 0.5, 0.5, 0.5, 1 } },
    { points = { "TOPRIGHT", "BOTTOMRIGHT" },   to = { "TOPLEFT", "BOTTOMLEFT" },     horizontal = false, coords = { 0, 0.5, 0.5, 0.5 } },
    { points = { "TOPLEFT", "BOTTOMLEFT" },     to = { "TOPRIGHT", "BOTTOMRIGHT" },   horizontal = false, coords = { 0.5, 1, 0.5, 0.5 } },
};

-- The ripple's dashes: half of each image is a dash, the other half a gap.
-- The glow version is soft and brightest along its centre line.
local DASH = "Interface\\AddOns\\" .. ADDON_NAME .. "\\dash.tga";
local DASH_GLOW = "Interface\\AddOns\\" .. ADDON_NAME .. "\\dash_glow.tga";

-- How many dashes a row holds. Rows must be longer than the frame's edge.
local DASH_REPEATS = 32;

-- Clockwise. corners = the frame corners the edge runs between, glowPoints =
-- the points of the glow strip that attach to them, anchor = the end of the
-- row the dashes come from, glowCentre = where on the glow strip that end
-- sits, dx/dy = the direction of travel.
local DASH_EDGES = {
    { horizontal = true,  corners = { "TOPLEFT", "TOPRIGHT" },       glowPoints = { "BOTTOMLEFT", "BOTTOMRIGHT" }, anchor = "LEFT",   glowCentre = "BOTTOMLEFT",  dx = 1,  dy = 0 },
    { horizontal = false, corners = { "TOPRIGHT", "BOTTOMRIGHT" },   glowPoints = { "TOPLEFT", "BOTTOMLEFT" },     anchor = "TOP",    glowCentre = "TOPLEFT",     dx = 0,  dy = -1 },
    { horizontal = true,  corners = { "BOTTOMLEFT", "BOTTOMRIGHT" }, glowPoints = { "TOPLEFT", "TOPRIGHT" },       anchor = "RIGHT",  glowCentre = "TOPRIGHT",    dx = -1, dy = 0 },
    { horizontal = false, corners = { "TOPLEFT", "BOTTOMLEFT" },     glowPoints = { "TOPRIGHT", "BOTTOMRIGHT" },   anchor = "BOTTOM", glowCentre = "BOTTOMRIGHT", dx = 0,  dy = 1 },
};

-- Above the health bar, below the built-in aura icons (which start at 125).
local CONTAINER_FRAME_LEVEL = 105;

local db;
local containers = setmetatable({}, { __mode = "k" }); -- [CompactUnitFrame] = AuraContainer

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33aaffZartock Dispel Indicator:|r " .. msg);
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local function CopyDefaultsInto(target, overwrite)
    for key, value in pairs(ns.DEFAULTS) do
        if key ~= "colors" and (overwrite or target[key] == nil) then
            target[key] = value;
        end
    end

    if type(target.colors) ~= "table" then
        target.colors = {};
    end

    for dispelType, rgb in pairs(ns.DEFAULTS.colors) do
        if overwrite or type(target.colors[dispelType]) ~= "table" then
            target.colors[dispelType] = { rgb[1], rgb[2], rgb[3] };
        end
    end
end

function ns.GetSettings()
    return db;
end

function ns.ResetSettings()
    CopyDefaultsInto(db, true);
end

--------------------------------------------------------------------------------
-- Artwork (shared by the real slot buttons and the preview in the settings
-- window)
--------------------------------------------------------------------------------

local function NewTexture(textures, parent, layer)
    local texture = parent:CreateTexture(nil, layer);
    texture:SetTexture(WHITE);
    textures[#textures + 1] = texture;
    return texture;
end

-- Creates one ring on `holder`: the four border bars plus the soft glow
-- around them. Every texture that takes the dispel colour is added to
-- `textures`.
local function BuildRing(holder, textures)
    local ring = {};

    ring.top = NewTexture(textures, holder, "OVERLAY");
    ring.top:SetPoint("TOPLEFT");
    ring.top:SetPoint("TOPRIGHT");

    ring.bottom = NewTexture(textures, holder, "OVERLAY");
    ring.bottom:SetPoint("BOTTOMLEFT");
    ring.bottom:SetPoint("BOTTOMRIGHT");

    ring.left = NewTexture(textures, holder, "OVERLAY");
    ring.right = NewTexture(textures, holder, "OVERLAY");

    -- The glow sits in a child frame so its strength comes from the frame
    -- alpha: the game overwrites the texture's vertex colour.
    ring.glowHolder = CreateFrame("Frame", nil, holder);
    ring.glowHolder:SetAllPoints(holder);
    ring.glowCorners = {};
    ring.glowHorizontalEdges = {};
    ring.glowVerticalEdges = {};

    local function NewGlowPiece(coords)
        local piece = NewTexture(textures, ring.glowHolder, "BACKGROUND");
        piece:SetTexture(GLOW);
        piece:SetTexCoord(coords[1], coords[2], coords[3], coords[4]);
        piece:SetBlendMode("ADD");
        return piece;
    end

    for _, info in ipairs(GLOW_CORNERS) do
        local corner = NewGlowPiece(info.coords);
        corner:SetPoint(info.point, holder, info.to);
        ring.glowCorners[#ring.glowCorners + 1] = corner;
    end

    for _, info in ipairs(GLOW_EDGES) do
        local edge = NewGlowPiece(info.coords);
        edge:SetPoint(info.points[1], holder, info.to[1]);
        edge:SetPoint(info.points[2], holder, info.to[2]);

        local list = info.horizontal and ring.glowHorizontalEdges or ring.glowVerticalEdges;
        list[#list + 1] = edge;
    end

    -- A thin pale line around the outside, like a hot edge. It is not in
    -- `textures`, so it keeps its own colour for every debuff type.
    local function NewOutline(pointA, pointB, horizontal)
        local line = ring.glowHolder:CreateTexture(nil, "OVERLAY");
        line:SetColorTexture(1, 1, 1, 0.7);
        line:SetPoint(pointA);
        line:SetPoint(pointB);
        if horizontal then
            line:SetHeight(1);
        else
            line:SetWidth(1);
        end
    end

    NewOutline("TOPLEFT", "TOPRIGHT", true);
    NewOutline("BOTTOMLEFT", "BOTTOMRIGHT", true);
    NewOutline("TOPLEFT", "BOTTOMLEFT", false);
    NewOutline("TOPRIGHT", "BOTTOMRIGHT", false);

    return ring;
end

local function StyleRing(ring)
    local thickness = db.thickness;

    ring.top:SetHeight(thickness);
    ring.bottom:SetHeight(thickness);

    ring.left:ClearAllPoints();
    ring.left:SetPoint("TOPLEFT", 0, -thickness);
    ring.left:SetPoint("BOTTOMLEFT", 0, thickness);
    ring.left:SetWidth(thickness);

    ring.right:ClearAllPoints();
    ring.right:SetPoint("TOPRIGHT", 0, -thickness);
    ring.right:SetPoint("BOTTOMRIGHT", 0, thickness);
    ring.right:SetWidth(thickness);

    local glowSize = db.glowSize;
    ring.glowHolder:SetShown(glowSize > 0);
    ring.glowHolder:SetAlpha(db.glowAlpha);

    if glowSize > 0 then
        for _, corner in ipairs(ring.glowCorners) do
            corner:SetSize(glowSize, glowSize);
        end

        for _, edge in ipairs(ring.glowHorizontalEdges) do
            edge:SetHeight(glowSize);
        end

        for _, edge in ipairs(ring.glowVerticalEdges) do
            edge:SetWidth(glowSize);
        end
    end
end

-- Builds the dashes that travel around the frame for the "ripple" animation.
-- Each edge gets a crisp row of dashes in place of the border and a soft row
-- in place of the glow. A row is one long texture, far longer than the edge,
-- inside a clipping frame that hides whatever sticks out. The animation slides
-- every row by exactly one dash and gap and then starts over, which looks like
-- endless movement. The group is created on `owner`.
local function BuildDashes(owner, holder, textures)
    local dashes = { holder = holder, edges = {} };

    -- The glow rows share a frame so their strength is its alpha.
    dashes.glowHolder = CreateFrame("Frame", nil, holder);
    dashes.glowHolder:SetAllPoints(holder);

    dashes.animation = owner:CreateAnimationGroup();
    dashes.animation:SetLooping("REPEAT");

    local function NewRow(parent, file, horizontal)
        local clip = CreateFrame("Frame", nil, parent);
        clip:SetClipsChildren(true);

        local texture = NewTexture(textures, clip, "ARTWORK");
        texture:SetTexture(file, "REPEAT", "REPEAT");

        if horizontal then
            texture:SetTexCoord(0, DASH_REPEATS, 0, 1);
        else
            -- The same image turned on its side: it repeats from top to bottom.
            texture:SetTexCoord(0, 0, DASH_REPEATS, 0, 0, 1, DASH_REPEATS, 1);
        end

        local slide = dashes.animation:CreateAnimation("Translation");
        slide:SetTarget(texture);

        return { clip = clip, texture = texture, slide = slide };
    end

    for _, info in ipairs(DASH_EDGES) do
        local border = NewRow(holder, DASH, info.horizontal);

        -- Dark gaps between the dashes, so they stand out on a bright bar.
        local backing = border.clip:CreateTexture(nil, "BACKGROUND");
        backing:SetAllPoints(border.clip);
        backing:SetColorTexture(0, 0, 0, 0.6);

        local glow = NewRow(dashes.glowHolder, DASH_GLOW, info.horizontal);
        glow.texture:SetBlendMode("ADD");

        dashes.edges[#dashes.edges + 1] = { info = info, border = border, glow = glow };
    end

    return dashes;
end

local function StyleDashes(dashes)
    local thickness = db.thickness;
    local glowSize = db.glowSize;
    local period = db.dashLength * 2; -- one dash plus one gap
    local length = period * DASH_REPEATS;

    -- One dash passes in the time of one full pulse, so the frequency setting
    -- means the same for both animations.
    local duration = db.pulseDuration * 2;

    dashes.glowHolder:SetShown(glowSize > 0);
    dashes.glowHolder:SetAlpha(db.glowAlpha);

    for _, edge in ipairs(dashes.edges) do
        local info = edge.info;
        local corners = info.corners;
        local offsetX, offsetY = info.dx * period, info.dy * period;

        -- Starts one period behind the edge and slides one period forwards.
        local function PlaceRow(row, anchorTo, across)
            row.texture:ClearAllPoints();
            row.texture:SetPoint(info.anchor, row.clip, anchorTo, -offsetX, -offsetY);

            if info.horizontal then
                row.texture:SetSize(length, across);
            else
                row.texture:SetSize(across, length);
            end

            row.slide:SetOffset(offsetX, offsetY);
            row.slide:SetDuration(duration);
        end

        -- The border row covers the same strip as the solid border bar.
        local borderClip = edge.border.clip;
        borderClip:ClearAllPoints();
        if info.horizontal then
            borderClip:SetPoint(corners[1]);
            borderClip:SetPoint(corners[2]);
            borderClip:SetHeight(thickness);
        else
            borderClip:SetPoint(corners[1], 0, -thickness);
            borderClip:SetPoint(corners[2], 0, thickness);
            borderClip:SetWidth(thickness);
        end
        PlaceRow(edge.border, info.anchor, thickness);

        -- The glow row is centred on the frame's edge; its clipping frame
        -- covers only the outside, so nothing glows over the health bar.
        local glowClip = edge.glow.clip;
        glowClip:ClearAllPoints();
        glowClip:SetPoint(info.glowPoints[1], dashes.holder, corners[1]);
        glowClip:SetPoint(info.glowPoints[2], dashes.holder, corners[2]);
        if info.horizontal then
            glowClip:SetHeight(math.max(glowSize, 1));
        else
            glowClip:SetWidth(math.max(glowSize, 1));
        end
        PlaceRow(edge.glow, info.glowCentre, math.max(glowSize, 1) * 2);
    end
end

-- Sizes the artwork from the current settings. Only the settings window calls
-- this more than once: real slot buttons are styled a single time.
function ns.ApplyStyle(visuals)
    local rippling = db.animation == "ripple";

    visuals.fillHolder:SetAlpha(db.fillAlpha);

    if visuals.ring then
        StyleRing(visuals.ring);
        visuals.ringHolder:SetShown(not rippling);
    end

    if visuals.pulse then
        visuals.pulseFade:SetToAlpha(db.pulseMinAlpha);
        visuals.pulseFade:SetDuration(db.pulseDuration);
    end

    if visuals.dashes then
        StyleDashes(visuals.dashes);
        visuals.dashHolder:SetShown(rippling);
    end
end

-- Creates the artwork on `frame`:
--   * a tint over the whole frame, which never animates;
--   * a solid ring (border and glow) around the edge, which can pulse;
--   * for the ripple, dashes travelling around the edge instead of the ring.
-- `animation` is "pulse", "ripple", "all" (the preview, which switches between
-- them) or anything else for no animation. The animation groups end up in
-- visuals.pulse and visuals.ripple.
-- `visuals.textures` lists every texture that takes the dispel colour.
function ns.BuildVisuals(frame, animation)
    local visuals = { textures = {} };
    local level = frame:GetFrameLevel();

    -- The tint sits in its own child frame so its opacity comes from the frame
    -- alpha: the game overwrites the texture's vertex colour.
    visuals.fillHolder = CreateFrame("Frame", nil, frame);
    visuals.fillHolder:SetAllPoints(frame);
    visuals.fillHolder:SetFrameLevel(level + 1);
    NewTexture(visuals.textures, visuals.fillHolder, "BACKGROUND"):SetAllPoints(visuals.fillHolder);

    if animation ~= "ripple" then
        -- The ring has its own frame too, so the pulse can fade it without
        -- touching the tint.
        visuals.ringHolder = CreateFrame("Frame", nil, frame);
        visuals.ringHolder:SetAllPoints(frame);
        visuals.ringHolder:SetFrameLevel(level + 2);
        visuals.ring = BuildRing(visuals.ringHolder, visuals.textures);
    end

    if animation == "pulse" or animation == "all" then
        visuals.pulse = frame:CreateAnimationGroup();
        visuals.pulse:SetLooping("BOUNCE");

        visuals.pulseFade = visuals.pulse:CreateAnimation("Alpha");
        visuals.pulseFade:SetTarget(visuals.ringHolder);
        visuals.pulseFade:SetFromAlpha(1);
        visuals.pulseFade:SetSmoothing("IN_OUT");
    end

    if animation == "ripple" or animation == "all" then
        visuals.dashHolder = CreateFrame("Frame", nil, frame);
        visuals.dashHolder:SetAllPoints(frame);
        visuals.dashHolder:SetFrameLevel(level + 2);
        visuals.dashes = BuildDashes(frame, visuals.dashHolder, visuals.textures);
        visuals.ripple = visuals.dashes.animation;
    end

    ns.ApplyStyle(visuals);
    return visuals;
end

--------------------------------------------------------------------------------
-- Aura slot buttons on the real raid frames
--------------------------------------------------------------------------------

local function GetColorMap()
    local map = { None = CreateColor(1, 1, 1) };
    for dispelType, rgb in pairs(db.colors) do
        map[dispelType] = CreateColor(rgb[1], rgb[2], rgb[3]);
    end
    return map;
end

-- Runs once per slot button, before the game locks it against addon access.
local function InitializeSlotButton(button, container)
    button:SetAllPoints(container);

    local visuals = ns.BuildVisuals(button, db.animation);

    local style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset;
    local colorMap = GetColorMap();

    for _, texture in ipairs(visuals.textures) do
        local ok = pcall(button.AddDispelTypeTexture, button, texture, {
            style = style,
            customDispelColorMap = colorMap,
        });

        if not ok then
            -- The client rejected the custom colours: use the stock ones.
            button:AddDispelTypeTexture(texture, { style = style });
        end
    end

    local animation = visuals.pulse or visuals.ripple;
    if animation then
        button:AddAuraShownAnimation(animation);
    end
end

-- A small spell icon in the frame's top-right corner, with a clock swipe for
-- the time the buff has left. The game fills in the icon and the duration.
local function InitializeAbolishButton(button, container)
    button:ClearAllPoints();
    button:SetPoint("TOPRIGHT", container, "TOPRIGHT", -ABOLISH_ICON_INSET, -ABOLISH_ICON_INSET);
    button:SetSize(db.abolishIconSize, db.abolishIconSize);

    -- Above the dispel highlight, so the icon stays readable on top of it.
    button:SetFrameLevel(container:GetFrameLevel() + 10);

    local edge = button:CreateTexture(nil, "BACKGROUND");
    edge:SetAllPoints(button);
    edge:SetColorTexture(0, 0, 0, 1);

    local icon = button:CreateTexture(nil, "ARTWORK");
    icon:SetPoint("TOPLEFT", 1, -1);
    icon:SetPoint("BOTTOMRIGHT", -1, 1);
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92); -- trim the icon's built-in border
    button:SetIcon(icon);

    local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate");
    cooldown:SetAllPoints(icon);
    cooldown:SetReverse(true); -- the bright part shrinks as the buff runs out
    cooldown:SetDrawEdge(false);
    cooldown:SetHideCountdownNumbers(true); -- too small to read
    button:SetDurationCooldown(cooldown);
end

local function CreateContainer(unitFrame)
    local container = CreateFrame("AuraContainer", nil, unitFrame, "CustomAuraContainerTemplate");
    container:SetAllPoints(unitFrame);
    container:SetFrameLevel(CONTAINER_FRAME_LEVEL);

    container:AddAuraSlot(SLOT_KEY, FILTERS[db.show] or FILTERS.mine, {
        initializeFrame = function(button)
            InitializeSlotButton(button, container);
        end,
    });

    if db.abolishIcon then
        container:AddAuraSlot(ABOLISH_SLOT_KEY, "HELPFUL", {
            candidateFilters = { includeSpellIDs = ABOLISH_SPELL_IDS },
            initializeFrame = function(button)
                InitializeAbolishButton(button, container);
            end,
        });
    end

    return container;
end

--------------------------------------------------------------------------------
-- Keeping containers in sync with the raid frames' units
--------------------------------------------------------------------------------

local function IsGroupUnit(unit)
    if type(unit) ~= "string" or (issecretvalue and issecretvalue(unit)) then
        return false;
    end

    return unit == "player" or unit:match("^party%d+$") ~= nil or unit:match("^raid%d+$") ~= nil;
end

local reportedAttachError = false;

local function SyncUnitFrame(unitFrame)
    -- This hook also sees nameplates and arena frames; skip those.
    if not db or not unitFrame or unitFrame:IsForbidden() then
        return;
    end

    local container = containers[unitFrame];

    if not IsGroupUnit(unitFrame.unit) then
        if container then
            container:SetUnit("none");
        end
        return;
    end

    if not container then
        local ok, result = pcall(CreateContainer, unitFrame);
        if not ok then
            if not reportedAttachError then
                reportedAttachError = true;
                ns.Print("could not attach to the raid frames: " .. tostring(result));
            end
            return;
        end

        container = result;
        containers[unitFrame] = container;
    end

    -- displayedUnit differs from unit while the member is in a vehicle.
    local displayedUnit = unitFrame.displayedUnit;
    if type(displayedUnit) ~= "string" then
        displayedUnit = unitFrame.unit;
    end

    container:SetUnit(displayedUnit);
end

-- Catches frames that were given a unit before this addon finished loading.
local function SyncExistingFrames()
    for i = 1, 5 do
        SyncUnitFrame(_G["CompactPartyFrameMember" .. i]);
    end

    for i = 1, 40 do
        SyncUnitFrame(_G["CompactRaidFrame" .. i]);
    end

    for group = 1, 8 do
        for member = 1, 5 do
            SyncUnitFrame(_G["CompactRaidGroup" .. group .. "Member" .. member]);
        end
    end
end

--------------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------------

SLASH_ZARTOCKDISPELINDICATOR1 = "/zdi";
SLASH_ZARTOCKDISPELINDICATOR2 = "/zartockdispelindicator";
SlashCmdList["ZARTOCKDISPELINDICATOR"] = function()
    if db then
        ns.ToggleConfig();
    end
end;

--------------------------------------------------------------------------------
-- Startup
--------------------------------------------------------------------------------

local events = CreateFrame("Frame");
events:RegisterEvent("ADDON_LOADED");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("GROUP_ROSTER_UPDATE");

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then
            return;
        end

        events:UnregisterEvent("ADDON_LOADED");

        if not Enum.CustomAuraButtonDispelTypeTextureStyle then
            ns.Print("this game client has no custom aura containers, so the addon cannot work here.");
            events:UnregisterAllEvents();
            return;
        end

        ZartockDispelIndicatorDB = ZartockDispelIndicatorDB or {};
        db = ZartockDispelIndicatorDB;
        db.palette = nil; -- replaced by per-type colours in 0.2.0
        db.rippleSize = nil; -- from an early version of the ripple
        CopyDefaultsInto(db, false);

        hooksecurefunc("CompactUnitFrame_SetUnit", SyncUnitFrame);
        hooksecurefunc("CompactUnitFrame_UpdateUnitEvents", SyncUnitFrame);
    elseif db then
        SyncExistingFrames();
    end
end);
