--[[
    abynmtree - abyhub's NM TREE tab: for each zone's final NM, everything needed to get there.
    Final NM <- its pop key items <- the NM that drops each one <- that NM's own key items
    (another boss) or its trade pop item (abynmpops.lua).
    abyhub.lua passes in what it needs (its tables and drawing helpers): require('abynmtree')(ctx).
--]]
local imgui = require('imgui')

return function(ctx)
local M = {}
local T, HUD, state = ctx.T, ctx.T.HUD, ctx.state
local text, col, DL, hit, pill, pill_w = T.text, T.col, T.DL, T.hit, T.pill, T.pill_w
local band, panel, seg_tabs, toggle_chip = T.band, T.panel, T.seg_tabs, T.toggle_chip
local advance, avail_w, line_h, text_w = T.advance, T.avail_w, T.line_h, T.text_w
local BOSSES, AREAS, KI_SOURCE, KI_EXPANSIONS, AREA_BY_NAME = ctx.BOSSES, ctx.AREAS, ctx.KI_SOURCE, ctx.KI_EXPANSIONS, ctx.AREA_BY_NAME
local boss_owned, has_key_item, get_ki_name, draw_check = ctx.boss_owned, ctx.has_key_item, ctx.get_ki_name, ctx.draw_check
local pin_box, toggle_pin, count_owned, ki_follow_zone, ki_view = ctx.pin_box, ctx.toggle_pin, ctx.count_owned, ctx.ki_follow_zone, ctx.ki_view
local IND = 20
local nt_view = { zone = nil, hide_owned = false, last_zone = -1 }
local BOSS_BY_NAME = {}
for _, b in ipairs(BOSSES) do BOSS_BY_NAME[b.name] = b end
local POPS = {}
do
    local ok, t = pcall(require, 'abynmpops')
    if ok and type(t) == 'table' then POPS = t end
end

-- A final NM: no other boss in its zone needs a key item it drops.
local function is_final(boss)
    for _, b in ipairs(BOSSES) do
        if b.area == boss.area then
            for _, id in ipairs(b.kis) do
                if KI_SOURCE[id] == boss.name then return false end
            end
        end
    end
    return true
end

local function guide(x1, y1, x2, y2) DL():AddLine({ x1, y1 }, { x2, y2 }, col(HUD.faint, 0.55), 1) end

-- How a leaf NM (no key items of its own) is popped.
local KIND_TEXT = {
    timed   = 'No ??? - spawns on a timer (roughly every 10-15 min) and roams',
    lottery = 'No ??? - lottery spawn from its placeholder',
    fished  = 'Fished up, no ???',
}

-- How a leaf NM (no key items of its own) is popped. Items another NM drops nest under it.
local draw_pop
function draw_pop(nm, x, y, w, ix, seen)
    local lh = line_h()
    local p = POPS[nm]
    local function line_with(s, c, extra, ec)
        text(ix, y, c, s)
        if extra then
            local fx = ix + text_w(s) + 10
            if fx + text_w(extra) <= x + w then
                text(fx, y, ec, extra)
            else
                y = y + lh + 2
                text(ix + 12, y, ec, extra)
            end
        end
        y = y + lh + 2
    end
    if p and p.pop and #p.pop > 0 then
        for _, item in ipairs(p.pop) do
            local sub = p.from_nm and p.from_nm[item]
            if sub then
                line_with('Trade ' .. item, HUD.yellow, 'from ' .. sub, HUD.accent2)
                if not seen[sub] then
                    seen[sub] = true
                    local gx = ix + 6
                    local top = y - 3
                    local cmid = y + lh * 0.5
                    guide(gx, top, gx, cmid)
                    guide(gx, cmid, ix + IND - 2, cmid)
                    text(ix + IND, y, HUD.accent2, sub)
                    y = y + lh + 2
                    y = draw_pop(sub, x, y, w, ix + IND + 12, seen)
                    seen[sub] = nil
                end
            else
                local from = p.from and p.from[item]
                line_with('Trade ' .. item, HUD.yellow, from and ('drops from ' .. from) or nil, HUD.faint)
            end
        end
    elseif p and KIND_TEXT[p.kind] then
        line_with(KIND_TEXT[p.kind], HUD.subtext)
    else
        line_with('Pop not listed yet', HUD.faint)
    end
    if p and p.note then line_with(p.note, HUD.faint) end
    return y
end

