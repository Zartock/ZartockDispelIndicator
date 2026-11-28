-- Settings window, opened with /zdi.
--
-- The preview at the top updates as settings change. The real raid frames only
-- pick settings up after a UI reload (see the note at the top of Core.lua),
-- hence the Reload UI button.

local _, ns = ...

local WINDOW_WIDTH = 440;
local PADDING = 20;
local CONTENT_WIDTH = WINDOW_WIDTH - PADDING * 2;
local COLUMN_GAP = 24;

local window;
local previews = {}; -- [dispelType] = { overlay = Frame, visuals = table }
local swatches = {}; -- [dispelType] = Texture
local controls = {}; -- widgets that need refreshing after "Defaults"

local function Round(value, step)
    return math.floor(value / step + 0.5) * step;
end

--------------------------------------------------------------------------------
-- Preview
--------------------------------------------------------------------------------

local function RefreshPreview()
    local db = ns.GetSettings();

    for dispelType, preview in pairs(previews) do
        local rgb = db.colors[dispelType];
        for _, texture in ipairs(preview.visuals.textures) do
            texture:SetVertexColor(rgb[1], rgb[2], rgb[3]);
        end

        ns.ApplyStyle(preview.visuals);

        -- Restart so a changed animation, speed or depth takes effect.
        preview.visuals.pulse:Stop();
        preview.visuals.ripple:Stop();

        local animation = preview.visuals[db.animation]; -- nil for "none"
        if animation then
            animation:Play();
        end
    end

    for dispelType, swatch in pairs(swatches) do
        local rgb = db.colors[dispelType];
        swatch:SetColorTexture(rgb[1], rgb[2], rgb[3], 1);
    end
end

local function CreatePreviewRow(parent, anchorY)
    local gap = 8;
    local count = #ns.DISPEL_ORDER;
    local boxWidth = (CONTENT_WIDTH - gap * (count - 1)) / count;
    local boxHeight = 44;

    for index, dispelType in ipairs(ns.DISPEL_ORDER) do
        local box = CreateFrame("Frame", nil, parent);
        box:SetSize(boxWidth, boxHeight);
        box:SetPoint("TOPLEFT", PADDING + (index - 1) * (boxWidth + gap), anchorY);

        -- Stand-in for a health bar.
        local health = box:CreateTexture(nil, "BACKGROUND");
        health:SetAllPoints(box);
        health:SetColorTexture(0.10, 0.35, 0.10, 1);

        local label = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
        label:SetPoint("CENTER");
        label:SetText(dispelType);

        local overlay = CreateFrame("Frame", nil, box);
        overlay:SetAllPoints(box);

        previews[dispelType] = {
            overlay = overlay,
            visuals = ns.BuildVisuals(overlay, "all"),
        };
    end

    return boxHeight;
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

local function CreateHeader(parent, text, anchorY)
    local header = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal");
    header:SetPoint("TOPLEFT", PADDING, anchorY);
    header:SetText(text);
    return header;
end

