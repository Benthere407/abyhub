--[[
    abymarker - the ground marker under mobs, part of abyhub (used by abymoblights.lua).

    Built the way Beacon draws its ground styles: each design is a pattern of soft dots lying
    on the ground round the mob, sized from the mob's hitbox. In VanaCore the dots are real
    world sprites (vana.world, like Beacon's engine.lua), so they sit on the ground with proper
    depth. Without vana it falls back to ImGui dots projected by abymoblights.

    The vana calls live here, not in abyhub.lua, for the same reason Beacon keeps them in
    engine.lua: a `vana` call in the main file would make abyhub a VanaCore addon.
--]]

local imgui = require('imgui');

local M = {};

local sin, cos, sqrt, ceil, min, max, floor = math.sin, math.cos, math.sqrt, math.ceil, math.min, math.max, math.floor;
local TWO_PI = math.pi * 2;
local GOLDEN = 2.39996;
local GAP    = 0.26;          -- yalms between a line's dots, so they read as a line (Beacon's)

--------------------------------------------------------------------------------
-- Choices shown in abyhub's GROUND MARKER section
--------------------------------------------------------------------------------
M.PALETTE = {
    { 'accent', 'Periwinkle', { 0.490, 0.557, 1.000 } },
    { 'white',  'White',      { 0.950, 0.960, 1.000 } },
    { 'red',    'Red',        { 1.000, 0.300, 0.320 } },
    { 'orange', 'Orange',     { 1.000, 0.580, 0.150 } },
    { 'gold',   'Gold',       { 1.000, 0.850, 0.350 } },
    { 'green',  'Green',      { 0.400, 0.920, 0.550 } },
    { 'cyan',   'Cyan',       { 0.300, 0.880, 0.950 } },
    { 'blue',   'Blue',       { 0.250, 0.500, 1.000 } },
    { 'purple', 'Amethyst',   { 0.643, 0.361, 1.000 } },
    { 'pink',   'Pink',       { 1.000, 0.450, 0.750 } },
};
pcall(function()
    local a = require('abytheme').HUD.accent;
    M.PALETTE[1][3] = { a[1], a[2], a[3] };
end);
local PAL, HEX = {}, {};
for _, p in ipairs(M.PALETTE) do
    PAL[p[1]] = p[3];
    HEX[p[1]] = ('#%02X%02X%02X'):format(p[3][1] * 255 + 0.5, p[3][2] * 255 + 0.5, p[3][3] * 255 + 0.5);
end

M.SHAPES = { { 'circle', 'Circle' }, { 'square', 'Square' }, { 'diamond', 'Diamond' },
             { 'triangle', 'Triangle' }, { 'hexagon', 'Hexagon' }, { 'star', 'Star' } };

-- Designs: the first five follow the SHAPE; the rest are Beacon's ground styles.
M.DESIGNS = {
    { 'solid',   'Solid',   'one clean line' },
    { 'dashed',  'Dashed',  'a broken line' },
    { 'double',  'Double',  'an outer line and an inner one in the second colour' },
    { 'halo',    'Halo',    'one breathing line with a soft glow' },
    { 'ripple',  'Ripple',  'lines spreading outward' },
    { 'sigil',   'Sigil',   'turning hexagram circle' },
    { 'compass', 'Compass', 'four marks closing in' },
    { 'bloom',   'Bloom',   'rotating flower' },
    { 'embers',  'Embers',  'a swirl of twinkling dots' },
    { 'orbit',   'Orbit',   'three comets circling' },
};
local DESIGN_OK = {};
for _, d in ipairs(M.DESIGNS) do DESIGN_OK[d[1]] = true; end

--------------------------------------------------------------------------------
-- Shapes: unit outlines (radius 1), sampled evenly along their length
--------------------------------------------------------------------------------
local corner_cache, sample_cache, edge_cache = {}, {}, {};

