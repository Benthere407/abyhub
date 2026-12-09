--[[
    abymoblights - part of abyhub.

    Shows the Abyssea lights each mob can give, as coloured circles above its name:
      pink = Pearlescent, blue = Azure, red = Ruby, orange = Amber, plus "Eb+" (Ebon) on NMs.
    Per-mob values live in abymoblightsdata.lua. Your own light totals come from abyhub
    (abyhub calls M.set_light_source), so capped lights grey out.

    abyhub wires it up:
      local moblights = require('abymoblights')
      moblights.set_light_source(function (key) return value_or_nil end)
      /aby ml ...  ->  moblights.command(args)
    The module registers its own d3d_beginscene / d3d_present callbacks.
--]]

require('common');
local chat     = require('chat');
local ffi      = require('ffi');
local bit      = require('bit');
local imgui    = require('imgui');
local d3d      = require('d3d8');
local data     = require('abymoblightsdata');

local M = {};

--------------------------------------------------------------------------------
-- Settings (saved next to abyhub's own, in abymoblights_settings.lua)
--------------------------------------------------------------------------------
local defaults = {
    enabled      = true,
    range        = 25.0,   -- yalms
    height       = 2.4,    -- yalms above the mob's feet (raise to clear the name plate)
    font_size    = 14,
    only_target  = false,  -- true = label only your current target
    show_zero    = true,   -- show lights the mob gives 0 of
    show_pearl   = true,
    show_ebon    = true,
    dim_capped   = false,  -- grey out lights you have already capped
    background   = true,
    offset_x     = 0,      -- screen pixels, + = right
    offset_y     = 0,      -- screen pixels, + = up
    feet_ring    = false,  -- circle on the ground under each labelled mob
    ring_size    = 1.0,    -- marker size: radius = hitbox x size + 0.5 yalms
    ring_range   = 25.0,   -- only mobs this close (yalms) get a ring
    ring_shape   = 'circle',   -- circle / square / diamond / triangle / hexagon / star
    ring_style   = 'solid',    -- abymarker.DESIGNS
    ring_border  = true,
    ring_thick   = 1.0,        -- dot size of the line
    ring_accent  = 'white',    -- second colour (inner lines, comet heads, sigil)
    ring_speed   = 1.0,        -- animation speed
    ring_walls   = false,      -- true: walls hide the marker (VanaCore sprites only)
    ring_color   = 'accent',   -- palette key (RING_PALETTE)
    ring_nm_color = 'gold',    -- border colour on NMs
    ring_fill    = true,
    ring_fill_color = 'match', -- 'match' = same colour as the border
    ring_fill_alpha = 0.12,
    ring_target_bold = true,   -- thicker border on your target
};
local KEY_ORDER = { 'enabled', 'range', 'height', 'font_size', 'only_target', 'show_zero',
                    'show_pearl', 'show_ebon', 'dim_capped', 'background',
                    'offset_x', 'offset_y', 'feet_ring', 'ring_size', 'ring_range',
                    'ring_shape', 'ring_style', 'ring_border', 'ring_thick', 'ring_color', 'ring_nm_color',
                    'ring_fill', 'ring_fill_color', 'ring_fill_alpha', 'ring_target_bold',
                    'ring_accent', 'ring_speed', 'ring_walls' };

local s = {};
for k, v in pairs(defaults) do s[k] = v; end
local caches_dirty = true   -- any setting change: rebuild the cached labels and mob list

local function settings_file()
    return ('%s/abymoblights_settings.lua'):format(addon.path);
end

local settings = {};

function settings.save()
    caches_dirty = true;
    pcall(function()
        local f = io.open(settings_file(), 'w');
        if (not f) then return; end
        local parts = {};
        for _, k in ipairs(KEY_ORDER) do local v = s[k];
            parts[#parts + 1] = ('%s = %s'):format(k, type(v) == 'string' and ('%q'):format(v) or tostring(v)); end
        f:write('return { ' .. table.concat(parts, ', ') .. ' }\n');
        f:close();
    end);
end

function settings.reload()
    local ok, t = pcall(dofile, settings_file());
    for k, v in pairs(defaults) do s[k] = v; end
    if (ok and type(t) == 'table') then
        for k, v in pairs(defaults) do
            if (type(t[k]) == type(v)) then s[k] = t[k]; end
        end
    end
end

function settings.reset()
    for k, v in pairs(defaults) do s[k] = v; end
    settings.save();
end

settings.reload();


--------------------------------------------------------------------------------
-- Light definitions (draw order)
--------------------------------------------------------------------------------
local LIGHTS = {
    pearl = { tag = 'Pe', name = 'Pearlescent', color = { 1.00, 0.45, 0.75, 1.0 }, how = 'melee / DoT kill' },   -- pink
    azure = { tag = 'Az', name = 'Azure',       color = { 0.16, 0.42, 0.95, 1.0 }, how = 'spell kill' },        -- blue
    ruby  = { tag = 'Ru', name = 'Ruby',        color = { 0.85, 0.12, 0.16, 1.0 }, how = 'physical WS kill' },  -- red
    amber = { tag = 'Am', name = 'Amber',       color = { 1.00, 0.55, 0.05, 1.0 }, how = 'magical WS kill' },   -- orange
    ebon  = { tag = 'Eb', name = 'Ebon',        color = { 0.72, 0.55, 0.95, 1.0 }, how = 'NM kill' },
};
local GREY = { 0.45, 0.45, 0.50, 1.0 };

-- Label backing: the grey slate of abyhub's on-screen lights bar / key item panel, accent border.
local CARD = { fill = { 0.165, 0.180, 0.247, 0.96 }, border = { 0.490, 0.557, 1.000, 0.33 } };
pcall(function()
    local a = require('abytheme').HUD.accent;
    CARD.border = { a[1], a[2], a[3], 0.33 };
end);
local NM_COLOR = { 1.00, 0.85, 0.35, 1.0 };

--------------------------------------------------------------------------------
-- Your current lights come from abyhub (exact after a /heal check, estimated
-- between checks). mine[key] -> number or nil when unknown.
--------------------------------------------------------------------------------
local light_source = function (key) return nil; end
function M.set_light_source(fn) if (type(fn) == 'function') then light_source = fn; end end

local mine = setmetatable({}, { __index = function (_, key)
    local ok, v = pcall(light_source, key);
    return ok and tonumber(v) or nil;
end });

local function is_capped(key)
    local v = mine[key];
    return v ~= nil and v >= (data.caps[key] or 9999);
end


--------------------------------------------------------------------------------
-- World -> screen (same approach as the distance addon)
--------------------------------------------------------------------------------
local proj = { ok = false, m = nil, w = 1920, h = 1080, flip = 1, variant = 1, up = -1 };
local cached = { view = nil, prj = nil };

local function flatten(m)
    if (m == nil) then return nil; end
    local flat = {};
    if (type(m) == 'cdata') then
        local ok = pcall(function()
            local p = ffi.cast('float*', m);
            for i = 0, 15 do flat[i + 1] = tonumber(p[i]); end
        end);
        if (ok and flat[16] ~= nil) then return flat; end
    end
    flat = {};
    local ok = pcall(function()
        for r = 0, 3 do for c = 0, 3 do flat[r * 4 + c + 1] = tonumber(m.m[r][c]); end end
    end);
    if (ok and flat[16] ~= nil) then return flat; end
    flat = {};
    ok = pcall(function()
        for r = 1, 4 do for c = 1, 4 do flat[(r - 1) * 4 + c] = tonumber(m['_' .. r .. c]); end end
    end);
    if (ok and flat[16] ~= nil) then return flat; end
    return nil;
end

local function is_identity(f)
    local id = { 1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1 };
    for i = 1, 16 do
        if (f[i] == nil or f[i] ~= f[i]) then return true; end
        if (math.abs(f[i] - id[i]) > 1e-5) then return false; end
    end
    return true;
end

local function check_view(f)
    return math.abs(f[4]) < 1e-4 and math.abs(f[8]) < 1e-4 and math.abs(f[12]) < 1e-4 and math.abs(f[16] - 1) < 1e-3;
end

local function check_prj(f)
    return math.abs(f[16]) < 1e-4 and math.abs(f[12]) > 1e-4;
end

local function read_matrix(dev, state_name, state_num, check)
    local lax = nil;
    local states = { state_num };
    pcall(function() table.insert(states, 1, ffi.C[state_name]); end);
    local attempts = {
        function(st) local b = ffi.new('float[16]'); dev:GetTransform(st, ffi.cast('void*', b)); return b; end,
        function(st) local b = ffi.new('D3DMATRIX'); dev:GetTransform(st, b); return b; end,
        function(st) local a, b = dev:GetTransform(st); if (type(a) == 'number') then return b; end return a; end,
        function(st) local b = ffi.new('float[16]'); dev:GetTransform(st, b); return b; end,
    };
    for _, st in ipairs(states) do
        for _, fn in ipairs(attempts) do
            local ok, res = pcall(fn, st);
            if (ok) then
                local flat = flatten(res);
                if (flat ~= nil and not is_identity(flat)) then
                    if (check == nil or check(flat)) then return flat; end
                    lax = lax or flat;
                end
            end
        end
    end
    return lax;
end

local function mat_mul(a, b)
    local o = {};
    for r = 0, 3 do
        for c = 0, 3 do
            local sum = 0;
            for k = 0, 3 do sum = sum + a[r * 4 + k + 1] * b[k * 4 + c + 1]; end
            o[r * 4 + c + 1] = sum;
        end
    end
    return o;
end

local function update_projection()
    local ok, dev = pcall(d3d.get_device);
    if (ok and dev ~= nil) then
        local v = read_matrix(dev, 'D3DTS_VIEW', 2, check_view);
        local p = read_matrix(dev, 'D3DTS_PROJECTION', 3, check_prj);
        if (v ~= nil) then cached.view = v; end
        if (p ~= nil) then cached.prj = p; end
    end
    if (cached.view ~= nil and cached.prj ~= nil) then
        proj.m = mat_mul(cached.view, cached.prj);
        proj.ok = true;
    else
        proj.ok = false;
    end
end

local function w2s(x, y, z)
    local m = proj.m;
    local cw = (x * m[4] + y * m[8] + z * m[12] + m[16]) * proj.flip;
    if (cw < 0.1) then return nil; end
    local cx = x * m[1] + y * m[5] + z * m[9]  + m[13];
    local cy = x * m[2] + y * m[6] + z * m[10] + m[14];
    return (cx / cw * 0.5 + 0.5) * proj.w, (1.0 - (cy / cw * 0.5 + 0.5)) * proj.h;
end

-- FFXI axis order differs between sources; pick the variant that puts the
-- player near the middle of the screen.
local variants = {};
for _, hsrc in ipairs({ 'z', 'y' }) do
    for _, hs in ipairs({ -1, 1 }) do
        for _, vs in ipairs({ 1, -1 }) do
            variants[#variants + 1] = { h = hsrc, hs = hs, vs = vs };
        end
    end
end

local function variant_pos(k, x, y, z)
    local v = variants[k];
    local height, other = z, y;
    if (v.h == 'y') then height, other = y, z; end
    return x, v.hs * height, v.vs * other;
end

local function world_pos(x, y, z) return variant_pos(proj.variant, x, y, z); end

local function calibrate(px, py, pz)
    local best, best_flip, best_score = proj.variant, proj.flip, math.huge;
    for _, fl in ipairs({ 1, -1 }) do
        proj.flip = fl;
        for k = 1, #variants do
            local sx, sy = w2s(variant_pos(k, px, py, pz));
            if (sx ~= nil) then
                local dx, dy = sx - proj.w * 0.5, sy - proj.h * 0.6;
                local score = dx * dx + dy * dy;
                if (score < best_score) then best, best_flip, best_score = k, fl, score; end
            end
        end
    end
    proj.variant, proj.flip = best, best_flip;

    local ux, uy, uz = world_pos(px, py, pz);
    local _, y0 = w2s(ux, uy, uz);
    local _, y1 = w2s(ux, uy + 1, uz);
    if (y0 ~= nil and y1 ~= nil and y0 ~= y1) then proj.up = (y1 < y0) and 1 or -1; end
end

--------------------------------------------------------------------------------
-- Building a mob's label
--------------------------------------------------------------------------------
local function current_zone()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return party and tonumber(party:GetMemberZone(0)) or 0;
end

-- Returns a list of { key, text } segments, plus is_nm / known flags.
local function mob_lights(zone, name)
    local lname = name:lower();
    local row   = zone.mobs[lname];
    local is_nm = zone.nms[lname] == true;
    local segs  = {};

    if (s.show_pearl) then
        segs[#segs + 1] = { 'pearl', tostring(is_nm and data.pearl_nm or data.pearl_normal) };
    end
    if (row ~= nil) then
        local keys = { 'azure', 'ruby', 'amber' };
        for i, key in ipairs(keys) do
            local v = row[i];
            if (s.show_zero or v ~= 0) then segs[#segs + 1] = { key, tostring(v) }; end
        end
    end
    if (is_nm and s.show_ebon) then
        segs[#segs + 1] = { 'ebon', '+' };
    end
    return segs, is_nm, row ~= nil;
end

local base_font = 13;

local function text_w(t)
    local a, b = imgui.CalcTextSize(t);
    if (type(a) == 'table') then return a.x or a[1], a.y or a[2]; end
    return a, b;
end

local OUTLINE = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } };
local function outlined(draw, x, y, text, col)
    local oc = imgui.GetColorU32({ 0, 0, 0, 1 });
    for _, d in ipairs(OUTLINE) do draw:AddText({ x + d[1], y + d[2] }, oc, text); end
    draw:AddText({ x, y }, imgui.GetColorU32(col), text);
end

-- Draw a row of segments centred on cx, bottom edge at by. Returns its height.
-- A part is { text, color, badge, gap }: badge parts are a filled circle in `color` with the
-- text (the light amount) inside it, in white; wide text such as 16-128 makes a pill instead.
local BADGE_PAD = 3;   -- px between the number and the circle's edge
local function draw_row(draw, cx, by, parts)
    local total, th = 0, 0;
    for _, p in ipairs(parts) do
        if (p.tw == nil) then p.tw, p.th = text_w(p.text); end   -- cached with the label
        th = math.max(th, p.th);
    end
    local d = th + BADGE_PAD * 2;   -- badge height = circle diameter
    for _, p in ipairs(parts) do
        p.w = p.badge and math.max(d, p.tw + BADGE_PAD * 2 + 4) or p.tw;
        total = total + p.w + (p.gap or 0);
    end
    local rh = math.max(th, d);
    local x, y = cx - total / 2, by - rh;
    if (s.background) then
        -- Same card fill and accent border as abyhub's lights bar / key item panel.
        local x0, y0, x1, y1 = x - 7, y - 4, x + total + 7, y + rh + 4;
        draw:AddRectFilled({ x0, y0 }, { x1, y1 }, imgui.GetColorU32(CARD.fill), 6);
        draw:AddRect({ x0 + 0.5, y0 + 0.5 }, { x1 - 0.5, y1 - 0.5 }, imgui.GetColorU32(CARD.border), 6, 0, 1.0);
    end
    local mid = y + rh / 2;
    for _, p in ipairs(parts) do
        if (p.badge) then
            local fill   = imgui.GetColorU32(p.color);
            local border = imgui.GetColorU32({ 0, 0, 0, 0.85 });
            if (p.w <= d + 0.5) then
                local ccx = x + p.w / 2;
                draw:AddCircleFilled({ ccx, mid }, d / 2, fill, 24);
                draw:AddCircle({ ccx, mid }, d / 2, border, 24, 1.0);
            else
                draw:AddRectFilled({ x, mid - d / 2 }, { x + p.w, mid + d / 2 }, fill, d / 2);
                draw:AddRect({ x, mid - d / 2 }, { x + p.w, mid + d / 2 }, border, d / 2, 0, 1.0);
            end
            if (p.text ~= '') then
                outlined(draw, x + (p.w - p.tw) / 2, mid - p.th / 2, p.text, { 1, 1, 1, 1 });
            end
        else
            outlined(draw, x, mid - p.th / 2, p.text, p.color);
        end
        x = x + p.w + (p.gap or 0);
    end
    return rh + 4;
end

local BADGE_LIGHTS = { pearl = true, azure = true, ruby = true, amber = true };

local function light_color(key)
    return (s.dim_capped and is_capped(key)) and GREY or LIGHTS[key].color;
end

local function label_parts(segs, is_nm, known)
    local parts = {};
    if (is_nm) then parts[#parts + 1] = { text = 'NM', color = NM_COLOR, gap = 8 }; end
    for _, sg in ipairs(segs) do
        local key = sg[1];
        if (BADGE_LIGHTS[key]) then
            parts[#parts + 1] = { text = sg[2], color = light_color(key), badge = true, gap = 5 };
        else
            parts[#parts + 1] = { text = LIGHTS[key].tag .. sg[2], color = light_color(key), gap = 8 };
        end
    end
    if (not known and not is_nm) then
        parts[#parts + 1] = { text = '(no data)', color = GREY };
    end
    return parts;
end

--------------------------------------------------------------------------------
-- Overlay
--------------------------------------------------------------------------------
local overlay_flags = bit.bor(
    ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoInputs, ImGuiWindowFlags_NoBackground,
    ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoBringToFrontOnFocus, ImGuiWindowFlags_NoNav);


-- Ground marker under a mob: abymarker.lua (Beacon-style dots; world sprites in VanaCore).
local marker = require('abymarker');
M.RING_PALETTE = marker.PALETTE;
M.RING_SHAPES  = marker.SHAPES;
M.RING_STYLES  = marker.DESIGNS;
M.marker_world = function () return marker.available(); end
function M.draw_preview(draw, cx, cy, px_per_yalm, is_nm)
    marker.preview(draw, s, cx, cy, px_per_yalm, 0.5, is_nm);
end

-- Labels are built once per mob name and reused; which mobs are near is refreshed five
-- times a second (and at once when your target changes). Positions follow every frame.
local label_cache = {};
local mobs = { at = -10, list = {}, target = -1, zone = -1, caps = nil };

-- The zone's light table while there is anything to draw, else nil (no work at all).
local function active_zone()
    if (not (s.enabled or s.feet_ring)) then return nil, 0; end
    local zid = current_zone();
    return data.zones[zid], zid;
end

local function caps_signature()
    return (is_capped('pearl') and '1' or '0') .. (is_capped('azure') and '1' or '0')
        .. (is_capped('ruby') and '1' or '0') .. (is_capped('amber') and '1' or '0') .. (is_capped('ebon') and '1' or '0');
end

local function label_for(zone, name)
    local c = label_cache[name];
    if (c == nil) then
        local segs, is_nm, known = mob_lights(zone, name);
        c = { show = (#segs > 0 or is_nm), is_nm = is_nm };
        if (c.show) then c.parts = label_parts(segs, is_nm, known); end
        label_cache[name] = c;
    end
    return c;
end

local function refresh_mobs(ent, me, target, zone)
    local label2 = s.range * s.range;
    local ring_r = tonumber(s.ring_range) or s.range;
    local ring2  = s.feet_ring and ring_r * ring_r or 0;
    local range2 = math.max(s.enabled and label2 or 0, ring2);
    local list = {};
    for i = 1, 0x3FF do
        if (i ~= me and (not s.only_target or i == target)) then
            local d2 = ent:GetDistance(i);
            if (d2 > 0 and d2 <= range2
                and bit.band(ent:GetSpawnFlags(i), 0x10) ~= 0
                and bit.band(ent:GetRenderFlags0(i), 0x200) ~= 0
                and ent:GetHPPercent(i) > 0) then
                local name = ent:GetName(i);
                if (name ~= nil and name ~= '') then
                    local c = label_for(zone, name);
                    if (c.show) then
                        local hb = nil;
                        if (s.feet_ring and d2 <= ring2) then pcall(function() hb = ent:GetModelHitboxSize(i); end); end
                        list[#list + 1] = { i = i, c = c, label = s.enabled and d2 <= label2,
                                            ring = s.feet_ring and d2 <= ring2, hb = hb };
                    end
                end
            end
        end
    end
    mobs.list = list;
end

local function render_overlay_inner()
    local zone, zid = active_zone();
    if (zone == nil or not proj.ok) then mobs.list = {}; return; end

    local mm    = AshitaCore:GetMemoryManager();
    local party = mm:GetParty();
    if (party:GetMemberIsActive(0) == 0 or party:GetMemberServerId(0) == 0) then return; end

    local ent    = mm:GetEntity();
    local me     = party:GetMemberTargetIndex(0);
    local target = mm:GetTarget():GetTargetIndex(0);

    local ok, ds = pcall(function() return imgui.GetIO().DisplaySize; end);
    if (ok and ds ~= nil) then proj.w, proj.h = ds.x or ds[1], ds.y or ds[2]; end

    local now = os.clock();
    if (caches_dirty or zid ~= mobs.zone or target ~= mobs.target or now - mobs.at >= 0.2) then
        local caps = caps_signature();
        if (caches_dirty or zid ~= mobs.zone or caps ~= mobs.caps) then label_cache = {}; end
        caches_dirty = false;
        mobs.at, mobs.zone, mobs.target, mobs.caps = now, zid, target, caps;
        calibrate(ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me));
        refresh_mobs(ent, me, target, zone);
    end
    if (#mobs.list == 0) then return; end

    imgui.SetNextWindowPos({ 0, 0 });
    imgui.SetNextWindowSize({ proj.w, proj.h });
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    if (imgui.Begin('##abymoblights_overlay', true, overlay_flags)) then
        imgui.SetWindowFontScale(1.0);
        base_font = imgui.GetFontSize();
        imgui.SetWindowFontScale(s.font_size / base_font);
        local draw = imgui.GetWindowDrawList();
        local ox, oy = tonumber(s.offset_x) or 0, tonumber(s.offset_y) or 0;
        local up = proj.up * s.height;

        for _, m in ipairs(mobs.list) do
            local i = m.i;
            if (ent:GetHPPercent(i) > 0) then
                local mx, my, mz = world_pos(ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i));
                if (m.ring) then
                    local okm, drawn = pcall(marker.mob, s, i, m.c.is_nm, i == target);
                    if (not okm) then marker.disable(drawn); drawn = false; end
                    if (not drawn) then
                        marker.draw_imgui(draw, s, function (dx, dz) return w2s(mx + dx, my, mz + dz); end,
                            m.hb, m.c.is_nm, i == target);
                    end
                end
                if (m.label) then
                    local sx, sy = w2s(mx, my + up, mz);
                    if (sx ~= nil) then draw_row(draw, sx + ox, sy - oy, m.c.parts); end
                end
            end
        end
    end
    imgui.End();
    imgui.PopStyleVar(2);
end

-- Markers left over from last frame are hidden by frame_end unless drawn again.
local function render_overlay()
    pcall(marker.frame_begin, s);
    local ok, err = pcall(render_overlay_inner);
    pcall(marker.frame_end);
    if (not ok) then error(err); end
end

--------------------------------------------------------------------------------
-- Read-only views for abyhub's MOB LIGHTS tab (abyhub draws all the menus).
--------------------------------------------------------------------------------
M.data         = data;
M.LIGHTS       = LIGHTS;
M.defaults     = defaults;
M.ZONE_ORDER   = { { 15, 'Konschtat' }, { 132, 'La Theine' }, { 45, 'Tahrongi' } };
M.current_zone = function () return current_zone(); end
M.camera_ok    = function () return proj.ok == true; end

--------------------------------------------------------------------------------
-- Commands (abyhub passes /aby ml <args...> here) and events
--------------------------------------------------------------------------------
local function msg(t) print(chat.header(addon.name):append(chat.message(t))); end

M.HELP = {
    '/aby ml                      open the MOB LIGHTS tab',
    '/aby ml on | off             mob light circles on / off',
    '/aby ml target               only label your target',
    '/aby ml range | height <y>   label range / height (yalms)',
};

-- For abyhub's MOB LIGHTS tab: read / change an option, put everything back to default.
function M.get(key) return s[key]; end
function M.set(key, v)
    if (defaults[key] ~= nil and type(v) == type(defaults[key])) then s[key] = v; settings.save(); end
end
function M.reset() settings.reset(); end

function M.command(args)
    local sub = (args[1] or ''):lower();
    if (sub == 'on' or sub == 'off' or sub == 'toggle') then
        if (sub == 'toggle') then s.enabled = not s.enabled; else s.enabled = (sub == 'on'); end
        settings.save();
        msg('Mob lights ' .. (s.enabled and 'on' or 'off'));
    elseif (sub == 'target') then
        s.only_target = not s.only_target; settings.save();
        msg('Mob lights, only target: ' .. tostring(s.only_target));
    elseif (sub == 'range' and tonumber(args[2])) then
        s.range = math.max(1, math.min(50, tonumber(args[2]))); settings.save();
        msg(('Mob lights range: %.0f yalms'):format(s.range));
    elseif (sub == 'height' and tonumber(args[2])) then
        s.height = tonumber(args[2]); settings.save();
        msg(('Mob lights height: %.1f'):format(s.height));
    else
        for _, l in ipairs(M.HELP) do msg('  ' .. l); end
    end
end

ashita.events.register('unload', 'abymoblights_unload', function ()
    pcall(marker.destroy);
    settings.save();
end);

-- The camera is only read while there's something to draw (labels or markers on, in Abyssea).
ashita.events.register('d3d_beginscene', 'abymoblights_beginscene', function ()
    if (active_zone() ~= nil) then update_projection(); end
end);

ashita.events.register('d3d_present', 'abymoblights_present', function ()
    if (active_zone() ~= nil) then update_projection(); end
    render_overlay();
end);

return M;