local draw_boss
function draw_boss(boss, x, y, w, depth, path)
    local lh = line_h()
    local area = AREA_BY_NAME[boss.area]
    local ix = x + depth * IND
    local bo = boss_owned(boss)
    local ready = bo == #boss.kis

    -- the NM: name, count / READY, on-screen checkbox
    text(ix, y, ready and HUD.gold or (depth == 0 and HUD.text or HUD.accent2), boss.name)
    if depth > 0 then text(ix + text_w(boss.name) + 8, y, HUD.faint, 'key item NM') end
    local bs = math.floor(lh * 0.8)
    local bx = x + w - bs
    if pin_box(('##ntpin_%s_%d'):format(boss.name, depth), bx, y + (lh - bs) * 0.5, bs, state.pinned[boss.name]) then
        toggle_pin(boss)
    end
    local rx = bx - 8
    if ready then
        pill(rx - pill_w('READY'), y, 'READY', HUD.gold, 0.18)
    else
        local c = ('%d/%d'):format(bo, #boss.kis)
        text(rx - text_w(c), y, bo > 0 and HUD.subtext or HUD.faint, c)
    end
    local gx = ix + 6
    local top = y + lh + 1
    y = y + lh + 5
    local last_mid = nil

    for _, id in ipairs(boss.kis) do
        local has = has_key_item(id)
        local src = KI_SOURCE[id]
        local kx = ix + IND
        local mid = y + lh * 0.5
        guide(gx, mid, kx - 2, mid)
        last_mid = mid
        draw_check(kx + 6, mid, 5, has)
        local kname = get_ki_name(area, id)
        text(kx + 18, y, has and HUD.owned or HUD.muted, kname)
        local open_child = src and not (has and nt_view.hide_owned)
        if src and not open_child then
            local s = 'from ' .. src
            local sx = kx + 18 + text_w(kname) + 10
            if sx + text_w(s) <= x + w - bs - 60 then text(sx, y, HUD.faint, s) end
        end
        local _, hov = hit(('##ntki%d_%d'):format(id, depth), kx, y - 1, w - (kx - x), lh + 2)
        if hov then
            imgui.SetTooltip(('%s   [%s]\nPops %s\nDropped by %s'):format(kname, has and 'owned' or 'missing',
                boss.name, src or '?'))
        end
        y = y + lh + 4

        if open_child then
            local cgx = kx + 6
            local ctop = y - 3
            local child = BOSS_BY_NAME[src]
            local cmid = y + lh * 0.5
            if child and child.area == boss.area and not path[src] then
                guide(cgx, ctop, cgx, cmid)
                guide(cgx, cmid, kx + IND - 2, cmid)
                path[src] = true
                y = draw_boss(child, x, y, w, depth + 2, path)
                path[src] = nil
            else
                local nx = kx + IND
                guide(cgx, ctop, cgx, cmid)
                guide(cgx, cmid, nx - 2, cmid)
                text(nx, y, has and HUD.faint or HUD.accent2, src)
                y = y + lh + 2
                y = draw_pop(src, x, y, w, nx + 12, {})
            end
            y = y + 3
        end
    end
    if last_mid then guide(gx, top, gx, last_mid) end
    return y
end

function M.render()
    local lh = line_h()
    ki_follow_zone()

    -- expansion picker, shared with the KEY ITEMS tab
    band('nt_exp', function(bx, by, bw)
        local items = {}
        for _, e in ipairs(KI_EXPANSIONS) do
            local o, t = count_owned(e.key)
            items[#items + 1] = { e.key, e.label, ('%d/%d'):format(o, t), (t > 0 and o == t) and HUD.owned or nil }
        end
        local p, _, th = seg_tabs('nt_exp', items, ki_view.exp, bx, by, HUD.gold, true)
        if p then ki_view.exp = p; nt_view.zone = nil end
        return th
    end)
    local exp = ki_view.exp

    -- zones of that expansion; follow the zone you're in
    local zones = {}
    for _, area in ipairs(AREAS) do if area.exp == exp then zones[#zones + 1] = area end end
    local here = state.zone_id or -1
    pcall(function() here = AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0) end)
    if here ~= nt_view.last_zone then
        nt_view.last_zone = here
        for _, a in ipairs(zones) do if a.zone == here then nt_view.zone = a.name end end
    end
    local valid = false
    for _, a in ipairs(zones) do if a.name == nt_view.zone then valid = true end end
    if not valid then nt_view.zone = zones[1] and zones[1].name end

    band('nt_zone', function(bx, by, bw)
        local items = {}
        for _, a in ipairs(zones) do
            items[#items + 1] = { a.name, (a.name:gsub('^Abyssea%-', '')), nil }
        end
        local p, _, th = seg_tabs('nt_zone', items, nt_view.zone, bx, by, HUD.accent, true)
        if p then nt_view.zone = p end
        local label = 'Hide what I already have'
        local tw = T.toggle_w(label)
        local clicked = toggle_chip('##nt_hide', label, nt_view.hide_owned, bx + bw - tw, by + ((th or lh) - (lh + 10)) * 0.5, HUD.accent)
        if clicked then nt_view.hide_owned = not nt_view.hide_owned end
        return th
    end)

    local finals = {}
    for _, b in ipairs(BOSSES) do
        if b.area == nt_view.zone and is_final(b) then finals[#finals + 1] = b end
    end
    if #finals == 0 then
        panel('nt_none', HUD.accent, function(x, y, w)
            text(x, y, HUD.muted, 'No NM data for this zone.')
            return lh
        end)
        return
    end
    for _, b in ipairs(finals) do
        local ready = boss_owned(b) == #b.kis
        panel('nt_' .. b.name, ready and HUD.gold or HUD.accent, function(x, y, w)
            text(x, y, HUD.faint, 'FINAL NM')
            local h = lh + 6
            local y2 = draw_boss(b, x, y + h, w, 0, { [b.name] = true })
            return y2 - y
        end)
    end
end

return M
end