local function corners(shape)
    if (corner_cache[shape]) then return corner_cache[shape]; end
    local function poly(n, a0, inner)
        local c, m = {}, inner and n * 2 or n;
        for k = 0, m - 1 do
            local a = a0 + k / m * TWO_PI;
            local rr = (inner and k % 2 == 1) and inner or 1;
            c[#c + 1] = { cos(a) * rr, sin(a) * rr };
        end
        return c;
    end
    local c;
    if (shape == 'square') then c = poly(4, math.pi / 4);
    elseif (shape == 'diamond') then c = poly(4, 0);
    elseif (shape == 'triangle') then c = poly(3, -math.pi / 2);
    elseif (shape == 'hexagon') then c = poly(6, 0);
    elseif (shape == 'star') then c = poly(5, -math.pi / 2, 0.45);
    else c = false; end   -- circle
    corner_cache[shape] = c;
    return c;
end

-- Point at fraction f (0..1) round the unit outline.
local function along(shape, f)
    f = f % 1;
    local c = corners(shape);
    if (not c) then
        local a = f * TWO_PI;
        return cos(a), sin(a);
    end
    local n = #c;
    -- edge lengths, worked out once per shape (orbit asks for ~70 points per mob each frame)
    local lens = edge_cache[shape];
    if (lens == nil) then
        lens = { total = 0 };
        for i = 1, n do
            local p, q = c[i], c[i % n + 1];
            lens[i] = sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2);
            lens.total = lens.total + lens[i];
        end
        edge_cache[shape] = lens;
    end
    local d = f * lens.total;
    for i = 1, n do
        if (d <= lens[i] or i == n) then
            local p, q = c[i], c[i % n + 1];
            local t = lens[i] > 0 and min(d / lens[i], 1) or 0;
            return p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t;
        end
        d = d - lens[i];
    end
end

local function samples(shape, n)
    local key = shape .. n;
    if (sample_cache[key]) then return sample_cache[key]; end
    local pts = {};
    for i = 0, n - 1 do
        local x, y = along(shape, i / n);
        pts[#pts + 1] = { x, y };
    end
    sample_cache[key] = pts;
    return pts;
end

-- Outline length of the unit shape (for how many dots a line needs).
local function unit_length(shape)
    local pts = samples(shape, 96);
    local total = 0;
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1];
        total = total + sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2);
    end
    return total;
end
local length_cache = {};

--------------------------------------------------------------------------------
-- Patterns. g: t (seconds), r (yalms), size, shape, thick, emit(dx, dy, scale, alpha, second)
--------------------------------------------------------------------------------
local function ring(g, r, spin, alpha, second, scale, wave, dashed, shape)
    shape = shape or g.shape;
    length_cache[shape] = length_cache[shape] or unit_length(shape);
    local gap = GAP * g.size;
    local n = min(ceil(length_cache[shape] * r / gap), 64);
    n = max(n, 8);
    local s = max(length_cache[shape] * r / n / gap, 1) * (scale or 1) * g.thick;
    local pts = samples(shape, n);
    local cs, sn = cos(spin), sin(spin);
    for i = 1, n do
        if (not dashed or floor((i - 1) / 3) % 2 == 0) then
            local p = pts[i];
            local x, y = (p[1] * cs - p[2] * sn) * r, (p[1] * sn + p[2] * cs) * r;
            local shade = wave and (0.7 + 0.3 * sin(i / n * TWO_PI * 3 + g.t * 2)) or 1;
            g.emit(x, y, s, alpha * shade, second);
        end
    end
end

local function line(g, x1, y1, x2, y2, alpha, second, scale)
    local gap = GAP * g.size;
    local n = min(ceil(sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / gap), 16);
    for i = 0, n - 1 do
        local f = i / n;
        g.emit(x1 + (x2 - x1) * f, y1 + (y2 - y1) * f, (scale or 1) * g.thick, alpha, second);
    end
end

local function triangle(g, r, spin, alpha, second)
    for i = 0, 2 do
        local a, b = spin + i / 3 * TWO_PI, spin + (i + 1) / 3 * TWO_PI;
        line(g, cos(a) * r, sin(a) * r, cos(b) * r, sin(b) * r, alpha, second, 0.8);
    end
end

local DRAW = {};
DRAW.solid  = function (g) ring(g, g.r, 0, 0.95, false, 1); end
DRAW.dashed = function (g) ring(g, g.r, g.t * 0.3, 0.95, false, 1, false, true); end
DRAW.double = function (g)
    ring(g, g.r, 0, 0.95, false, 1);
    ring(g, g.r * 0.72, 0, 0.85, true, 0.75);