-- Sliders sit two to a row. options: column (1 or 2), label, min, max, step,
-- get(), set(value), format(value)
local function CreateSlider(parent, anchorY, options)
    local columnWidth = (CONTENT_WIDTH - COLUMN_GAP) / 2;
    local x = PADDING + (options.column - 1) * (columnWidth + COLUMN_GAP);

    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
    label:SetPoint("TOPLEFT", x, anchorY);

    local slider = CreateFrame("Slider", nil, parent, "UISliderTemplate");
    slider:SetPoint("TOPLEFT", x + 4, anchorY - 20);
    slider:SetSize(columnWidth - 8, 16);
    slider:SetMinMaxValues(options.min, options.max);
    slider:SetValueStep(options.step);
    slider:SetObeyStepOnDrag(true);

    local function UpdateLabel(value)
        label:SetText(options.label .. ": |cffffffff" .. options.format(value) .. "|r");
    end

    local refreshing = false;

    slider:SetScript("OnValueChanged", function(_, value)
        value = Round(value, options.step);
        UpdateLabel(value);

        if not refreshing then
            options.set(value);
            RefreshPreview();
        end
    end);

    local function Refresh()
        refreshing = true;
        slider:SetValue(options.get());
        UpdateLabel(Round(options.get(), options.step));
        refreshing = false;
    end

    controls[#controls + 1] = Refresh;
    Refresh();

    return function(shown)
        label:SetShown(shown);
        slider:SetShown(shown);
    end;
end

-- A row of mutually exclusive options. options: choices ({ value, label }
-- pairs), get(), set(value)
local function CreateChoiceRow(parent, anchorY, options)
    local cellWidth = CONTENT_WIDTH / #options.choices;
    local buttons = {};

    local function Refresh()
        local current = options.get();
        for value, button in pairs(buttons) do
            button:SetChecked(value == current);
        end
    end

    for index, choice in ipairs(options.choices) do
        local value, text = choice[1], choice[2];

        local button = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate");
        button:SetPoint("TOPLEFT", PADDING - 4 + (index - 1) * cellWidth, anchorY);
        button:SetSize(26, 26);
        buttons[value] = button;

        local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
        label:SetPoint("LEFT", button, "RIGHT", 2, 0);
        label:SetText(text);

        button:SetScript("OnClick", function()
            options.set(value);
            Refresh(); -- also re-checks the button when it was already chosen
            RefreshPreview();
        end);
    end

    controls[#controls + 1] = Refresh;
    Refresh();
end

-- options: label, get(), set(checked)
local function CreateCheckbox(parent, anchorY, options)
    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate");
    checkbox:SetPoint("TOPLEFT", PADDING - 4, anchorY);
    checkbox:SetSize(26, 26);

    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight");
    label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0);
    label:SetText(options.label);

    checkbox:SetScript("OnClick", function(self)
        options.set(self:GetChecked() and true or false);
        RefreshPreview();
    end);

    local function Refresh()
        checkbox:SetChecked(options.get());
    end

    controls[#controls + 1] = Refresh;
    Refresh();

    return checkbox;
end

local function OpenColorPicker(dispelType)
    local db = ns.GetSettings();
    local rgb = db.colors[dispelType];
    local previous = { rgb[1], rgb[2], rgb[3] };

    local function SetColor(r, g, b)
        rgb[1], rgb[2], rgb[3] = r, g, b;
        RefreshPreview();
    end

    ColorPickerFrame:SetupColorPickerAndShow({
        r = rgb[1],
        g = rgb[2],
        b = rgb[3],
        hasOpacity = false,
        swatchFunc = function()
            SetColor(ColorPickerFrame:GetColorRGB());
        end,
        cancelFunc = function()
            SetColor(previous[1], previous[2], previous[3]);
        end,
    });
end

local function CreateColorRow(parent, anchorY)
    local count = #ns.DISPEL_ORDER;
    local cellWidth = CONTENT_WIDTH / count;

    for index, dispelType in ipairs(ns.DISPEL_ORDER) do
        local button = CreateFrame("Button", nil, parent);
        button:SetSize(24, 24);
        button:SetPoint("TOPLEFT", PADDING + (index - 1) * cellWidth, anchorY);

        local edge = button:CreateTexture(nil, "BACKGROUND");
        edge:SetAllPoints(button);
        edge:SetColorTexture(0, 0, 0, 1);

        local swatch = button:CreateTexture(nil, "ARTWORK");
        swatch:SetPoint("TOPLEFT", 2, -2);
        swatch:SetPoint("BOTTOMRIGHT", -2, 2);
        swatches[dispelType] = swatch;

        local highlight = button:CreateTexture(nil, "HIGHLIGHT");
        highlight:SetAllPoints(button);
        highlight:SetColorTexture(1, 1, 1, 0.25);

        local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall");
        label:SetPoint("LEFT", button, "RIGHT", 5, 0);
        label:SetText(dispelType);

        button:SetScript("OnClick", function()
            OpenColorPicker(dispelType);
        end);
    end
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

local function CreateWindow()
    local db = ns.GetSettings();

    local frame = CreateFrame("Frame", "ZartockDispelIndicatorConfig", UIParent, "BackdropTemplate");
    frame:SetWidth(WINDOW_WIDTH);
    frame:SetPoint("CENTER");
    frame:SetFrameStrata("DIALOG");
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    });
    frame:SetBackdropColor(0.05, 0.05, 0.07, 0.95);
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1);

    frame:EnableMouse(true);
    frame:SetMovable(true);
    frame:SetClampedToScreen(true);
    frame:RegisterForDrag("LeftButton");
    frame:SetScript("OnDragStart", frame.StartMoving);
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing);

    -- Lets Escape close the window.
    table.insert(UISpecialFrames, "ZartockDispelIndicatorConfig");

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge");
    title:SetPoint("TOP", 0, -14);
    title:SetText("Zartock Dispel Indicator");

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton");
    close:SetPoint("TOPRIGHT", -2, -2);

    -- Leave room around the preview for the glow.
    local y = -58;

    y = y - CreatePreviewRow(frame, y) - 30;

    CreateHeader(frame, "Border", y);
    y = y - 22;

    CreateSlider(frame, y, {
        column = 1,
        label = "Thickness",
        min = 1, max = 12, step = 1,
        get = function() return db.thickness; end,
        set = function(value) db.thickness = value; end,
        format = function(value) return string.format("%d px", value); end,
    });

    CreateSlider(frame, y, {
        column = 2,
        label = "Frame tint",
        min = 0, max = 100, step = 5,
        get = function() return db.fillAlpha * 100; end,
        set = function(value) db.fillAlpha = value / 100; end,
        format = function(value) return value == 0 and "off" or string.format("%d%%", value); end,
    });
    y = y - 54;

    CreateHeader(frame, "Glow", y);
    y = y - 22;

    CreateSlider(frame, y, {
        column = 1,
        label = "Size",
        min = 0, max = 24, step = 1,
        get = function() return db.glowSize; end,
        set = function(value) db.glowSize = value; end,
        format = function(value) return value == 0 and "off" or string.format("%d px", value); end,
    });

    CreateSlider(frame, y, {
        column = 2,
        label = "Strength",
        min = 10, max = 100, step = 5,
        get = function() return db.glowAlpha * 100; end,
        set = function(value) db.glowAlpha = value / 100; end,
        format = function(value) return string.format("%d%%", value); end,
    });
    y = y - 54;

    CreateHeader(frame, "Border and glow animation", y);
    y = y - 20;

    -- Shows only the sliders that apply to the chosen animation.
    local showFrequency, showPulseDepth, showDashLength;

    local function UpdateAnimationSliders()
        showFrequency(db.animation ~= "none");
        showPulseDepth(db.animation == "pulse");
        showDashLength(db.animation == "ripple");
    end

    CreateChoiceRow(frame, y, {
        choices = {
            { "pulse", "Pulse" },
            { "ripple", "Ripple" },
            { "none", "None" },
        },
        get = function() return db.animation; end,
        set = function(value)
            db.animation = value;
            UpdateAnimationSliders();
        end,
    });
    y = y - 32;

    -- One pulse is a fade out plus a fade back in, so two fade durations. A
    -- ripple moves on by one dash in the same time.
    showFrequency = CreateSlider(frame, y, {
        column = 1,
        label = "Frequency",
        min = 0.25, max = 5, step = 0.25,
        get = function() return 1 / (2 * db.pulseDuration); end,
        set = function(value) db.pulseDuration = 1 / (2 * value); end,
        format = function(value) return string.format("%.2f per second", value); end,
    });

    -- These two share a spot: only one of them is ever shown.
    showPulseDepth = CreateSlider(frame, y, {
        column = 2,
        label = "Fades down to",
        min = 0, max = 90, step = 5,
        get = function() return db.pulseMinAlpha * 100; end,
        set = function(value) db.pulseMinAlpha = value / 100; end,
        format = function(value) return string.format("%d%%", value); end,
    });

    showDashLength = CreateSlider(frame, y, {
        column = 2,
        label = "Dash length",
        min = 4, max = 30, step = 1,
        get = function() return db.dashLength; end,
        set = function(value) db.dashLength = value; end,
        format = function(value) return string.format("%d px", value); end,
    });
    y = y - 54;

    controls[#controls + 1] = UpdateAnimationSliders; -- for "Defaults"
    UpdateAnimationSliders();

    CreateHeader(frame, "Colour by debuff type (click to change)", y);
    y = y - 24;

    CreateColorRow(frame, y);
    y = y - 42;

    CreateHeader(frame, "Which debuffs", y);
    y = y - 20;

    CreateCheckbox(frame, y, {
        label = "Only debuffs I can dispel myself",
        get = function() return db.show == "mine"; end,
        set = function(checked) db.show = checked and "mine" or "all"; end,
    });
    y = y - 40;

    CreateHeader(frame, "Abolish Disease / Abolish Poison", y);
    y = y - 20;

    CreateCheckbox(frame, y, {
        label = "Show an icon while it is on the unit",
        get = function() return db.abolishIcon; end,
        set = function(checked) db.abolishIcon = checked; end,
    });
    y = y - 32;

    CreateSlider(frame, y, {
        column = 1,
        label = "Icon size",
        min = 8, max = 32, step = 1,
        get = function() return db.abolishIconSize; end,
        set = function(value) db.abolishIconSize = value; end,
        format = function(value) return string.format("%d px", value); end,
    });
    y = y - 54;

    local note = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall");
    note:SetPoint("TOPLEFT", PADDING, y);
    note:SetWidth(CONTENT_WIDTH);
    note:SetJustifyH("LEFT");
    note:SetText("The preview updates straight away. Your party and raid frames use the new settings after you press Reload UI.");
    y = y - 36;

    local defaults = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
    defaults:SetSize(110, 24);
    defaults:SetPoint("TOPLEFT", PADDING, y);
    defaults:SetText("Defaults");
    defaults:SetScript("OnClick", function()
        ns.ResetSettings();
        for _, refresh in ipairs(controls) do
            refresh();
        end
        RefreshPreview();
    end);

    local reload = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
    reload:SetSize(110, 24);
    reload:SetPoint("TOPRIGHT", -PADDING, y);
    reload:SetText("Reload UI");
    reload:SetScript("OnClick", ReloadUI);
    y = y - 24;

    frame:SetHeight(-y + PADDING);
    frame:Hide();

    return frame;
end

function ns.ToggleConfig()
    if not window then
        window = CreateWindow();
    end

    if window:IsShown() then
        window:Hide();
    else
        RefreshPreview();
        window:Show();
    end
end
