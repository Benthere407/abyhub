--[[
    abystagpins - part of abyhub.

    On-screen stagger panels: one window each for RED, BLUE and YELLOW.

    On the STAGGERS tab:
      * the box on a card's header (RED / BLUE / YELLOW) pops that whole colour out:
          RED     every elemental weapon skill (they always work)
          BLUE    the weapon skills for the current blue window (follows the clock)
          YELLOW  today's spells (follows the day)
      * the box next to a single weapon skill or spell adds just that one, and it stays
        on screen whatever the window or day (lit up when it works).

    abyhub wires it up with a ctx table (keeps abyhub's main chunk under 200 locals):
      state.stagpins = require('abystagpins')({ ... })
      state.stagpins.section_box(kind, x, y, s)  -- on a card header
      state.stagpins.box(kind, name, x, y, s)    -- in the tab rows; returns the width it takes
      state.stagpins.options()                   -- the ON SCREEN band on the STAGGERS tab
      state.stagpins.render_window()             -- every frame, from d3d_present
--]]

return function(ctx)
    local imgui, bit, T, state = ctx.imgui, ctx.bit, ctx.T, ctx.state
    local HUD, ui = T.HUD, T.ui
    local text, text_w, line_h, DL, col = T.text, T.text_w, T.line_h, T.DL, T.col
    local dot, pill, pill_w, hit, card_bg, advance, avail_w = T.dot, T.pill, T.pill_w, T.hit, T.card_bg, T.advance, T.avail_w
    local toggle_chip, band = T.toggle_chip, T.band
    local RED, BLUE, YELLOW = ctx.RED, ctx.BLUE, ctx.YELLOW
    local ELEMENT_COLOR, ELEMENT_LABEL = ctx.ELEMENT_COLOR, ctx.ELEMENT_LABEL

    local M = {}

    ----------------------------------------------------------------------------
    -- Everything that can be ticked.
    ----------------------------------------------------------------------------
    local KIND_ORDER = { 'R', 'B', 'Y' }
    local KIND = {
        R = { label = 'RED',    sub = 'elemental WS', color = HUD.red,    y = 0.40 },
        B = { label = 'BLUE',   sub = 'physical WS',  color = HUD.blue,   y = 0.55 },
        Y = { label = 'YELLOW', sub = 'magic',        color = HUD.yellow, y = 0.70 },
    }
    for k, d in pairs(KIND) do
        d.title = ('Abyssea %s Stagger##abyhub_stag_%s'):format(d.label, k)
        d.sec_id = '##stps_' .. k
        d.win_sec_id = '##stpws_' .. k
    end
    local STAG_KEY = { R = 'red', B = 'blue', Y = 'yellow' }   -- state.staggered[mob][key]
    local ITEMS = { R = {}, B = {}, Y = {} }
    local BY_KEY = {}
    local function add(kind, it)
        it.kind = kind
        it.key = kind .. ':' .. it.name
        it.tab_id = '##stp_' .. it.key
        it.win_id = '##stpw_' .. it.key
        it.row_id = '##stpr_' .. it.key
        if not BY_KEY[it.key] then
            BY_KEY[it.key] = it
            ITEMS[kind][#ITEMS[kind] + 1] = it
        end
    end
    for _, r in ipairs(RED) do add('R', { name = r[2], weapon = r[1], element = r[4], skill = tonumber(r[3]) }) end
    for _, b in ipairs(BLUE) do add('B', { name = b[3], weapon = b[2], window = b[1], skill = tonumber(b[4]) }) end
    for di, d in ipairs(YELLOW) do
        for spell in d[3]:gmatch('[^,]+') do
            spell = spell:gsub('^%s+', ''):gsub('%s+$', '')
            add('Y', { name = spell, day = d[1], day_i = di, element = d[2] })
        end
    end

    state.stag_pins = state.stag_pins or {}
    state.stag_sections = state.stag_sections or {}
    -- Check-off list on the pop-out panels: ['R:Red Lotus'] = true once you've tried it.
    -- Kept for this session only; "Clear" on a panel resets that colour for the next NM.
    local done = {}
    local function done_count(kind)
        local n = 0
        for key in pairs(done) do if key:sub(1, 1) == kind then n = n + 1 end end
        return n
    end
    local function clear_done(kind)
        for key in pairs(done) do if key:sub(1, 1) == kind then done[key] = nil end end
    end

    -- Sort choices on each pop-out (saved as state.stag_sort[kind]).
    state.stag_sort = state.stag_sort or {}
    local SORTS = {
        R = { { nil, 'List' }, { 'weapon', 'Weapon' }, { 'element', 'Element' } },
        B = { { nil, 'List' }, { 'weapon', 'Weapon' } },
        Y = { { nil, 'List' }, { 'element', 'Element' } },
    }
    local ELEMENT_RANK = { Fire = 1, Ice = 2, Wind = 3, Earth = 4, Lightning = 5, Water = 6, Light = 7, Dark = 8 }

    ----------------------------------------------------------------------------
    -- Job filter (state.stag_job = nil | 'MINE' | 'WAR' | 'BLU' ...), main job only.
    -- Weapon skills: the job's level-75 skill cap for that weapon must reach the
    -- WS's skill requirement. Spells: who can cast them.
    ----------------------------------------------------------------------------
    local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
        'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }
    -- level-75 skill caps by rank
    local A_P, A_M, B_P, B, B_M, C_P, C, C_M, D, E = 276, 269, 256, 250, 240, 230, 225, 220, 210, 189
    local WEAPON_CAP = {
        WAR = { Marksmanship = D, Axe = A_M, ['Great Axe'] = A_P, Sword = B, ['Great Sword'] = B_P, Club = B_M, Dagger = B_M,
                Polearm = B_M, Scythe = B_P, Staff = B, ['Hand-to-Hand'] = D, Archery = D },
        MNK = { ['Hand-to-Hand'] = A_P, Staff = B, Club = C_P },
        WHM = { Club = B, Staff = C_P },
        BLM = { Staff = B_M, Club = C_P, Dagger = D, Scythe = E },
        RDM = { Sword = B, Dagger = B, Club = D, Archery = D },
        THF = { Marksmanship = C_P, Dagger = A_P, Sword = D, ['Hand-to-Hand'] = E, Club = E, Archery = C_M },
        PLD = { Sword = A_P, Club = A_M, Staff = A_M, ['Great Sword'] = B, Dagger = C_M, Polearm = E },
        DRK = { Marksmanship = E, Scythe = A_P, ['Great Sword'] = A_M, Axe = B_M, ['Great Axe'] = B_M, Sword = B_M, Dagger = C, Club = C_M },
        BST = { Axe = A_P, Scythe = B_M, Dagger = C_P, Club = D, Sword = E },
        BRD = { Dagger = B_M, Staff = C, Sword = C_M, Club = D },
        RNG = { Marksmanship = A_M, Archery = A_M, Dagger = B_M, Axe = B_M, Sword = D, Club = E },
        SAM = { ['Great Katana'] = A_P, Polearm = B_M, Sword = C_P, Archery = C_P, Dagger = E, Club = E },
        NIN = { Marksmanship = C, Katana = A_P, Dagger = C_P, Sword = C, ['Great Katana'] = C, Club = E, ['Hand-to-Hand'] = E, Archery = E },
        DRG = { Polearm = A_P, Staff = B_M, Sword = C_M, Club = E, Dagger = E },
        SMN = { Staff = B, Club = C_P, Dagger = E },
        BLU = { Sword = A_P, Club = B_M },
        COR = { Marksmanship = B, Dagger = B_P, Sword = B },
        PUP = { ['Hand-to-Hand'] = A_P, Dagger = C_M, Club = D },
        DNC = { Dagger = A_P, ['Hand-to-Hand'] = D, Sword = D },
        SCH = { Club = C_P, Staff = C_P, Dagger = D },
        GEO = { Club = B_P, Staff = C_P, Dagger = C_M },
        RUN = { ['Great Sword'] = A_P, Sword = A_M, Axe = B_M, ['Great Axe'] = B, Club = C_M },
    }
    local SPELL_JOBS = {}
    local function spells(jobs, list) for n in list:gmatch('[^,]+') do SPELL_JOBS[(n:gsub('^%s+', ''):gsub('%s+$', ''))] = jobs end end
    -- retail job lists (bg-wiki). Tier III: BLM 62, SCH 63, GEO 67, RDM 71, DRK 88.
    -- Tier IV: BLM 73, SCH 73 (Addendum: Black), GEO 85, RDM 86.
    spells('BLM SCH GEO RDM DRK', 'Fire III, Stone III, Water III, Aero III, Blizzard III, Thunder III')
    spells('BLM SCH GEO RDM', 'Fire IV, Stone IV, Water IV, Aero IV, Blizzard IV, Thunder IV')
    spells('BLM', 'Firaga III, Stonega III, Waterga III, Aeroga III, Blizzaga III, Thundaga III,'
        .. ' Flare, Quake, Flood, Tornado, Freeze, Burst')
    spells('NIN', 'Katon: Ni, Doton: Ni, Suiton: Ni, Huton: Ni, Hyoton: Ni, Raiton: Ni, Kurayami: Ni')
    spells('BRD', 'Ice Threnody, Lightning Threnody, Fire Threnody, Earth Threnody, Wind Threnody, Water Threnody,'
        .. ' Dark Threnody, Light Threnody')
    spells('BLU', 'Heat Breath, Magnetite Cloud, Maelstrom, Mysterious Light, Ice Break, Mind Blast, Radiant Breath, Eyes On Me')
    spells('WHM PLD', 'Banish II, Holy')
    spells('WHM', 'Banish III, Banishga, Banishga II')
    spells('WHM PLD RUN', 'Flash')
    spells('BLM DRK SCH GEO', 'Drain, Aspir')
    spells('RDM', 'Dispel')
    spells('BLM RDM DRK', 'Bio II')

    local my_job, my_job_t = nil, -1
    local function main_job()
        local now = os.clock()
        if now - my_job_t < 1 then return my_job end
        my_job_t = now
        local ok, j = pcall(function()
            return JOBS[tonumber(AshitaCore:GetMemoryManager():GetPlayer():GetMainJob()) or 0]
        end)
        my_job = ok and j or nil
        return my_job
    end
    -- the job the filter is set to right now, or nil for no filter
    local function filter_job()
        local j = state.stag_job
        if j == 'MINE' then return main_job() end
        return j
    end
    local function job_can(job, it)
        if not job then return true end
        if it.kind == 'Y' then
            local js = SPELL_JOBS[it.name]
            return js ~= nil and js:find(job, 1, true) ~= nil
        end
        local cap = (WEAPON_CAP[job] or {})[it.weapon]
        return cap ~= nil and cap >= (it.skill or 0)
    end
    M.JOBS = JOBS
    -- jobs that have at least one yellow spell, for the dropdown
    local YJOBS = {}
    for _, j in ipairs(JOBS) do
        for _, js in pairs(SPELL_JOBS) do
            if js:find(j, 1, true) then YJOBS[#YJOBS + 1] = j; break end
        end
    end
    local function job_label(v)
        if v == nil then return 'All jobs' end
        if v == 'MINE' then return 'My job' .. (main_job() and (' (' .. main_job() .. ')') or '') end
        return v
    end
    local function job_drop_w()
        return math.max(text_w('My job (WAR)'), text_w(job_label(state.stag_job))) + 12 + text_w('v') + 10
    end
    for _, k in ipairs(KIND_ORDER) do
        for i, it in ipairs(ITEMS[k]) do it.idx = i end
    end
    -- yellow: days from yesterday (0) through today (1) to tomorrow (2), the rest after
    local function day_rel(day_i, today_i) return (day_i - today_i + 1) % 8 end
    local function sorted_items(kind, today_i)
        local how = state.stag_sort[kind]
        local list = ITEMS[kind]
        if how ~= 'weapon' and how ~= 'element' then
            if kind ~= 'Y' then return list end
            how = 'day'
        end
        local out = {}
        for i, it in ipairs(list) do out[i] = it end
        table.sort(out, function(a, b)
            local ka, kb
            if how == 'weapon' then ka, kb = a.weapon or '', b.weapon or ''
            elseif how == 'day' then ka, kb = day_rel(a.day_i, today_i), day_rel(b.day_i, today_i)
            else ka, kb = ELEMENT_RANK[a.element] or 99, ELEMENT_RANK[b.element] or 99 end
            if ka ~= kb then return ka < kb end
            return a.idx < b.idx
        end)
        return out
    end
    state.stag_rev = (state.stag_rev or 0) + 1

    local function changed()
        state.stag_rev = (state.stag_rev or 0) + 1
        ctx.save_settings()
    end

    local function toggle(key)
        state.stag_pins[key] = (not state.stag_pins[key]) or nil
        changed()
    end

    local function toggle_section(kind)
        state.stag_sections[kind] = (not state.stag_sections[kind]) or nil
        changed()
    end

    -- Box on a card header: pop the whole colour out.
    function M.section_box(kind, x, y, s)
        local d = KIND[kind]
        if not d then return end
        local on = state.stag_sections[kind] == true
        local tip_off = kind == 'R' and 'Show every red weapon skill on screen'
            or kind == 'B' and 'Show the blue weapon skills for the current window on screen'
            or "Show yesterday's, today's and tomorrow's yellow spells on screen"
        if ctx.pin_box(d.sec_id, x, y, s, on, 'On screen - click to hide', tip_off) then toggle_section(kind) end
    end

    -- Box for one tab row. Returns the width it takes (box + gap).
    function M.box(kind, name, x, y, s)
        local it = BY_KEY[kind .. ':' .. name]
        if not it then return 0 end
        local on = state.stag_pins[it.key] == true
        if ctx.pin_box(it.tab_id, x, y, s, on, 'On screen - click to remove', 'Show just this one on screen') then
            toggle(it.key)
        end
        return s + 6
    end

    local function count()
        local n = 0
        for _ in pairs(state.stag_pins) do n = n + 1 end
        for _ in pairs(state.stag_sections) do n = n + 1 end
        return n
    end

    ----------------------------------------------------------------------------
    -- ON SCREEN band on the STAGGERS tab: panel options.
    ----------------------------------------------------------------------------
    function M.options()
        band('stp_opts', function(x, y, w)
            local lh = line_h()
            local n = count()
            local cx, cy = x, y
            local row_h = lh + 10
            text(cx, cy + 5, n > 0 and HUD.accent2 or HUD.muted, 'ON SCREEN')
            cx = cx + text_w('ON SCREEN') + 14
            local chips = {
                { '##stp_aby', 'Only in Abyssea', state.stag_only_aby,
                  function() state.stag_only_aby = not state.stag_only_aby; changed() end },
                { '##stp_now', 'Only what works now', state.stag_only_now,
                  function() state.stag_only_now = not state.stag_only_now; changed() end },
            }
            if n > 0 then
                chips[#chips + 1] = { '##stp_clear', 'Clear all', false,
                    function() state.stag_pins = {}; state.stag_sections = {}; changed() end }
            end
            for _, c in ipairs(chips) do
                local cw = T.toggle_w(c[2])
                if cx > x and cx + cw > x + w then cx, cy = x, cy + row_h + 6 end
                local clicked, used = toggle_chip(c[1], c[2], c[3], cx, cy, HUD.accent)
                if clicked then c[4]() end
                cx = cx + (used or cw) + 10
            end
            local sw = ctx.scale_stepper_w() + text_w('SIZE') + 12
            if cx > x and cx + sw > x + w then cx, cy = x, cy + row_h + 6 end
            text(cx, cy + 5, HUD.muted, 'SIZE')
            local new = ctx.scale_stepper('##stp_size', cx + text_w('SIZE') + 12, cy, state.stag_scale or 1)
            if new then state.stag_scale = new; changed() end
            local hint = n == 0 and 'Tick a RED / BLUE / YELLOW header to pop that colour out, or a single weapon skill or spell'
                or 'Header box: the whole colour.  Row box: just that one.  Right-click a panel to come back here.'
            cy = cy + row_h + 4
            text(x, cy, HUD.faint, hint)
            return (cy - y) + lh + 2
        end)
    end

    ----------------------------------------------------------------------------
    -- One model per colour, rebuilt only when a tick, an option, the day, the blue
    -- window or the text size changes.
    ----------------------------------------------------------------------------
    local models = { R = { rows = {} }, B = { rows = {} }, Y = { rows = {} } }

    local function build(kind)
        local m = models[kind]
        -- the job filter is on the YELLOW pop-out only
        local rev, wd, bw, lh = state.stag_rev, state.vana_weekday, ctx.blue_window(), line_h()
        local job = kind == 'Y' and filter_job() or nil
        if m.rev == rev and m.wd == wd and m.bw == bw and m.lh == lh and m.job == job then return m end
        m.rev, m.wd, m.bw, m.lh, m.job = rev, wd, bw, lh, job
        local today_i = (wd or 0) + 1
        local whole = state.stag_sections[kind] == true
        local bs = math.floor(lh * 0.8)
        local rows = {}
        local d = KIND[kind]
        local head = { label = d.label, color = d.color, whole = whole }
        if kind == 'R' then head.extra = 'elemental WS'
        elseif kind == 'B' then head.extra = bw and bw:upper() or nil
        else head.extra = 'by day' end
        local w = text_w(head.label) + (head.extra and (8 + text_w(head.extra)) or 0) + (whole and (8 + bs) or 0)
            + 12 + text_w('Clear all') + 16
            + 10 + pill_w('STAGGERED 30s')   -- room for the stagger tag
        w = math.max(w, 140)
        -- sort row under the header: "SORT  List  Weapon  Element"
        local sw = text_w('SORT') + 8
        for _, s in ipairs(SORTS[kind]) do sw = sw + text_w(s[2]) + 12 + 4 end
        if kind == 'Y' then sw = sw + 16 + text_w('JOB') + 8 + job_drop_w() end
        w = math.max(w, sw)
        local name_max, sub_max, tag_max = 0, 0, 0
        for _, it in ipairs(sorted_items(kind, today_i)) do
            local ticked = state.stag_pins[it.key] == true
            local r = { it = it, ticked = ticked }
            if kind == 'R' then
                r.live = true
                r.dot = ELEMENT_COLOR[it.element] or HUD.text
                r.tag, r.tag_col = ELEMENT_LABEL[it.element] or it.element, r.dot
                r.sub = it.weapon
            elseif kind == 'B' then
                r.live = it.window == bw
                r.dot = r.live and HUD.blue or HUD.faint
                r.tag = r.live and 'NOW' or it.window:upper()
                r.tag_col = r.live and HUD.blue or HUD.faint
                r.sub = it.weapon
            else
                local rel = day_rel(it.day_i, today_i)   -- 0 yesterday, 1 today, 2 tomorrow
                r.live = rel == 1
                r.near = rel <= 2
                r.dot = ELEMENT_COLOR[it.element] or HUD.yellow
                r.tag = r.live and 'TODAY' or (rel == 0 and 'YESTERDAY') or (rel == 2 and 'TOMORROW') or it.day
                r.tag_col = r.live and HUD.yellow or HUD.faint
                r.sub = ELEMENT_LABEL[it.element] or it.element
            end
            -- whole colour: red all, blue the current window, yellow yesterday / today / tomorrow.
            -- Single ticks always show.
            local in_whole = whole and (kind == 'Y' and r.near or r.live)
            local show = ticked or in_whole
            if show and not job_can(job, it) then show = false end   -- NIN: ninjutsu only, BLM: black magic only...
            -- "only what works now": yellow keeps yesterday / today / tomorrow
            if show and state.stag_only_now and not (kind == 'Y' and r.near or r.live) then show = false end
            if show then
                -- in a whole BLUE panel every row is NOW: skip the tag
                r.pill = r.live and kind ~= 'R'
                if whole and kind == 'B' and r.live then r.tag, r.pill = nil, false end
                r.name_w = text_w(it.name)
                r.sub_w = r.sub and text_w(r.sub) or 0
                r.tag_w = r.tag and (r.pill and pill_w(r.tag) or text_w(r.tag)) or 0
                r.tip = kind == 'R' and ('%s  (%s, %s)\nRed stagger: elemental weapon skill - any time'):format(it.name, it.weapon, it.element)
                    or kind == 'B' and ('%s  (%s)\nBlue stagger: %s window%s'):format(it.name, it.weapon, it.window,
                        r.live and ' - active now' or '')
                    or ('%s\nYellow stagger on %s (%s)%s'):format(it.name, it.day, it.element, r.live and ' - today' or '')
                rows[#rows + 1] = r
                name_max = math.max(name_max, r.name_w)
                sub_max = math.max(sub_max, r.sub_w)
                tag_max = math.max(tag_max, r.tag_w)
            end
        end
        -- fixed columns: name | weapon (or element) | element / window / day, all left-aligned
        m.sub_x = 14 + name_max + 14
        m.tag_x = m.sub_x + (sub_max > 0 and (sub_max + 14) or 0)
        w = math.max(w, bs + 6 + m.tag_x + tag_max)
        if #rows == 0 then w = math.max(w, text_w(job and ('Nothing here for ' .. job) or 'Nothing here works right now')) end
        m.head, m.rows = head, rows
        m.shown = whole or #rows > 0
        m.w = w + 20
        m.h = 9 + lh + 6 + lh + 8 + math.max(1, #rows) * (lh + 3) + 6
        return m
    end

    local function render_panel(kind, m)
        local dl = DL()
        local lh = line_h()
        local x, y = imgui.GetCursorScreenPos()
        local w = avail_w()
        local head = m.head
        card_bg(x, y, w, m.h, head.color, 0.5)
        local px, py, pw = x + 10, y + 9, w - 20
        local bs = math.floor(lh * 0.8)

        text(px, py, head.color, head.label)
        local ex = px + text_w(head.label)
        if head.extra then
            text(ex + 8, py, HUD.faint, head.extra)
            ex = ex + 8 + text_w(head.extra)
        end
        -- STAGGERED tag: your target (or the last one) was staggered in this colour.
        -- Counts down the 30s of Terror the server gives it, then stays lit.
        do
            local tid = (state.target_id or 0) ~= 0 and state.target_id or state.last_target_id
            local rec = tid and state.staggered and state.staggered[tid]
            local t0 = rec and rec[STAG_KEY[kind]]
            if t0 then
                local left = 30 - (os.clock() - t0)
                local label = left > 0 and ('STAGGERED %ds'):format(math.ceil(left)) or 'STAGGERED'
                pill(ex + 10, py, label, head.color, left > 0 and (0.22 + T.pulse(3) * 0.18) or 0.14)
                local _, sh = hit('##stp_stag_' .. kind, ex + 10, py, pill_w(label), lh)
                if sh then
                    imgui.SetTooltip(left > 0 and ('%s stagger landed - Terror for %ds more'):format(head.label, math.ceil(left))
                        or ('%s stagger already landed on this target'):format(head.label))
                end
            end
        end
        -- top right: [Clear all] then, on a whole-colour panel, the box that closes it
        local hx = px + pw
        if head.whole then
            hx = hx - bs
            if ctx.pin_box(KIND[kind].win_sec_id, hx, py + (lh - bs) * 0.5, bs, true,
                'Click to hide this panel (single ticks stay)', '') then
                toggle_section(kind)
            end
            hx = hx - 10
        end
        local n_done = done_count(kind)
        local cw = text_w('Clear all') + 12
        hx = hx - cw
        local c_click, c_hov = hit(KIND[kind].win_sec_id .. '_clr', hx, py - 2, cw, lh + 4)
        dl:AddRectFilled({ hx, py - 2 }, { hx + cw, py + lh + 2 },
            col(n_done > 0 and head.color or HUD.faint, c_hov and 0.30 or 0.14), 4)
        text(hx + 6, py, n_done > 0 and HUD.text or HUD.faint, 'Clear all')
        if c_hov then imgui.SetTooltip(n_done > 0 and ('Uncheck all %d'):format(n_done) or 'Nothing checked yet') end
        if c_click then clear_done(kind) end
        py = py + lh + 6

        -- sort row
        local sx = px
        text(sx, py, HUD.faint, 'SORT')
        sx = sx + text_w('SORT') + 8
        local cur = state.stag_sort[kind]
        for i, s in ipairs(SORTS[kind]) do
            local on = cur == s[1]
            local bw = text_w(s[2]) + 12
            local sc, sh = hit(('##stpsort_%s_%d'):format(kind, i), sx, py - 2, bw, lh + 4)
            dl:AddRectFilled({ sx, py - 2 }, { sx + bw, py + lh + 2 },
                col(on and head.color or HUD.faint, on and 0.28 or (sh and 0.22 or 0.10)), 4)
            text(sx + 6, py, on and HUD.text or HUD.muted, s[2])
            if sc and not on then
                state.stag_sort[kind] = s[1]
                changed()
            end
            sx = sx + bw + 4
        end
        if kind == 'Y' then
            -- JOB [ All jobs v ]  dropdown, right side of the sort row
            local cur_job = state.stag_job
            local label = job_label(cur_job)
            local dw = job_drop_w()
            local dx = px + pw - dw
            text(dx - text_w('JOB') - 8, py, cur_job and head.color or HUD.faint, 'JOB')
            local dc, dh = hit('##stp_job_drop', dx, py - 2, dw, lh + 4)
            dl:AddRectFilled({ dx, py - 2 }, { dx + dw, py + lh + 2 },
                col(cur_job and head.color or HUD.faint, cur_job and 0.28 or (dh and 0.22 or 0.10)), 4)
            text(dx + 6, py, cur_job and HUD.text or HUD.muted, label)
            text(dx + dw - text_w('v') - 6, py, HUD.muted, 'v')
            if dh then imgui.SetTooltip('Only list the spells this job can cast') end
            if dc then imgui.OpenPopup('##stp_job_pop') end
            if imgui.BeginPopup('##stp_job_pop') then
                local opts = { false, 'MINE' }
                for _, j in ipairs(YJOBS) do opts[#opts + 1] = j end
                for _, v in ipairs(opts) do
                    local val = v or nil
                    if imgui.Selectable(job_label(val), val == cur_job) then
                        state.stag_job = val
                        changed()
                    end
                end
                imgui.EndPopup()
            end
        end
        py = py + lh + 8

        if #m.rows == 0 then
            text(px, py, HUD.faint, m.job and ('Nothing here for ' .. m.job) or 'Nothing here works right now')
        end
        local flip = nil
        for _, r in ipairs(m.rows) do
            local it = r.it
            local right = px + pw
            local is_done = done[it.key] == true
            -- check box: tick off what you've already tried on this NM
            if ctx.pin_box(it.win_id, px, py + (lh - bs) * 0.5, bs, is_done, 'Tried - click to uncheck', '') then
                flip = it.key
            end
            local nx = px + bs + 6
            local clicked, hov = hit(it.row_id, nx - 4, py - 1, right - nx + 4, lh + 2)
            if clicked then flip = it.key end
            if hov then
                dl:AddRectFilled({ nx - 4, py - 1 }, { right + 2, py + lh + 1 }, col(HUD.sel_fill, 0.55), 4)
                imgui.SetTooltip(r.tip .. (is_done and '\nChecked off - click to uncheck' or '\nClick to check off'))
            end
            local tc = is_done and HUD.faint or (r.live and HUD.text or HUD.muted)
            dot(nx + 4, py + lh * 0.5, 3, is_done and HUD.faint or r.dot,
                (not is_done and r.live and kind ~= 'R' and not head.whole) and (0.5 + T.pulse(2) * 0.5) or nil)
            text(nx + 14, py, tc, it.name)
            if is_done then   -- strike through the name
                dl:AddLine({ nx + 12, py + lh * 0.55 }, { nx + 16 + r.name_w, py + lh * 0.55 }, col(HUD.faint, 0.9), 1.5)
            end
            if r.sub then text(nx + m.sub_x, py, HUD.faint, r.sub) end
            if r.tag then
                local rx = nx + m.tag_x
                if r.pill then pill(rx, py, r.tag, is_done and HUD.faint or r.tag_col, 0.18)
                else text(rx, py, is_done and HUD.faint or r.tag_col, r.tag) end
            end
            py = py + lh + 3
        end
        if flip then done[flip] = (not done[flip]) or nil end
        advance(w, m.h)
    end

    ----------------------------------------------------------------------------
    -- The on-screen windows (one per colour).
    ----------------------------------------------------------------------------
    local wins = { R = { open = { true } }, B = { open = { true } }, Y = { open = { true } } }
    local FLAGS = nil

    local function render_one(kind)
        local m = build(kind)
        if not m.shown then return end
        local win = wins[kind]

        ctx.push_style()
        local scale = state.stag_scale or 1
        local font_pushed = T.push_font(scale)
        imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 })
        imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 })
        imgui.PushStyleColor(ImGuiCol_Border, { 0, 0, 0, 0 })
        local pw = m.w * (font_pushed == 'sized' and 1 or scale) + ui.inset * 2
        local ph = win.h or (line_h() * 4 + 30)
        imgui.SetNextWindowSize({ pw, ph }, ImGuiCond_Always)
        if not win.pos then   -- first time: down the left side, one under the other
            local vp = ctx.main_viewport()
            win.pos = { vp[1] + 20, vp[2] + vp[4] * KIND[kind].y }
        end
        ctx.place_window(win, pw, ph)
        FLAGS = FLAGS or bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoResize,
            ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoFocusOnAppearing,
            ImGuiWindowFlags_NoMove, ctx.NO_DOCK)
        ctx.undock_next()
        win.open[1] = true
        if imgui.Begin(KIND[kind].title, win.open, FLAGS) then
            if font_pushed ~= 'sized' then pcall(imgui.SetWindowFontScale, scale) end
            pcall(imgui.SetScrollX, 0)
            pcall(imgui.SetScrollY, 0)
            local saved_cw, saved_left = ui.cw, ui.left_x
            local _, top = imgui.GetCursorScreenPos()
            T.begin_content(pw)
            render_panel(kind, m)
            T.end_content()
            local _, bottom = imgui.GetCursorScreenPos()
            win.h = math.max(20, bottom - top)
            -- Right-click a panel: open abyhub on its STAGGERS tab.
            if ctx.call(imgui.IsWindowHovered) and ctx.call(imgui.IsMouseClicked, 1) then
                state.tab = 2
                state.visible[1] = true
                ctx.save_settings()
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

    function M.render_window()
        if next(state.stag_pins) == nil and next(state.stag_sections) == nil then return end
        if state.stag_only_aby and not ctx.in_abyssea() then return end
        for _, kind in ipairs(KIND_ORDER) do render_one(kind) end
    end

    return M
end