end
DRAW.halo = function (g)
    local swell = 0.5 + 0.5 * sin(g.t * 1.6);
    ring(g, g.r + swell * 0.12, 0, 0.2 + swell * 0.15, false, 2.4);
    ring(g, g.r + swell * 0.12, 0, 0.95, true, 0.75);
end
DRAW.ripple = function (g)
    for i = 0, 2 do
        local life = ((g.t / 2.4) + i / 3) % 1;
        ring(g, g.r + life * 3.2 * g.size * 0.5, 0, (1 - life) * 0.9, false, 0.7);
    end
    ring(g, g.r, 0, 0.8, true, 0.7);
end
DRAW.sigil = function (g)
    local r = g.r * 1.15;
    ring(g, r, -g.t * 0.25, 0.85, false, 0.8, false, false, 'circle');
    ring(g, r * 0.68, g.t * 0.4, 0.7, true, 0.6, false, false, 'circle');
    triangle(g, r, g.t * 0.4, 0.8, true);
    triangle(g, r, g.t * 0.4 + TWO_PI / 6, 0.8, false);
end
DRAW.compass = function (g)
    ring(g, g.r, 0, 0.55, false, 0.7);
    local reach = g.r + 0.7 + 0.3 * sin(g.t * 3);
    for i = 0, 3 do
        local a = i / 4 * TWO_PI + g.t * 0.3;
        local tip, wing = reach - 0.25, reach + 0.35;
        local ax, ay = cos(a), sin(a);
        local px, py = -ay * 0.45, ax * 0.45;
        line(g, ax * tip, ay * tip, ax * wing + px, ay * wing + py, 1, true, 0.85);
        line(g, ax * tip, ay * tip, ax * wing - px, ay * wing - py, 1, true, 0.85);
    end
end
DRAW.bloom = function (g)
    for layer = 0, 1 do
        local spin = g.t * (layer == 0 and 0.35 or -0.25);
        for i = 1, 60 do
            local a = i / 60 * TWO_PI;
            local r = g.r * 1.15 * (0.55 + 0.45 * cos(a * 5));
            local at = a + spin + layer * 0.63;
            g.emit(cos(at) * r, sin(at) * r, 0.8 * g.thick, layer == 0 and 0.9 or 0.65, layer == 1);
        end
    end
end
DRAW.embers = function (g)
    for i = 1, 100 do
        local r = g.r * 1.3 * sqrt(i / 100);
        local a = i * GOLDEN + g.t * 0.3;
        local glow = max(sin(g.t * 2.3 + i * 1.7), 0);
        g.emit(cos(a) * r, sin(a) * r, (0.8 + glow * 0.5) * g.thick, 0.15 + glow * 0.85, i % 4 == 0);
    end
end
DRAW.orbit = function (g)
    ring(g, g.r, 0, 0.3, false, 0.6);
    length_cache[g.shape] = length_cache[g.shape] or unit_length(g.shape);
    local per = GAP * g.size / (length_cache[g.shape] * g.r) * 0.6;   -- tail spacing, as a fraction of the outline
    for k = 0, 2 do
        local head = g.t * 0.38 + k / 3;
        for i = 0, 22 do
            local x, y = along(g.shape, head - i * per);
            g.emit(x * g.r, y * g.r, (1.2 - i * 0.04) * g.thick, (1 - i / 23) ^ 1.4, i < 6);
        end
    end
end

-- The settings a marker needs, from abymoblights' settings table.
local function colours(s, is_nm)
    local first = (is_nm and s.ring_nm_color) or s.ring_color;
    if (PAL[first] == nil) then first = 'accent'; end
    local second = PAL[s.ring_accent] and s.ring_accent or 'white';
    local fill = (s.ring_fill_color == 'match' or PAL[s.ring_fill_color] == nil) and first or s.ring_fill_color;
    return first, second, fill;
end

local g = { t = 0, r = 1, size = 1, thick = 1, shape = 'circle' };

