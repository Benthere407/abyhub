--[[
    abymobwatch - part of abyhub (was the standalone mobwatch addon).

    Shows whether your target is casting a spell or readying a TP move, with a bar
    counting down to when it goes off, plus the last few things it did.

    abyhub wires it up with a ctx table (keeps abyhub's main chunk under 200 locals):
      state.mobwatch = require('abymobwatch')({ ... })
      state.mobwatch.render_tab()       -- MOB WATCH tab
      state.mobwatch.render_window()    -- every frame, from d3d_present (the pop-out)
      state.mobwatch.command(args)      -- /aby watch ...
    Settings are saved in abyhub/abymobwatch_settings.lua.
--]]

return function(ctx)
    local imgui, bit, T, state = ctx.imgui, ctx.bit, ctx.T, ctx.state
    local HUD, ui = T.HUD, T.ui
    local text, text_w, line_h, DL, col = T.text, T.text_w, T.line_h, T.DL, T.col
    local dot, pill, pill_w, bar, card_bg, card_title = T.dot, T.pill, T.pill_w, T.bar, T.card_bg, T.card_title
    local advance, avail_w, panel, toggle_chip = T.advance, T.avail_w, T.panel, T.toggle_chip

    local M = {}

    ----------------------------------------------------------------------------
    -- Settings
    ----------------------------------------------------------------------------
    local defaults = { on = true, only_aby = false, hide_idle = false, history = true, scale = 1.0, tp_time = 2.5 }
    local KEYS = { 'on', 'only_aby', 'hide_idle', 'history', 'scale', 'tp_time' }
    local s = {}
    for k, v in pairs(defaults) do s[k] = v end
    M.s = s

    local function settings_file() return ('%s/abymobwatch_settings.lua'):format(addon.path) end
    local function save()
        pcall(function()
            local f = io.open(settings_file(), 'w')
            if not f then return end
            local parts = {}
            for _, k in ipairs(KEYS) do
                local v = s[k]
                parts[#parts + 1] = ('%s = %s'):format(k, type(v) == 'number' and ('%.2f'):format(v) or tostring(v))
            end
            f:write('return { ' .. table.concat(parts, ', ') .. ' }\n')
            f:close()
        end)
    end
    do
        local ok, t = pcall(dofile, settings_file())
        if ok and type(t) == 'table' then
            for k, v in pairs(defaults) do if type(t[k]) == type(v) then s[k] = t[k] end end
        end
        s.scale = math.max(0.75, math.min(1.5, s.scale))
        s.tp_time = math.max(0.5, math.min(10, s.tp_time))
    end

    ----------------------------------------------------------------------------
    -- Tracking (action packet 0x028)
    --   category 8 = spell start / interrupt, 7 = TP move readying / interrupt
    --   category 4 = spell finished, 11 = TP move used
    ----------------------------------------------------------------------------
    local casting = {}   -- [server id] = { name, kind, start, duration }
    local recent = {}    -- [server id] = { { name, kind, result, at }, ... } newest first
    local recent_seen = {}
    local HISTORY_MAX = 6
    local P_START, P_INTERRUPT = 24931, 28787

    local function log(actor, c, result)
        local list = recent[actor]
        if not list then list = {}; recent[actor] = list end
        table.insert(list, 1, { name = c.name, kind = c.kind, result = result, at = os.clock() })
        for i = #list, HISTORY_MAX + 1, -1 do list[i] = nil end
        recent_seen[actor] = os.clock()
    end

    local function spell_info(id)
        local ok, sp = pcall(function() return AshitaCore:GetResourceManager():GetSpellById(id) end)
        if ok and sp then
            local name = sp.Name and sp.Name[1]
            local dur = (tonumber(sp.CastTime) or 0) > 0 and (sp.CastTime / 4) or 3
            return (name and name ~= '') and name or 'Casting', dur
        end
        return 'Casting', 3
    end

    local function tp_name(id)
        local ok, n = pcall(function() return AshitaCore:GetResourceManager():GetString('monsters.abilities', id) end)
        return (ok and n and n ~= '') and n or 'TP move'
    end

    ashita.events.register('packet_in', 'abyhub_mobwatch_in', function(e)
        if e.id == 0x000A then casting = {}; recent = {}; recent_seen = {}; return end
        if e.id ~= 0x0028 then return end
        local unpack = ashita.bits.unpack_be
        local category = unpack(e.data, 0, 82, 4)
        if category ~= 8 and category ~= 7 and category ~= 4 and category ~= 11 then return end
        local actor = unpack(e.data, 0, 40, 32)
        if category == 8 or category == 7 then
            local param = unpack(e.data, 0, 86, 16)
            if param == P_START then
                local inner = unpack(e.data, 0, 213, 17)
                local c
                if category == 8 then
                    local name, dur = spell_info(inner)
                    c = { name = name, kind = 'SPELL', duration = dur }
                else
                    c = { name = tp_name(inner), kind = 'TP', duration = s.tp_time }
                end
                c.start = os.clock()
                casting[actor] = c
            elseif param == P_INTERRUPT then
                if casting[actor] then log(actor, casting[actor], 'interrupted') end
                casting[actor] = nil
            end
        else
            if casting[actor] then log(actor, casting[actor], 'done') end
            casting[actor] = nil
        end
    end)

    -- Drop timed-out casts (finish packet missed) and history of mobs not seen for 5 minutes.
    local last_prune = 0
    local function prune(now)
        if now - last_prune < 5 then return end
        last_prune = now
        for id, c in pairs(casting) do
            if now - c.start > c.duration + 1.5 then casting[id] = nil end
        end
        for id, t in pairs(recent_seen) do
            if now - t > 300 then recent[id] = nil; recent_seen[id] = nil end
        end
    end

    -- Your target: main slot, or the sub slot while a menu is open.
    local tgt = { id = nil, idx = 0, name = nil }
    local function update_target()
        local ok = pcall(function()
            local tm = AshitaCore:GetMemoryManager():GetTarget()
            local idx = tm:GetTargetIndex(0)
            if idx == 0 then idx = tm:GetTargetIndex(1) end
            if idx == 0 then tgt.id, tgt.idx, tgt.name = nil, 0, nil; return end
            local ent = AshitaCore:GetMemoryManager():GetEntity()
            if idx ~= tgt.idx or tgt.id == nil then
                tgt.idx = idx
                tgt.id = ent:GetServerId(idx)
                tgt.name = ent:GetName(idx)
            end
        end)
        if not ok then tgt.id, tgt.idx, tgt.name = nil, 0, nil end
    end

    -- What the target is doing right now: nil (no target), or c / false (idle).
    local function current(now)
        if not tgt.id then return nil end
        local c = casting[tgt.id]
        if c and now - c.start > c.duration + 1.5 then casting[tgt.id] = nil; c = nil end
        return c or false
    end

    local function fmt_ago(t)
        local d = math.max(0, os.clock() - t)
        if d < 60 then return ('%ds ago'):format(d) end
        return ('%dm ago'):format(d / 60)
    end

    ----------------------------------------------------------------------------
    -- The status card (pop-out and tab preview)
    ----------------------------------------------------------------------------
    local function card_h(with_history)
        local lh = line_h()
        local h = 9 + lh + 8 + 5 + 6 + lh + 9
        if with_history then
            local list = tgt.id and recent[tgt.id]
            if list and #list > 0 then h = h + 6 + lh + 4 + #list * (lh + 2) end
        end
        return h
    end

    local function draw_card(w, with_history)
        local now = os.clock()
        local c = current(now)
        local lh = line_h()
        local x, y = imgui.GetCursorScreenPos()
        local h = card_h(with_history)
        local busy = c and true or false
        local tone = (c == nil) and HUD.faint or (busy and (c.kind == 'TP' and HUD.warn or HUD.bad) or HUD.owned)
        card_bg(x, y, w, h, busy and tone or HUD.accent, busy and 0.9 or 0.5)

        local px, py, pw = x + 10, y + 9, w - 20
        -- row 1: status dot, target name, state tag
        dot(px + 5, py + lh * 0.5, 5, tone, busy and (0.5 + T.pulse(6) * 0.5) or nil)
        local tag = (c == nil) and 'NO TARGET' or (busy and (c.kind == 'TP' and 'READYING' or 'CASTING') or 'IDLE')
        local tag_w = pill_w(tag)
        pill(px + pw - tag_w, py, tag, tone, busy and 0.22 or 0.12)
        local name = tgt.name or 'No target'
        local clipped = T.push_clip(px + 16, py - 2, px + pw - tag_w - 6, py + lh + 2)
        text(px + 16, py, c == nil and HUD.faint or HUD.text, name)
        T.pop_clip(clipped)
        py = py + lh + 8

        -- row 2: countdown bar
        local frac = busy and math.min(1, (now - c.start) / c.duration) or 0
        bar(px, py, pw, 5, frac, tone)
        py = py + 5 + 6

        -- row 3: what it's doing
        if busy then
            local left = ('%.1fs'):format(math.max(0, c.duration - (now - c.start)))
            local clipped2 = T.push_clip(px, py - 2, px + pw - text_w(left) - 8, py + lh + 2)
            text(px, py, HUD.text, c.name)
            T.pop_clip(clipped2)
            text(px + pw - text_w(left), py, tone, left)
        else
            text(px, py, HUD.faint, c == nil and 'Target a mob to watch it' or 'Not casting or readying anything')
        end
        py = py + lh + 9

        -- recent: what it did last
        if with_history then
            local list = tgt.id and recent[tgt.id]
            if list and #list > 0 then
                py = py + 6
                text(px, py, HUD.muted, 'RECENT')
                py = py + lh + 4
                for _, r in ipairs(list) do
                    local kc = r.kind == 'TP' and HUD.warn or HUD.accent2
                    text(px, py, kc, r.kind)
                    local nx = px + text_w('SPELL') + 10
                    local ago = fmt_ago(r.at)
                    text(nx, py, r.result == 'interrupted' and HUD.muted or HUD.text,
                        r.result == 'interrupted' and (r.name .. '  (interrupted)') or r.name)
                    text(px + pw - text_w(ago), py, HUD.faint, ago)
                    py = py + lh + 2
                end
            end
        end
        advance(w, h)
        return c
    end

    local function card_w()
        return math.max(text_w('0') * 34, text_w('Not casting or readying anything') + 40)
    end

    ----------------------------------------------------------------------------
    -- Pop-out window
    ----------------------------------------------------------------------------
    local win = { open = { true } }
    local FLAGS = nil

    function M.render_window()
        local now = os.clock()
        prune(now)
        if not s.on then return end
        if s.only_aby and not ctx.in_abyssea() then return end
        update_target()
        if s.hide_idle and not current(now) then return end

        ctx.push_style()
        local font_pushed = T.push_font(s.scale)
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 })
        imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 })
        imgui.PushStyleColor(ImGuiCol_Border, { 0, 0, 0, 0 })
        local pw = card_w() * (font_pushed == 'sized' and 1 or s.scale) + ui.inset * 2
        local ph = win.h or (line_h() * 4 + 30)
        imgui.SetNextWindowSize({ pw, ph }, ImGuiCond_Always)
        if not win.pos then   -- first time: a little above the middle of the screen
            local vp = ctx.main_viewport()
            win.pos = { vp[1] + vp[3] * 0.5 - pw * 0.5, vp[2] + vp[4] * 0.30 }
        end
        ctx.place_window(win, pw, ph)
        FLAGS = FLAGS or bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoResize,
            ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoFocusOnAppearing,
            ImGuiWindowFlags_NoMove, ctx.NO_DOCK)
        ctx.undock_next()
        win.open[1] = true
        if imgui.Begin('Mob Watch##abyhub_mobwatch', win.open, FLAGS) then
            if font_pushed ~= 'sized' then pcall(imgui.SetWindowFontScale, s.scale) end
            pcall(imgui.SetScrollX, 0)
            pcall(imgui.SetScrollY, 0)
            local saved_cw, saved_left = ui.cw, ui.left_x
            local _, top = imgui.GetCursorScreenPos()
            T.begin_content(pw)
            draw_card(avail_w(), s.history)
            T.end_content()
            local _, bottom = imgui.GetCursorScreenPos()
            win.h = math.max(20, bottom - top)
            if ctx.call(imgui.IsWindowHovered) then
                imgui.SetTooltip('Right-click: MOB WATCH settings')
                if ctx.call(imgui.IsMouseClicked, 1) then
                    state.tab = 8
                    state.visible[1] = true
                    ctx.save_settings()
                end
            end
            ctx.drag_window(win)
            ui.cw, ui.left_x = saved_cw, saved_left
        end
        imgui.End()
        imgui.PopStyleColor(2)
        imgui.PopStyleVar(1)
        T.pop_font(font_pushed)
        ctx.pop_style()
    end

    ----------------------------------------------------------------------------
    -- MOB WATCH tab
    ----------------------------------------------------------------------------
    local function set(k, v) s[k] = v; save() end

    function M.render_tab()
        local lh = line_h()
        update_target()
        panel('mw_main', HUD.accent, function(x, y, w)
            card_title(x, y, w, HUD.accent2, 'MOB WATCH', 'is your target casting or readying a TP move?',
                s.on and 'pop-out on' or 'pop-out off', s.on and HUD.owned or HUD.faint)
            local h = lh + 10
            h = h + ctx.chip_rows(x, y + h, w, {
                { '##mw_on', 'Show the pop-out', s.on, HUD.accent, function() set('on', not s.on) end },
                { '##mw_aby', 'Only in Abyssea', s.only_aby, HUD.accent, function() set('only_aby', not s.only_aby) end },
                { '##mw_idle', 'Only while it is casting / readying', s.hide_idle, HUD.accent,
                  function() set('hide_idle', not s.hide_idle) end },
                { '##mw_hist', 'Show what it did last', s.history, HUD.accent, function() set('history', not s.history) end },
            })
            h = h + 8
            local row_h = lh + 10
            text(x, y + h + 5, HUD.muted, 'SIZE')
            local sx = x + text_w('SIZE') + 12
            local new, sw = ctx.scale_stepper('##mw_size', sx, y + h, s.scale)
            if new then set('scale', new) end
            local tx = sx + (sw or ctx.scale_stepper_w()) + 24
            local label = 'TP MOVE TIME'
            if tx + text_w(label) + 12 + text_w('00.0s') * 3 > x + w then tx = x; h = h + row_h + 6 end
            text(tx, y + h + 5, HUD.muted, label)
            local tp = ctx.num_stepper('##mw_tp', tx + text_w(label) + 12, y + h, s.tp_time, 0.5, 10, 0.5, '%.1fs', '10.0s')
            if tp then set('tp_time', tp) end
            h = h + row_h + 8
            text(x, y + h, HUD.faint, 'Spells use their real cast time. TP moves have no timer from the server,')
            h = h + lh + 2
            text(x, y + h, HUD.faint, 'so the bar uses this time. Drag the pop-out to move it; right-click it to come here.')
            return h + lh
        end)

        -- live: the same card as the pop-out, for your current target
        imgui.Dummy({ 0, 2 })
        local w = math.min(avail_w(), card_w() * 1.4)
        draw_card(w, true)
    end

    ----------------------------------------------------------------------------
    -- /aby watch [on|off|toggle]
    ----------------------------------------------------------------------------
    function M.command(args)
        local sub = (args[1] or ''):lower()
        if sub == 'on' or sub == 'off' or sub == 'toggle' then
            if sub == 'toggle' then set('on', not s.on) else set('on', sub == 'on') end
            ctx.msg('Mob watch pop-out ' .. (s.on and 'on' or 'off'))
            return false
        end
        return true   -- open the tab
    end

    ashita.events.register('unload', 'abyhub_mobwatch_unload', function() save() end)

    return M
end