local function setup(s, r, is_target)
    g.t     = os.clock() * (tonumber(s.ring_speed) or 1);
    g.size  = tonumber(s.ring_size) or 1;
    g.r     = r;
    g.shape = s.ring_shape or 'circle';
    if (not corners(g.shape) and g.shape ~= 'circle') then g.shape = 'circle'; end
    g.thick = (tonumber(s.ring_thick) or 1) * ((is_target and s.ring_target_bold) and 1.5 or 1);
    return DRAW[DESIGN_OK[s.ring_style] and s.ring_style or 'solid'];
end

-- Radius round a mob, from its hitbox like Beacon: bigger mobs get a bigger marker.
local function radius_for(s, hitbox)
    return (tonumber(hitbox) or 0.5) * (tonumber(s.ring_size) or 1) + 0.5;
end

--------------------------------------------------------------------------------
-- VanaCore backend: pooled world sprites (Beacon's engine.lua, many mobs at once)
--------------------------------------------------------------------------------
local BEAM_YALMS = 12;
local DOT_PIXELS = 26;
local MAX_DOTS   = 1600;
local MAX_FILLS  = 40;
local GROUND_UP  = 0.05;

local vw = { ok = nil, dots = { used = 0, shown = 0, tint = {} }, fills = { used = 0, shown = 0, tint = {} }, walls = false };
local at = {};
local place = { at = at };

local function vana_ok()
    if (vw.ok ~= nil) then return vw.ok; end
    vw.ok = (type(vana) == 'table' and type(vana.world) == 'table' and type(vana.ui) == 'table'
             and type(vana.ui.image) == 'function' and type(vana.world.place) == 'function'
             and type(vana.game) == 'table' and type(vana.game.entity) == 'function') and true or false;
    return vw.ok;
end
function M.available() return vana_ok(); end

-- Something went wrong with the world sprites: hide them and use the ImGui dots from now on.
function M.disable(err)
    if (vw.ok == false) then return; end
    pcall(M.destroy);
    vw.ok = false;
    print(('[abyhub] ground marker: 3D dots turned off (%s); using screen dots instead.'):format(tostring(err)));
end

local function new_box(pool, w, h)
    local ok, box = pcall(function()
        local b = vana.ui.image({ file = 'images/dot.png', width = w, height = h, visible = false });
        vana.world.place(b, 0, 0, 0, { pivot = 'center', distance = BEAM_YALMS, walls = vw.walls });
        return b;
    end);
    if (not ok or box == nil) then vw.ok = false; return nil; end
    pool[#pool + 1] = box;
    pool.tint[#pool] = nil;
    return box;
end

-- (image objects take no fields of their own, so each pool keeps the colours it set in pool.tint)
local function put(pool, n, x, y, z, scale, color, alpha)
    local box = pool[n];
    at.x, at.y, at.z = x, y, z;
    place.up, place.scale = GROUND_UP, scale;
    vana.world.update(box, place);
    if (pool.tint[n] ~= color) then pool.tint[n] = color; box.color = color; end
    box.opacity = min(max(alpha, 0), 1);
end

local function finish(pool)
    for i = pool.used + 1, pool.shown do
        if (pool[i]) then pool[i].visible = false; end
    end
    pool.shown, pool.used = pool.used, 0;
end

local cur = { x = 0, y = 0, z = 0, first = '#FFFFFF', second = '#FFFFFF' };
local function vana_emit(dx, dy, scale, alpha, second)
    local pool = vw.dots;
    local n = pool.used + 1;
    if (n > MAX_DOTS) then return; end
    local box = pool[n] or new_box(pool, DOT_PIXELS, DOT_PIXELS);
    if (box == nil) then return; end
    pool.used = n;
    put(pool, n, cur.x + dx, cur.y + dy, cur.z, scale * g.size, second and cur.second or cur.first, alpha);
    if (n > pool.shown) then box.visible = true; end
end

local hidden = false;
function M.frame_begin(s)
    hidden = false;
    if (vana_ok() and type(vana.ui.interface_hidden) == 'function') then
        local ok, h = pcall(vana.ui.interface_hidden);
        hidden = ok and h or false;
    end
    if (vana_ok() and s and (s.ring_walls == true) ~= vw.walls) then
        -- walls is set when a sprite is placed: make them all again
        M.destroy();
        vw.walls = s.ring_walls == true;
    end
end

function M.frame_end()
    if (not vw.ok) then return; end
    finish(vw.dots);
    finish(vw.fills);
end

function M.destroy()
    for _, pool in ipairs({ vw.dots, vw.fills }) do
        for i = 1, #pool do pcall(function() pool[i]:destroy(); end); pool[i] = nil; pool.tint[i] = nil; end
        pool.used, pool.shown = 0, 0;
    end
end

-- One mob. Returns true when drawn with world sprites; false: draw it with M.draw_imgui instead.
function M.mob(s, index, is_nm, is_target)
    if (not vana_ok() or hidden) then return vana_ok(); end
    local ok, e = pcall(vana.game.entity, index);
    if (not ok or e == nil or e.x == nil) then return false; end
    local f1, f2, ff = colours(s, is_nm);
    cur.x, cur.y, cur.z = e.x, e.y, e.z;
    cur.first, cur.second = HEX[f1], HEX[f2];
    local r = radius_for(s, e.hitbox_size);
    local draw = setup(s, r, is_target);

    if (s.ring_fill) then
        local pool = vw.fills;
        local n = pool.used + 1;
        if (n <= MAX_FILLS) then
            local box = pool[n] or new_box(pool, 300, 110);
            if (box) then
                pool.used = n;
                put(pool, n, cur.x, cur.y, cur.z, r * 0.95, HEX[ff], (tonumber(s.ring_fill_alpha) or 0.12) * 2.5);
                if (n > pool.shown) then box.visible = true; end
            end
        end
    end
    if (s.ring_border ~= false) then
        g.emit = vana_emit;
        draw(g);
    end
    return true;
end

--------------------------------------------------------------------------------
-- ImGui backend: the same dots, projected by the caller (also the menu preview)
--------------------------------------------------------------------------------
local function u32(c, a) return imgui.GetColorU32({ c[1], c[2], c[3], a }); end

-- project(dx, dy) -> screen x, y for a point dx, dy yalms from the mob's feet (nil: behind the camera).
-- hitbox: the mob's hitbox size in yalms (nil: 0.5).
function M.draw_imgui(draw, s, project, hitbox, is_nm, is_target)
    local f1, f2, ff = colours(s, is_nm);
    local c1, c2, cf = PAL[f1], PAL[f2], PAL[ff];
    local r = radius_for(s, hitbox);
    local cx, cy = project(0, 0);
    local ex, ey = project(r, 0);
    if (cx == nil or ex == nil) then return; end
    local ppy = max(sqrt((ex - cx) ^ 2 + (ey - cy) ^ 2) / r, 2);     -- pixels per yalm here
    local pattern = setup(s, r, is_target);

    if (s.ring_fill) then
        local fa = tonumber(s.ring_fill_alpha) or 0.12;
        local pts = samples(g.shape, 48);
        local sp = {};
        for i, p in ipairs(pts) do
            local x, y = project(p[1] * r, p[2] * r);
            if (x == nil) then sp = nil; break; end
            sp[i] = { x, y };
        end
        if (sp) then
            local col = u32(cf, fa);
            for k = 1, #sp do draw:AddTriangleFilled({ cx, cy }, sp[k], sp[k % #sp + 1], col); end
        end
    end
    if (s.ring_border == false) then return; end
    local base = 0.07 * ppy * g.size;
    g.emit = function (dx, dy, scale, alpha, second)
        local x, y = project(dx, dy);
        if (x == nil) then return; end
        local c = second and c2 or c1;
        local rad = max(base * scale, 1.2);
        draw:AddCircleFilled({ x, y }, rad * 2.2, u32(c, alpha * 0.18), 12);
        draw:AddCircleFilled({ x, y }, rad, u32(c, min(alpha, 1)), 10);
    end;
    pattern(g);
end

-- abyhub's menu preview: flat, squashed like the ground.
function M.preview(draw, s, cx, cy, px_per_yalm, hitbox, is_nm)
    M.draw_imgui(draw, s, function (dx, dy) return cx + dx * px_per_yalm, cy + dy * px_per_yalm * 0.45; end,
        hitbox, is_nm, false);
end

M.radius_for = radius_for;
return M;
