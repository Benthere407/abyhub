addon.name = 'abyhub'
addon.author = 'Laudout'
addon.version = '3.3.0'
addon.desc = 'Abyssea + Empyrean toolkit: key items, staggers, atma, lights, Empyrean armour, NMs and weapons.'

require('common')

local chat = require('chat')
local imgui = require('imgui')
local bit = require('bit')

local T = require('abytheme')     -- shared drawing helpers (blue framed theme)
local win_reset_request = false   -- set by /aby reset
local win_debug_request = false   -- set by /aby debug

-- Ashita's ImGui has docking turned on: dragging a window to the screen edge docks
-- it and it gets stretched to fill the screen. abyhub's windows opt out of that.
local NO_DOCK = ImGuiWindowFlags_NoDocking or 0
local function undock_next()
    -- If an earlier session left the window docked (saved in imgui.ini), pull it out.
    if type(imgui.SetNextWindowDockID) == 'function' then
        pcall(imgui.SetNextWindowDockID, 0, ImGuiCond_Always)
    end
end

-- Ashita's ImGui also has multi-viewports: a window dragged past the edge of the
-- game window becomes its own OS window, which Ashita draws stretched over the
-- whole screen. So every abyhub window is pinned to the game's main viewport and
-- kept inside it (it stops at the edge instead of crossing it).
local function main_viewport()
    local ok, vp = pcall(imgui.GetMainViewport)
    if ok and vp then
        local ok2, r = pcall(function()
            return { vp.Pos.x, vp.Pos.y, vp.Size.x, vp.Size.y, vp.ID }
        end)
        if ok2 and r and tonumber(r[3]) and r[3] > 0 then return r end
    end
    local io_ok, io = pcall(imgui.GetIO)
    local w = (io_ok and io and io.DisplaySize and io.DisplaySize.x) or 1920
    local h = (io_ok and io and io.DisplaySize and io.DisplaySize.y) or 1080
    return { 0, 0, w, h, nil }
end

-- abyhub moves its own windows (ImGui's dragging is switched off with NoMove).
-- ImGui's drag lets a window cross the game window's edge, which is what turns it
-- into a separate OS window; doing the drag here, the window simply stops at the
-- edge. st = { pos = {x, y}, drag = {...} } per window.

local function clamp_pos(x, y, w, h)
    local vp = main_viewport()
    x = math.max(vp[1], math.min(x, vp[1] + vp[3] - w))
    y = math.max(vp[2], math.min(y, vp[2] + vp[4] - h))
    return x, y
end

-- Before Begin: keep the window in the game's viewport, at our position.
local function place_window(st, w, h)
    local vp = main_viewport()
    if vp[5] ~= nil and type(imgui.SetNextWindowViewport) == 'function' then
        pcall(imgui.SetNextWindowViewport, vp[5])
    end
    if st.pos then
        st.pos[1], st.pos[2] = clamp_pos(st.pos[1], st.pos[2], w, h)
        imgui.SetNextWindowPos({ st.pos[1], st.pos[2] }, ImGuiCond_Always)
    end
end

local function call(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    return nil
end

-- Inside the window, after its contents: start / continue / end a drag. A drag
-- starts on any empty part of the window (not on a tab, button or row).
local function drag_window(st)
    local wx, wy = call(imgui.GetWindowPos)
    if not st.pos and tonumber(wx) then st.pos = { wx, wy } end
    local mx, my = call(imgui.GetMousePos)
    if not tonumber(mx) or not tonumber(my) then return end
    if st.drag then
        if call(imgui.IsMouseDown, 0) then
            st.pos = { st.drag[3] + (mx - st.drag[1]), st.drag[4] + (my - st.drag[2]) }
        else
            st.drag = nil
        end
    elseif call(imgui.IsMouseClicked, 0) and call(imgui.IsWindowHovered) and not call(imgui.IsAnyItemHovered) then
        st.drag = { mx, my, st.pos and st.pos[1] or wx, st.pos and st.pos[2] or wy }
    end
end

local empy = require('abyempy')   -- Empyrean tab (armour, NMs, weapon trials)
local moblights = require('abymoblights')   -- light circles above mob names (/aby ml)

local state = {
    visible = { false },
    tab = 1,
    pages = {},

    show_all = { false },
    compact = { false },
    search = { '' },         -- the header's search box
    target = 'No target',
    vana_hour = 0,
    vana_minute = 0,
    vana_day = 0,
    vana_weekday = 0,
    vana_ok = false,
    pVanaTime = 0,
    pinned = {},             -- [boss name] = true: its key items show in the on-screen panel
    ui_scale = 1,            -- main window scale (the header's < 100% > stepper), 0.75 - 1.5
    lights_scale = 1,        -- on-screen lights bar scale
    pins_scale = 1,          -- on-screen key item panel scale
    pins_compact = false,    -- key item panel: boss names + counts only
    pins_hide_owned = false, -- key item panel: only list key items you still need
    pins_show_source = false,-- key item panel: show which NM drops each key item
    pins_only_aby = false,   -- key item panel: only while you're in Abyssea
    stag_pins = {},          -- ['R:Red Lotus'] = true: stagger WS / spells shown in the on-screen panel
    stag_sections = {},      -- [R|B|Y] = true: that whole colour is popped out on screen
    stag_sort = {},          -- [R|B|Y] = 'weapon' | 'element': row order on that pop-out
    stag_job = nil,          -- pop-out job filter: nil (all) | 'MINE' | 'WAR' ...
    stag_scale = 1,          -- on-screen stagger panel scale
    stag_only_aby = false,   -- stagger panel: only while you're in Abyssea
    stag_only_now = false,   -- stagger panel: only what works right now
}

local AREAS = {
    {
        name = 'Abyssea-Konschtat', zone = 15, exp = 'vision',
        kis = {
            {1459, 'Fragrant Treant Petal'},
            {1460, 'Fetid Rafflesia Stalk'},
            {1461, 'Decaying Morbol Tooth'},
            {1462, 'Turbid Slime Oil'},
            {1463, 'Venomous Peiste Claw'},
            {1464, 'Tattered Hippogryph Wing'},
            {1465, 'Cracked Wivre Horn'},
            {1466, 'Mucid Ahriman Eyeball'},
            {1467, 'Twisted Tonberry Crown'},
        },
    },
    {
        name = 'Abyssea-Tahrongi', zone = 45, exp = 'vision',
        kis = {
            {1468, 'Veinous Hecteyes Eyelid'},
            {1469, 'Torn Bat Wing'},
            {1470, 'Gory Scorpion Claw'},
            {1471, 'Mossy Adamantoise Shell'},
            {1472, 'Fat-lined Cockatrice Skin'},
            {1473, 'Sodden Sandworm Husk'},
            {1474, 'Luxuriant Manticore Mane'},
            {1475, 'Sticky Gnat Wing'},
            {1476, 'Overgrown Mandragora Flower'},
            {1477, 'Chipped Sandworm Tooth'},
        },
    },
    {
        name = 'Abyssea-La Theine', zone = 132, exp = 'vision',
        kis = {
            {1478, 'Marbled Mutton Chop'},
            {1479, 'Bloodied Saber Tooth'},
            {1480, 'Blood-smeared Gigas Helm'},
            {1481, 'Glittering Pixie Choker'},
            {1482, 'Dented Gigas Shield'},
            {1483, 'Warped Gigas Armband'},
            {1484, 'Severed Gigas Collar'},
            {1485, 'Pellucid Fly Eye'},
            {1486, 'Shimmering Pixie Pinion'},
        },
    },
    -- Scars of Abyssea / Heroes of Abyssea (LSB data; Misareaux, Vunkerl and
    -- Uleguerand from bg-wiki / FFXIclopedia, as LSB hasn't implemented them yet)
    {
        name = 'Abyssea-Attohwa', zone = 215, exp = 'scars',
        kis = {
            {1488, 'Venomous Wamoura Feeler'},
            {1489, 'Bulbous Crawler Cocoon'},
            {1490, 'Distended Chigoe Abdomen'},
            {1491, 'Mucid Worm Segment'},
            {1492, 'Shriveled Hecteyes Stalk'},
            {1493, 'Blotched Doomed Tongue'},
            {1494, 'Cracked Skeleton Clavicle'},
            {1495, 'Writhing Ghost Finger'},
            {1496, 'Rusted Hound Collar'},
            {1497, 'Hollow Dragon Eye'},
        },
    },
    {
        name = 'Abyssea-Misareaux', zone = 216, exp = 'scars',
        kis = {
            {1498, 'Bloodstained Bugard Fang'},
            {1499, 'Gnarled Lizard Nail'},
            {1500, 'Molted Peiste Skin'},
            {1501, 'Jagged Apkallu Beak'},
            {1502, 'Clipped Bird Wing'},
            {1503, 'Bloodied Bat Fur'},
            {1504, 'Glistening Orobon Liver'},
            {1505, 'Doffed Poroggo Hat'},
            {1506, 'Scalding Ironclad Spike'},
            {1507, 'Blazing Cluster Soul'},
        },
    },
    {
        name = 'Abyssea-Vunkerl', zone = 217, exp = 'scars',
        kis = {
            {1508, 'Ingrown Taurus Nail'},
            {1509, 'Ossified Gargouille Hand'},
            {1510, 'Imbrued Vampyr Fang'},
            {1511, 'Glossy Sea Monk Sucker'},
            {1512, 'Shimmering Pugil Scale'},
            {1513, 'Decayed Dvergr Tooth'},
            {1514, 'Pulsating Soulflayer Beard'},
            {1515, 'Chipped Imp\'s Olifant'},
            {1516, 'Warped Smilodon Choker'},
            {1517, 'Malodorous Marid Fur'},
        },
    },
    {
        name = 'Abyssea-Altepa', zone = 218, exp = 'heroes',
        kis = {
            {1518, 'Broken Iron Giant Spike'},
            {1519, 'Rusted Chariot Gear'},
            {1520, 'Steaming Cerberus Tongue'},
            {1521, 'Bloodied Dragon Ear'},
            {1522, 'Resplendent Roc Quill'},
        },
    },
    {
        name = 'Abyssea-Uleguerand', zone = 253, exp = 'heroes',
        kis = {
            {1523, 'Warped Iron Giant Nail'},
            {1524, 'Dented Chariot Shield'},
            {1525, 'Torn Khimaira Wing'},
            {1526, 'Begrimed Dragon Hide'},
            {1527, 'Decaying Diremite Fang'},
        },
    },
    {
        name = 'Abyssea-Grauberg', zone = 254, exp = 'heroes',
        kis = {
            {1528, 'Shattered Iron Giant Chain'},
            {1529, 'Warped Chariot Plate'},
            {1530, 'Venomous Hydra Fang'},
            {1531, 'Vacant Bugard Eye'},
            {1532, 'Variegated Uragnite Shell'},
        },
    },
}

local BOSSES = {
    {
        area = 'Abyssea-Konschtat',
        name = 'Eccentric Eve',
        kis = {1459, 1460, 1461, 1462, 1463},
    },
    {
        area = 'Abyssea-Konschtat',
        name = 'Kukulkan',
        kis = {1464, 1465, 1466},
    },
    {
        area = 'Abyssea-Konschtat',
        name = 'Bloodeye Vileberry',
        kis = {1467},
    },
    {
        area = 'Abyssea-Tahrongi',
        name = 'Chloris',
        kis = {1468, 1469, 1470, 1471},
    },
    {
        area = 'Abyssea-Tahrongi',
        name = 'Glavoid',
        kis = {1472, 1473, 1474, 1475},
    },
    {
        area = 'Abyssea-Tahrongi',
        name = 'Lacovie',
        kis = {1476, 1477},
    },
    {
        area = 'Abyssea-La Theine',
        name = 'Briareus',
        kis = {1482, 1483, 1484},
    },
    {
        area = 'Abyssea-La Theine',
        name = 'Carabosse',
        kis = {1485, 1486},
    },
    {
        area = 'Abyssea-La Theine',
        name = 'Hadhayosh',
        kis = {1478, 1479, 1481, 1480},
    },
    -- Scars / Heroes
    { area = 'Abyssea-Attohwa', name = 'Itzpapalotl', kis = {1488, 1489, 1490} },
    { area = 'Abyssea-Attohwa', name = 'Smok', kis = {1497} },
    { area = 'Abyssea-Attohwa', name = 'Titlacauan', kis = {1493, 1494, 1495, 1496} },
    { area = 'Abyssea-Attohwa', name = 'Ulhuadshi', kis = {1491, 1492} },
    { area = 'Abyssea-Misareaux', name = 'Amhuluk', kis = {1501, 1502, 1503} },
    { area = 'Abyssea-Misareaux', name = 'Cirein-croin', kis = {1504, 1505} },
    { area = 'Abyssea-Misareaux', name = 'Ironclad Pulverizer', kis = {1506, 1507} },
    { area = 'Abyssea-Misareaux', name = 'Sobek', kis = {1498, 1499, 1500} },
    { area = 'Abyssea-Vunkerl', name = 'Bukhis', kis = {1508, 1509, 1510} },
    { area = 'Abyssea-Vunkerl', name = 'Durinn', kis = {1513, 1514, 1515} },
    { area = 'Abyssea-Vunkerl', name = 'Karkadann', kis = {1516, 1517} },
    { area = 'Abyssea-Vunkerl', name = 'Sedna', kis = {1511, 1512} },
    { area = 'Abyssea-Altepa', name = 'Bennu', kis = {1522} },
    { area = 'Abyssea-Altepa', name = 'Dragua', kis = {1521} },
    { area = 'Abyssea-Altepa', name = 'Orthrus', kis = {1520} },
    { area = 'Abyssea-Altepa', name = 'Rani', kis = {1518, 1519} },
    { area = 'Abyssea-Uleguerand', name = 'Apademak', kis = {1525} },
    { area = 'Abyssea-Uleguerand', name = 'Isgebind', kis = {1526} },
    { area = 'Abyssea-Uleguerand', name = 'Pantokrator', kis = {1523, 1524} },
    { area = 'Abyssea-Uleguerand', name = 'Resheph', kis = {1527} },
    { area = 'Abyssea-Grauberg', name = 'Alfard', kis = {1530} },
    { area = 'Abyssea-Grauberg', name = 'Amphitrite', kis = {1532} },
    { area = 'Abyssea-Grauberg', name = 'Azdaja', kis = {1531} },
    { area = 'Abyssea-Grauberg', name = 'Raja', kis = {1528, 1529} },
}

-- Which NM drops each pop key item (LSB scripts/globals/abyssea.lua).
local KI_SOURCE = {
    [1459] = 'Gangly Gean',
    [1460] = 'Raskovnik',
    [1461] = 'Clingy Clare',
    [1462] = 'Fistule',
    [1463] = 'Kukulkan',
    [1464] = 'Alkonost',
    [1465] = 'Keratyrannos',
    [1466] = 'Arimaspi',
    [1467] = 'Tonberry Lieje',
    [1468] = 'Ophanim',
    [1469] = 'Treble Noctules',
    [1470] = 'Hedetet',
    [1471] = 'Chukwa',
    [1472] = 'Alectryon',
    [1473] = 'Minhocao',
    [1474] = 'Muscaliet',
    [1475] = 'Adze',
    [1476] = 'Chloris',
    [1477] = 'Glavoid',
    [1478] = 'Trudging Thomas',
    [1479] = 'Megantereon',
    [1480] = 'Briareus',
    [1481] = 'Carabosse',
    [1482] = 'Adamastor',
    [1483] = 'Pantagruel',
    [1484] = 'Grandgousier',
    [1485] = 'La Theine Liege',
    [1486] = 'Baba Yaga',
    [1487] = 'Nahn',
    [1488] = 'Granite Borer',
    [1489] = 'Blazing Eruca',
    [1490] = 'Tunga',
    [1491] = 'Pallid Percy',
    [1492] = 'Amun',
    [1493] = 'Gaizkin',
    [1494] = 'Kharon',
    [1495] = 'Drekavac',
    [1496] = 'Gieremund',
    [1497] = 'Svarbhanu',
    [1498] = 'Minax Bugard',
    [1499] = 'Sirrush',
    [1500] = 'Gukumatz',
    [1501] = 'Funereal Apkallu',
    [1502] = 'Manohra',
    [1503] = 'Asanbosam',
    [1504] = 'Cep-Kamuy',
    [1505] = 'Heqet',
    [1506] = 'Ironclad Observer',
    [1507] = 'Abyssic Cluster',
    [1508] = 'Khalkotaur',
    [1509] = 'Quasimodo',
    [1510] = 'Lord Varney',
    [1511] = 'Iku-Turso',
    [1512] = 'Hrosshvalur',
    [1513] = 'Dvalinn',
    [1514] = 'Kadraeth the Hatespawn',
    [1515] = 'Div-e Sepid',
    [1516] = 'Rakshas',
    [1517] = 'Ayravata',
    [1518] = 'Ironclad Smiter',
    [1519] = 'Long-Barreled Chariot',
    [1520] = 'Amarok',
    [1521] = 'Hazhdiha',
    [1522] = 'Ouzelum',
    [1523] = 'Ironclad Triturator',
    [1524] = 'Impervious Chariot',
    [1525] = 'Dhorme Khimaira',
    [1526] = 'Kur',
    [1527] = 'Awahondo',
    [1528] = 'Ironclad Sunderer',
    [1529] = 'Assailer Chariot',
    [1530] = 'Ningishzida',
    [1531] = 'Deelgeed',
    [1532] = 'Melo Melo',
}

local KI_EXPANSIONS = {
    { key = 'vision', label = 'VISION' },
    { key = 'scars',  label = 'SCARS' },
    { key = 'heroes', label = 'HEROES' },
}

local weekdays = {
    'Firesday', 'Earthsday', 'Watersday', 'Windsday',
    'Iceday', 'Lightningday', 'Lightsday', 'Darksday',
}

local RED = {
    {'Sword', 'Red Lotus', 50, 'Fire'},
    {'Great Sword', 'Freezebite', 100, 'Ice'},
    {'Dagger', 'Cyclone', 125, 'Wind'},
    {'Great Katana', 'Jinpu', 150, 'Wind'},
    {'Staff', 'Earth Crusher', 70, 'Earth'},
    {'Polearm', 'Raiden Thrust', 70, 'Lightning'},
    {'Sword', 'Seraph Blade', 125, 'Light'},
    {'Great Katana', 'Koki', 175, 'Light'},
    {'Club', 'Seraph Strike', 40, 'Light'},
    {'Staff', 'Sunburst', 150, 'Light'},
    {'Dagger', 'Energy Drain', 175, 'Dark'},
    {'Scythe', 'Shadow of Death', 70, 'Dark'},
    {'Katana', 'Blade: Ei', 175, 'Dark'},
};

local ELEMENT_MARKERS = {
    Fire      = { symbol = '[FIRE]',      color = { 1.00, 0.35, 0.15, 1.00 } },
    Ice       = { symbol = '[ICE]',       color = { 0.55, 0.80, 1.00, 1.00 } },
    Wind      = { symbol = '[WIND]',      color = { 0.35, 0.95, 0.65, 1.00 } },
    Earth     = { symbol = '[EARTH]',     color = { 0.80, 0.68, 0.25, 1.00 } },
    Lightning = { symbol = '[THUNDER]',   color = { 0.75, 0.55, 1.00, 1.00 } },
    Light     = { symbol = '[LIGHT]',     color = { 1.00, 0.95, 0.78, 1.00 } },
    Dark      = { symbol = '[DARK]',      color = { 0.62, 0.38, 0.72, 1.00 } },
};

local BLUE = {
    {'Piercing', 'Dagger', 'Shadowstitch', 70},
    {'Piercing', 'Dagger', 'Dancing Edge', 200},
    {'Piercing', 'Dagger', 'Shark Bite', 225},
    {'Piercing', 'Dagger', 'Evisceration', 230},
    {'Piercing', 'Polearm', 'Skewer', 200},
    {'Piercing', 'Polearm', 'Wheeling Thrust', 225},
    {'Piercing', 'Polearm', 'Impulse Drive', 240},
    {'Piercing', 'Archery', 'Sidewinder', 175},
    {'Piercing', 'Archery', 'Blast Arrow', 200},
    {'Piercing', 'Archery', 'Arching Arrow', 225},
    {'Piercing', 'Archery', 'Empyreal Arrow', 250},
    {'Piercing', 'Marksmanship', 'Slug Shot', 175},
    {'Piercing', 'Marksmanship', 'Blast Shot', 200},
    {'Piercing', 'Marksmanship', 'Heavy Shot', 225},
    {'Piercing', 'Marksmanship', 'Detonator', 250},

    {'Slashing', 'Sword', 'Vorpal Blade', 200},
    {'Slashing', 'Sword', 'Swift Blade', 225},
    {'Slashing', 'Sword', 'Savage Blade', 240},
    {'Slashing', 'Great Sword', 'Spinning Slash', 225},
    {'Slashing', 'Great Sword', 'Ground Strike', 250},
    {'Slashing', 'Axe', 'Mistral Axe', 225},
    {'Slashing', 'Axe', 'Decimation', 240},
    {'Slashing', 'Great Axe', 'Full Break', 225},
    {'Slashing', 'Great Axe', 'Steel Cyclone', 240},
    {'Slashing', 'Scythe', 'Cross Reaper', 225},
    {'Slashing', 'Scythe', 'Spiral Hell', 240},
    {'Slashing', 'Katana', 'Blade: Ten', 225},
    {'Slashing', 'Katana', 'Blade: Ku', 250},
    {'Slashing', 'Great Katana', 'Gekko', 225},
    {'Slashing', 'Great Katana', 'Kasha', 250},

    {'Blunt', 'Hand-to-Hand', 'Raging Fists', 125},
    {'Blunt', 'Hand-to-Hand', 'Spinning Attack', 150},
    {'Blunt', 'Hand-to-Hand', 'Howling Fist', 200},
    {'Blunt', 'Hand-to-Hand', 'Dragon Kick', 225},
    {'Blunt', 'Hand-to-Hand', 'Asuran Fists', 250},
    {'Blunt', 'Club', 'Skullbreaker', 150},
    {'Blunt', 'Club', 'True Strike', 175},
    {'Blunt', 'Club', 'Judgment', 200},
    {'Blunt', 'Club', 'Hexa Strike', 220},
    {'Blunt', 'Club', 'Black Halo', 230},
    {'Blunt', 'Staff', 'Heavy Swing', 5},
    {'Blunt', 'Staff', 'Shell Crusher', 175},
    {'Blunt', 'Staff', 'Full Swing', 200},
    {'Blunt', 'Staff', 'Spirit Taker', 215},
    {'Blunt', 'Staff', 'Retribution', 230},
};

local YELLOW = {
    {'Firesday', 'Fire', 'Fire III, Fire IV, Firaga III, Flare, Katon: Ni, Ice Threnody, Heat Breath'},
    {'Earthsday', 'Earth', 'Stone III, Stone IV, Stonega III, Quake, Doton: Ni, Lightning Threnody, Magnetite Cloud'},
    {'Watersday', 'Water', 'Water III, Water IV, Waterga III, Flood, Suiton: Ni, Fire Threnody, Maelstrom'},
    {'Windsday', 'Wind', 'Aero III, Aero IV, Aeroga III, Tornado, Huton: Ni, Earth Threnody, Mysterious Light'},
    {'Iceday', 'Ice', 'Blizzard III, Blizzard IV, Blizzaga III, Freeze, Hyoton: Ni, Wind Threnody, Ice Break'},
    {'Lightningday', 'Lightning', 'Thunder III, Thunder IV, Thundaga III, Burst, Raiton: Ni, Water Threnody, Mind Blast'},
    {'Lightsday', 'Light', 'Banish II, Banish III, Banishga, Banishga II, Holy, Flash, Dark Threnody, Radiant Breath'},
    {'Darksday', 'Dark', 'Drain, Aspir, Dispel, Bio II, Kurayami: Ni, Light Threnody, Eyes On Me'},
};

-- Generated from LandSandBoat data/enums/key_item.yaml and scripts/globals/abyssea.lua
-- { key item id, name, NM that drops it or false, zone id or 0 }
local ATMA = {
    { 1279, "Lion", "Hadhayosh", 132 },
    { 1280, "Stout Arm", "Briareus", 132 },
    { 1281, "Twin Claw", "Karkinos", 132 },
    { 1282, "Allure", "Carabosse", 132 },
    { 1283, "Eternity", "Ruminator", 132 },
    { 1284, "Heavens", "Ovni", 132 },
    { 1285, "Baying Moon", "Lugarhoo", 132 },
    { 1286, "Ebon Hoof", "Dozing Dorian", 132 },
    { 1287, "Tremors", "Megamaw Mikey", 132 },
    { 1288, "Savage Tiger", "Megantereon", 132 },
    { 1289, "Voracious Violet", "Eccentric Eve", 15 },
    { 1290, "Cloak and Dagger", "Bloodeye Vileberry", 15 },
    { 1291, "Stormbird", "Turul", 15 },
    { 1292, "Noxious Fang", "Kukulkan", 15 },
    { 1293, "Vicissitude", "Fistule", 15 },
    { 1294, "Beyond", "Hadal Satiator", 15 },
    { 1295, "Stormbreath", "Balaur", 15 },
    { 1296, "Gales", "Alkonost", 15 },
    { 1297, "Thrashing Tendrils", "Raskovnik", 15 },
    { 1298, "Drifter", "Khalamari", 15 },
    { 1299, "Stronghold", "Lacovie", 45 },
    { 1300, "Harvester", "Chloris", 45 },
    { 1301, "Dunes", "Glavoid", 45 },
    { 1302, "Cosmos", "Iratham", 45 },
    { 1303, "Siren Shadow", "Usurper", 45 },
    { 1304, "Impaler", "Myrmecoleon", 45 },
    { 1305, "Adamantine", "Chukwa", 45 },
    { 1306, "Calamity", "Adze", 45 },
    { 1307, "Claw", "Cuelebre", 45 },
    { 1308, "Baleful Bones", "Mictlantecuhtli", 45 },
    { 1309, "Clawed Butterfly", "Itzpapalotl", 215 },
    { 1310, "Desert Worm", "Ulhuadshi", 215 },
    { 1311, "Undying", "Titlacauan", 215 },
    { 1312, "Impregnable Tower", "Yaanei", 215 },
    { 1313, "Smoldering Sky", "Smok", 215 },
    { 1314, "Demonic Skewer", "Lusca", 215 },
    { 1315, "Golden Claw", "Kampe", 215 },
    { 1316, "Glutinous Ooze", "Berstuk", 215 },
    { 1317, "Lightning Beast", "Maahes", 215 },
    { 1318, "Noxious Bloom", "Nightshade", 215 },
    { 1319, "Gnarled Horn", "Sobek", 216 },
    { 1320, "Strangling Wind", "Amhuluk", 216 },
    { 1321, "Deep Devourer", "Cirein-croin", 216 },
    { 1322, "Mounted Champion", "Kutharei", 216 },
    { 1323, "Razed Ruins", "Ironclad Pulverizer", 216 },
    { 1324, "Bludgeoning Brute", "Tristitia", 216 },
    { 1325, "Rapid Reptilian", "Nehebkau", 216 },
    { 1326, "Winged Enigma", "Avalerion", 216 },
    { 1327, "Cradle", "Karkatakam", 216 },
    { 1328, "Untouched", "Nonno", 216 },
    { 1329, "Sanguine Scythe", "Bukhis", 217 },
    { 1330, "Tusked Terror", "Sedna", 217 },
    { 1331, "Minikin Monstrosity", "Durinn", 217 },
    { 1332, "Would-be King", "Sippoy", 217 },
    { 1333, "Blinding Horn", "Karkadann", 217 },
    { 1334, "Demonic Lash", "Ketea", 217 },
    { 1335, "Apparitions", "Seps", 217 },
    { 1336, "Shimmering Shell", "Xan", 217 },
    { 1337, "Murky Miasma", "Chhir Batti", 217 },
    { 1338, "Avaricious Ape", "Hanuman", 217 },
    { 1339, "Merciless Matriarch", "Rani", 218 },
    { 1340, "Brother Wolf", "Orthrus", 218 },
    { 1341, "Earth Wyrm", "Dragua", 218 },
    { 1342, "Ascending One", "Bennu", 218 },
    { 1343, "Scorpion Queen", "Hedjedjet", 218 },
    { 1344, "A Thousand Needles", "Cuijatender", 218 },
    { 1345, "Burning Effigy", "Brulo", 218 },
    { 1346, "Smiting Blow", "Ironclad Smiter", 218 },
    { 1347, "Lone Wolf", "Amarok", 218 },
    { 1348, "Crimson Scale", "Hazhdiha", 218 },
    { 1349, "Scarlet Wing", "Ouzelum", 218 },
    { 1350, "Raised Tail", "Shaula", 218 },
    { 1351, "Sand Emperor", "Emperador de Altepa", 218 },
    { 1352, "Omnipotent", "Pantokrator", 253 },
    { 1353, "War Lion", "Apademak", 253 },
    { 1354, "Frozen Fetters", "Isgebind", 253 },
    { 1355, "Plaguebringer", "Resheph", 253 },
    { 1356, "Shrieking One", "Empousa", 253 },
    { 1357, "Holy Mountain", "Indrik", 253 },
    { 1358, "Lake Lurker", "Ogopogo", 253 },
    { 1359, "Crushing Cudgel", "Ironclad Triturator", 253 },
    { 1360, "Purgatory", "Dhorme Khimaira", 253 },
    { 1361, "Blighted Breath", "Kur", 253 },
    { 1362, "Persistent Predator", "Awahondo", 253 },
    { 1363, "Stone God", "Blanga", 253 },
    { 1364, "Sun Eater", "Yaguarogui", 253 },
    { 1365, "Despot", "Raja", 254 },
    { 1366, "Solitary One", "Alfard", 254 },
    { 1367, "Winged Gloom", "Azdaja", 254 },
    { 1368, "Sea Daughter", "Amphitrite", 254 },
    { 1369, "Hateful Stream", "Fuath", 254 },
    { 1370, "Foe Flayer", "Fleshflayer Killakriq", 254 },
    { 1371, "Endless Nightmare", "Maere", 254 },
    { 1372, "Sundering Slash", "Ironclad Sunderer", 254 },
    { 1373, "Entwined Serpents", "Ningishzida", 254 },
    { 1374, "Horned Beast", "Deelgeed", 254 },
    { 1375, "Aquatic Ardor", "Melo Melo", 254 },
    { 1376, "Fallen One", "Teugghia", 254 },
    { 1377, "Fires and Flares", "Bomblix Flamefinger", 254 },
    { 1378, "Apocalypse", false, 0 },
    { 1655, "Heir", false, 0 },
    { 1656, "Hero", false, 0 },
    { 1657, "Full Moon", false, 0 },
    { 1658, "Illusions", false, 0 },
    { 1659, "Banisher", false, 0 },
    { 1660, "Sellsword", false, 0 },
    { 1661, "A Future Fabulous", false, 0 },
    { 1662, "Camaraderie", false, 0 },
    { 1663, "Truthseeker", false, 0 },
    { 1664, "Azure Sky", false, 0 },
    { 1665, "Echoes", false, 0 },
    { 1666, "Dread", false, 0 },
    { 1667, "Ambition", false, 0 },
    { 1668, "Beast King", false, 0 },
    { 1669, "Kirin", false, 0 },
    { 1670, "Hell's Guardian", false, 0 },
    { 1671, "Luminous Wings", false, 0 },
    { 1672, "Dragon Rider", false, 0 },
    { 1673, "Impenetrable", false, 0 },
    { 1674, "Alpha and Omega", false, 0 },
    { 1675, "Ultimate", false, 0 },
    { 1676, "Hybrid Beast", false, 0 },
    { 1677, "Dark Depths", false, 0 },
    { 1678, "Zenith", false, 0 },
    { 1679, "Perfect Attendance", false, 0 },
    { 1680, "Rescuer", false, 0 },
    { 1681, "Nightmares", false, 0 },
    { 1682, "Einherjar", false, 0 },
    { 1683, "Illuminator", false, 0 },
    { 1684, "Bushin", false, 0 },
    { 1685, "Ace Angler", false, 0 },
    { 1686, "Master Crafter", false, 0 },
    { 1687, "Ingenuity", false, 0 },
    { 1688, "Griffon's Claw", false, 0 },
    { 1689, "Fetching Footpad", false, 0 },
    { 1690, "Undying Loyalty", false, 0 },
    { 1691, "Royal Lineage", false, 0 },
    { 1692, "Shattering Star", false, 0 },
    { 1693, "Cobra Commander", false, 0 },
    { 1694, "Roaring Laughter", false, 0 },
    { 1695, "Dark Blade", false, 0 },
    { 1696, "Ducal Guard", false, 0 },
    { 1697, "Harmony", false, 0 },
    { 1698, "Revelations", false, 0 },
    { 1699, "Savior", false, 0 },
}

-- { group, { { key item id, gem colour }, ... } }
local ABYSSITES = {
    { 'Sojourn', { { 1379, 'ivory' }, { 1380, 'scarlet' }, { 1381, 'jade' }, { 1382, 'sapphire' }, { 1383, 'indigo' }, { 1384, 'emerald' } } },
    { 'Celerity', { { 1385, 'azure' }, { 1386, 'crimson' }, { 1387, 'ivory' } } },
    { 'Avarice', { { 1388, 'viridian' }, { 1389, 'ivory' }, { 1390, 'vermillion' } } },
    { 'Confluence', { { 1391, 'ivory' }, { 1392, 'crimson' }, { 1393, 'indigo' } } },
    { 'Expertise', { { 1394, 'ivory' }, { 1395, 'jade' }, { 1396, 'emerald' } } },
    { 'Fortune', { { 1397, 'ivory' }, { 1398, 'sapphire' }, { 1399, 'emerald' } } },
    { 'Kismet', { { 1400, 'scarlet' }, { 1401, 'ivory' }, { 1402, 'vermillion' } } },
    { 'Prosperity', { { 1403, 'azure' }, { 1404, 'jade' }, { 1405, 'ivory' } } },
    { 'Destiny', { { 1406, 'viridian' }, { 1407, 'crimson' }, { 1408, 'ivory' } } },
    { 'Acumen', { { 1409, 'ivory' }, { 1410, 'crimson' }, { 1411, 'emerald' } } },
    { 'Lenity', { { 1412, 'scarlet' }, { 1413, 'azure' }, { 1414, 'viridian' }, { 1415, 'jade' }, { 1416, 'sapphire' }, { 1417, 'crimson' }, { 1418, 'vermillion' }, { 1419, 'indigo' }, { 1420, 'emerald' } } },
    { 'Perspicacity', { { 1421, 'scarlet' }, { 1422, 'ivory' }, { 1423, 'vermillion' } } },
    { 'Reaper', { { 1424, 'azure' }, { 1425, 'ivory' }, { 1426, 'indigo' } } },
    { 'Guerdon', { { 1427, 'viridian' }, { 1428, 'ivory' }, { 1429, 'vermillion' } } },
    { 'Furtherance', { { 1430, 'scarlet' }, { 1431, 'sapphire' }, { 1432, 'ivory' } } },
    { 'Merit', { { 1433, 'azure' }, { 1434, 'viridian' }, { 1435, 'jade' }, { 1436, 'sapphire' }, { 1437, 'ivory' }, { 1438, 'indigo' } } },
    { 'Lunar', { { 1439, 'lunar' }, { 1440, 'lunar' }, { 1441, 'lunar' } } },
    { 'Discernment', { { 1442, 'ivory' } } },
    { 'Cosmos', { { 1443, 'azure' } } },
}

local function read_u32_packet(b, offset)
    local i = offset + 1
    return (b[i] or 0)
        + ((b[i + 1] or 0) * 0x100)
        + ((b[i + 2] or 0) * 0x10000)
        + ((b[i + 3] or 0) * 0x1000000)
end

-- Key items. The server sends the whole key item list (0x055, one packet per
-- 512-item page) when you zone, and again whenever a key item is added or used.
-- So that a reload doesn't need a zone, the last pages are also saved per
-- character (ki_<name>.lua) and read back on load, and the game's own memory is
-- checked as a positive-only fallback (CatsEye can report false there for key
-- items you do own, so it may add an owned item but never removes one).
local ki_cache = { owner = nil, pages = {} }

local function ki_char_name()
    local ok, n = pcall(function() return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0) end)
    if ok and n ~= nil and n ~= '' then return n end
    return nil
end

local function ki_cache_file(name)
    return ('%s/ki_%s.lua'):format(addon.path, name)
end

local function save_ki_cache()
    local name = ki_char_name()
    if not name then return end
    pcall(function()
        local f = io.open(ki_cache_file(name), 'w')
        if not f then return end
        local parts = {}
        for pt, page in pairs(state.pages) do
            local bytes = {}
            for n = 0, 63 do bytes[#bytes + 1] = tostring(page[n] or 0) end
            parts[#parts + 1] = ('[%d] = { %s }'):format(pt, table.concat(bytes, ', '))
        end
        f:write('return { ' .. table.concat(parts, ', ') .. ' }\n')
        f:close()
    end)
end

-- Reads the saved pages once per character (called every frame; cheap when nothing changed).
local function load_ki_cache()
    local name = ki_char_name()
    if not name or name == ki_cache.owner then return end
    ki_cache.owner, ki_cache.pages = name, {}
    local ok, data = pcall(dofile, ki_cache_file(name))
    if ok and type(data) == 'table' then
        for pt, bytes in pairs(data) do
            if tonumber(pt) and type(bytes) == 'table' then
                local page = {}
                for n = 0, 63 do page[n] = tonumber(bytes[n + 1]) or 0 end
                ki_cache.pages[pt] = page
            end
        end
    end
end

local function capture_ki_packet(e)
    if e.id ~= 0x055 then return end

    local b = e.data:bytes()
    if not b then return end

    local page_type = read_u32_packet(b, 0x84)
    local available = {}

    for n = 0, 63 do
        available[n] = b[0x05 + n] or 0
    end

    state.pages[page_type] = available
    save_ki_cache()
end

local function page_bit(page, id)
    local offset = id % 0x200
    local value = page[math.floor(offset / 8)] or 0
    return bit.band(bit.rshift(value, offset % 8), 1) == 1
end

local function memory_has_key_item(id)
    local ok, has = pcall(function() return AshitaCore:GetMemoryManager():GetPlayer():HasKeyItem(id) end)
    return ok and has == true
end

local function has_key_item(id)
    local page_type = math.floor(id / 0x200)

    -- This session's packet is the truth.
    local live = state.pages[page_type]
    if live then return page_bit(live, id) end

    -- Otherwise: the saved list, plus anything the game's memory says you own.
    local saved = ki_cache.pages[page_type]
    if saved and page_bit(saved, id) then return true end
    return memory_has_key_item(id)
end

-- Pop key items are on page 2 (ids 1024-1535).
local function has_required_page()
    if state.pages[2] ~= nil or ki_cache.pages[2] ~= nil then return true end
    -- Nothing saved yet (first use): go by memory if it knows any Abyssea pop key item.
    for id = 1459, 1532 do
        if memory_has_key_item(id) then return true end
    end
    return false
end

-- Where the key item list came from (for the KEY ITEMS tab).
local function ki_data_source()
    if state.pages[2] ~= nil then return 'live' end
    if ki_cache.pages[2] ~= nil then return 'saved' end
    return 'memory'
end

-- Pop key items owned / total, for one expansion ('vision', 'scars', 'heroes').
local function count_owned(exp)
    local owned, total = 0, 0
    for _, area in ipairs(AREAS) do
        if area.exp == exp then
            for _, ki in ipairs(area.kis) do
                total = total + 1
                if has_key_item(ki[1]) then owned = owned + 1 end
            end
        end
    end
    return owned, total
end

-- Which expansion the KEY ITEMS tab shows: follows you into an Abyssea zone,
-- otherwise whatever you last picked.
local ki_view = { exp = 'vision', last_zone = -1 }
local function ki_follow_zone()
    local ok, z = pcall(function() return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0) end)
    z = ok and tonumber(z) or 0
    if z == ki_view.last_zone then return end
    ki_view.last_zone = z
    for _, area in ipairs(AREAS) do
        if area.zone == z then ki_view.exp = area.exp end
    end
end

local function get_ki_name(area, id)
    for _, ki in ipairs(area.kis) do
        if ki[1] == id then return ki[2] end
    end
    return ('KI %d'):format(id)
end

local function count_area_owned(area)
    local owned = 0
    for _, ki in ipairs(area.kis) do
        if has_key_item(ki[1]) then owned = owned + 1 end
    end
    return owned
end

local VANA_EPOCH_OFFSET = 92514960

local function init_vana_time()
    state.pVanaTime = ashita.memory.find(
        'FFXiMain.dll', 0,
        'B0015EC390518B4C24088D4424005068',
        0x34, 0
    )

    state.vana_ok = state.pVanaTime ~= nil and state.pVanaTime ~= 0

    if not state.vana_ok then
        print(chat.header(addon.name):append(chat.error(
            'Vana-diel clock signature not found; Blue/Yellow auto-selection disabled.'
        )))
    end
end

local function update_vana_time()
    if not state.vana_ok then return end

    local clock_ptr = ashita.memory.read_uint32(state.pVanaTime)
    if not clock_ptr or clock_ptr == 0 then return end

    local raw = ashita.memory.read_uint32(clock_ptr + 0x0C)
    if not raw then return end

    local ts = (raw + VANA_EPOCH_OFFSET) * 25
    local day = math.floor(ts / 86400)
    local hour = math.floor(ts / 3600) % 24
    local minute = math.floor(ts / 60) % 60
    local weekday = day % 8

    state.vana_day = day
    state.vana_hour = hour
    state.vana_minute = minute
    state.vana_weekday = weekday
end

local function update_target()
    local index = AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0)
    local target = GetEntity(index)

    if target and target.Name and target.Name ~= '' then
        state.target = target.Name
    else
        state.target = 'No target'
    end
end

local function blue_window()
    local hour = state.vana_hour

    if hour >= 6 and hour < 14 then
        return 'Piercing'
    elseif hour >= 14 and hour < 22 then
        return 'Slashing'
    else
        return 'Blunt'
    end
end

local function current_day()
    return weekdays[state.vana_weekday + 1] or 'Unknown day'
end

--------------------------------------------------------------------------------
-- Abyssea lights
--
-- LandSandBoat keeps lights server-side. The client only learns about them from:
--   * 0x027 LIGHTS_MESSAGE_1 / _2 (/heal in Abyssea with Visitant, or a
--     Conflux Surveyor check)                                -> exact totals
--   * 0x02A BODY_EMITS_OFFSET + light (on gain)             -> intensity tier only
-- Exact totals are taken from the check; gains in between are estimated from the
-- tier and flagged with "~" until the next check.
--------------------------------------------------------------------------------

-- Order matches xi.abyssea.lightType on the server.
local LIGHTS = {
    { key = 'pearl',   name = 'Pearlescent', label = 'PEARL',   cap = 230, max_tier = 2, color = { 0.93, 0.93, 0.98, 1 } },
    { key = 'golden',  name = 'Golden',      label = 'GOLDEN',  cap = 200, max_tier = 2, color = { 1.00, 0.80, 0.30, 1 } },
    { key = 'silvery', name = 'Silvery',     label = 'SILVERY', cap = 200, max_tier = 2, color = { 0.74, 0.80, 0.88, 1 } },
    { key = 'ebon',    name = 'Ebon',        label = 'EBON',    cap = 200, max_tier = 2, color = { 0.56, 0.48, 0.70, 1 } },
    { key = 'azure',   name = 'Azure',       label = 'AZURE',   cap = 255, max_tier = 4, color = { 0.34, 0.62, 1.00, 1 } },
    { key = 'ruby',    name = 'Ruby',        label = 'RUBY',    cap = 255, max_tier = 4, color = { 1.00, 0.34, 0.38, 1 } },
    { key = 'amber',   name = 'Amber',       label = 'AMBER',   cap = 255, max_tier = 4, color = { 1.00, 0.62, 0.22, 1 } },
}
local LIGHT_DISPLAY_ORDER = { 1, 4, 2, 3, 5, 6, 7 } -- pearl, ebon, golden, silvery, azure, ruby, amber

-- Per-zone dialog message IDs from LSB scripts/zones/Abyssea-*/IDs.lua
-- { LIGHTS_MESSAGE_1, LIGHTS_MESSAGE_2, BODY_EMITS_OFFSET }
local LIGHT_MSG_A = { 7339, 7340, 7522 }
local LIGHT_MSG_B = { 7238, 7239, 7421 }
local ABYSSEA_ZONES = {
    [15]  = LIGHT_MSG_A, -- Konschtat
    [45]  = LIGHT_MSG_A, -- Tahrongi
    [132] = LIGHT_MSG_A, -- La Theine
    [215] = LIGHT_MSG_B, -- Attohwa
    [216] = LIGHT_MSG_A, -- Misareaux
    [217] = LIGHT_MSG_A, -- Vunkerl
    [218] = LIGHT_MSG_A, -- Altepa
    [253] = LIGHT_MSG_B, -- Uleguerand
    [254] = LIGHT_MSG_A, -- Grauberg
}

-- Estimated gain per intensity tier (LSB drops are 5/8/16 or 16 x 1-4).
local TIER_GAIN = { [0] = 8, [1] = 16, [2] = 32, [3] = 48, [4] = 128 }

state.lights = { 0, 0, 0, 0, 0, 0, 0 }
state.lights_known = false      -- any data at all (check or saved)

-- Mob light circles grey out the lights you've capped, using these totals.
local MOBLIGHT_INDEX = { pearl = 1, golden = 2, silvery = 3, ebon = 4, azure = 5, ruby = 6, amber = 7 }
moblights.set_light_source(function(key)
    local i = MOBLIGHT_INDEX[key]
    if not i or not state.lights_known then return nil end
    return state.lights[i]
end)
state.lights_approx = {}        -- [index] = true when estimated since last check
state.lights_checked = nil      -- os.time() of last exact check
state.lights_owner = nil        -- character name the values belong to
state.visitant_end = nil        -- os.time() when visitant status runs out
state.visitant_exact = false    -- true when read to the second (final countdown)

local function player_zone()
    local party = AshitaCore:GetMemoryManager():GetParty()
    if party == nil then return 0 end
    return tonumber(party:GetMemberZone(0)) or 0
end

local function player_name()
    local party = AshitaCore:GetMemoryManager():GetParty()
    if party == nil then return nil end
    local n = party:GetMemberName(0)
    if n == nil or n == '' then return nil end
    return n
end

local function in_abyssea()
    return ABYSSEA_ZONES[player_zone()] ~= nil
end

local function lights_file()
    return ('%s/lights_%s.lua'):format(addon.path, state.lights_owner or 'unknown')
end

local function write_lights()
    state.lights_save_due = nil
    state.lights_saved_at = os.clock()
    if not state.lights_owner then return end
    pcall(function()
        local f = io.open(lights_file(), 'w')
        if not f then return end
        local approx = {}
        for i = 1, 7 do approx[i] = state.lights_approx[i] and 'true' or 'false' end
        f:write(('return { values = { %s }, approx = { %s }, checked = %s, visitant_end = %s }\n'):format(
            table.concat(state.lights, ', '), table.concat(approx, ', '), tostring(state.lights_checked or 'nil'),
            tostring(state.visitant_end or 'nil')))
        f:close()
    end)
end

-- Light totals change on every kill: write them at most once every 2 seconds
-- (flush_lights runs each frame; unload writes anything still pending).
local function save_lights()
    state.lights_save_due = true
end
local function flush_lights(force)
    if state.lights_save_due and (force or os.clock() - (state.lights_saved_at or -10) >= 2.0) then
        write_lights()
    end
end

-- Small persistent settings. lights_auto: show the lights bar automatically
-- while you're in an Abyssea zone (hidden everywhere else).
state.lights_auto = true
state.lights_open = { true }   -- ImGui window open flag for the lights bar
state.lights_stacked = false   -- lights bar: one light per row instead of one long line
state.lights_hidden = {}       -- [light index] = true: not shown on the lights bar

local function settings_file()
    return ('%s/abyhub_settings.lua'):format(addon.path)
end

local function save_settings()
    pcall(function()
        local f = io.open(settings_file(), 'w')
        if not f then return end
        local sz = state.win_size
        local pins = {}
        for name in pairs(state.pinned) do pins[#pins + 1] = ('%q'):format(name) end
        table.sort(pins)
        local hidden = {}
        for i = 1, 7 do if state.lights_hidden[i] then hidden[#hidden + 1] = tostring(i) end end
        local spins = {}
        for key in pairs(state.stag_pins) do spins[#spins + 1] = ('%q'):format(key) end
        table.sort(spins)
        local ssec = {}
        for _, k in ipairs({ 'R', 'B', 'Y' }) do if state.stag_sections[k] then ssec[#ssec + 1] = ('%q'):format(k) end end
        local ssort = {}
        for _, k in ipairs({ 'R', 'B', 'Y' }) do
            local v = state.stag_sort[k]
            if v == 'weapon' or v == 'element' then ssort[#ssort + 1] = ('%s = %q'):format(k, v) end
        end
        local function b(v) return v and 'true' or 'false' end
        f:write(('return { lights_auto = %s, tab = %d%s, pins = { %s }, lights_stacked = %s, lights_hidden = { %s },'
            .. ' ui_scale = %.2f, lights_scale = %.2f, pins_scale = %.2f, pins_compact = %s, pins_hide_owned = %s,'
            .. ' pins_show_source = %s, pins_only_aby = %s, stag_pins = { %s }, stag_sections = { %s }, stag_scale = %.2f,'
            .. ' stag_only_aby = %s, stag_only_now = %s, stag_sort = { %s }%s }\n'):format(
            b(state.lights_auto), state.tab or 1,
            sz and (', win_w = %d, win_h = %d'):format(sz[1], sz[2]) or '', table.concat(pins, ', '),
            b(state.lights_stacked), table.concat(hidden, ', '),
            state.ui_scale or 1, state.lights_scale or 1, state.pins_scale or 1, b(state.pins_compact),
            b(state.pins_hide_owned), b(state.pins_show_source), b(state.pins_only_aby),
            table.concat(spins, ', '), table.concat(ssec, ', '), state.stag_scale or 1, b(state.stag_only_aby), b(state.stag_only_now),
            table.concat(ssort, ', '),
            type(state.stag_job) == 'string' and (', stag_job = %q'):format(state.stag_job) or ''))
        f:close()
    end)
end

local function load_settings()
    local ok, data = pcall(dofile, settings_file())
    if ok and type(data) == 'table' then
        if data.lights_auto ~= nil then state.lights_auto = data.lights_auto == true end
        if tonumber(data.tab) and data.tab >= 1 and data.tab <= 8 then state.tab = data.tab end
        if tonumber(data.win_w) and tonumber(data.win_h) then state.win_size = { data.win_w, data.win_h } end
        if type(data.pins) == 'table' then
            for _, name in ipairs(data.pins) do
                if type(name) == 'string' then state.pinned[name] = true end
            end
        end
        state.lights_stacked = data.lights_stacked == true
        if type(data.lights_hidden) == 'table' then
            for _, i in ipairs(data.lights_hidden) do
                if tonumber(i) and i >= 1 and i <= 7 then state.lights_hidden[i] = true end
            end
        end
        local function scale(v) v = tonumber(v); return v and math.max(0.75, math.min(1.5, v)) or 1 end
        state.ui_scale = scale(data.ui_scale)
        state.lights_scale = scale(data.lights_scale)
        state.pins_scale = scale(data.pins_scale)
        state.pins_compact = data.pins_compact == true
        state.pins_hide_owned = data.pins_hide_owned == true
        state.pins_show_source = data.pins_show_source == true
        state.pins_only_aby = data.pins_only_aby == true
        if type(data.stag_pins) == 'table' then
            for _, key in ipairs(data.stag_pins) do
                if type(key) == 'string' then state.stag_pins[key] = true end
            end
        end
        if type(data.stag_sections) == 'table' then
            for _, k in ipairs(data.stag_sections) do
                if k == 'R' or k == 'B' or k == 'Y' then state.stag_sections[k] = true end
            end
        end
        state.stag_scale = scale(data.stag_scale)
        state.stag_only_aby = data.stag_only_aby == true
        state.stag_only_now = data.stag_only_now == true
        if type(data.stag_job) == 'string' and data.stag_job:match('^%u+$') then state.stag_job = data.stag_job end
        if type(data.stag_sort) == 'table' then
            for _, k in ipairs({ 'R', 'B', 'Y' }) do
                local v = data.stag_sort[k]
                if v == 'weapon' or v == 'element' then state.stag_sort[k] = v end
            end
        end
        state.stag_rev = (state.stag_rev or 0) + 1   -- the stagger panel rebuilds
    end
end

local function load_lights()
    local name = player_name()
    if name == nil or name == state.lights_owner then return end
    flush_lights(true)   -- the last character's pending totals go to their own file
    state.lights_owner = name
    state.lights = { 0, 0, 0, 0, 0, 0, 0 }
    state.lights_approx = {}
    state.lights_checked = nil
    state.lights_known = false
    local ok, data = pcall(dofile, lights_file())
    if ok and type(data) == 'table' and type(data.values) == 'table' then
        for i = 1, 7 do
            state.lights[i] = tonumber(data.values[i]) or 0
            state.lights_approx[i] = data.approx and data.approx[i] == true or nil
        end
        state.lights_checked = tonumber(data.checked)
        state.visitant_end = tonumber(data.visitant_end)
        state.lights_known = true
    end
end

local function set_exact(index, value)
    state.lights[index] = math.max(0, math.min(LIGHTS[index].cap, value))
    state.lights_approx[index] = nil
end

local function add_estimated(index, tier)
    local def = LIGHTS[index]
    local gain = TIER_GAIN[tier] or 8
    local ambiguous = tier >= 3 or tier >= def.max_tier
    if index == 1 then -- pearl: 5 from normal mobs, 10 or 16 otherwise
        if tier == 0 then gain, ambiguous = 5, false else gain, ambiguous = 16, true end
    end
    state.lights[index] = math.min(def.cap, state.lights[index] + gain)
    if ambiguous then state.lights_approx[index] = true end
    state.lights_known = true
end

local function read_u16_packet(b, offset)
    local i = offset + 1
    return (b[i] or 0) + ((b[i + 1] or 0) * 0x100)
end

-- Message IDs differ between LSB versions. If the built-in BODY_EMITS id does
-- not match, the chat text fallback below still counts the gain and teaches us
-- the server's real id for this zone, so later gains are read from the packet.
local learned_ids = {}          -- [zone] = { m1, m2, emits }
local last_unmatched_02a = nil  -- { mes, tier, t }
local last_packet_gain = nil    -- { index, t }

local function zone_light_ids(z)
    local base = ABYSSEA_ZONES[z]
    if not base then return nil end
    local l = learned_ids[z]
    if not l then return base end
    return { l[1] or base[1], l[2] or base[2], l[3] or base[3] }
end

local function capture_lights_packet(e)
    if e.id ~= 0x027 and e.id ~= 0x02A then return end
    local ids = zone_light_ids(player_zone())
    if not ids then return end

    local b = e.data:bytes()
    if not b then return end

    if e.id == 0x027 then
        -- GP_SERV_COMMAND_TALKNUMWORK2: MesNum @0x0A, Num1[4] @0x10
        local mes = bit.band(read_u16_packet(b, 0x0A), 0x7FFF)
        local n = {
            read_u32_packet(b, 0x10), read_u32_packet(b, 0x14),
            read_u32_packet(b, 0x18), read_u32_packet(b, 0x1C),
        }
        if mes == ids[1] then
            set_exact(1, n[1]); set_exact(4, n[2]); set_exact(2, n[3]); set_exact(3, n[4])
        elseif mes == ids[2] then
            set_exact(5, n[1]); set_exact(6, n[2]); set_exact(7, n[3])
        else
            return
        end
        state.lights_known = true
        state.lights_checked = os.time()
        save_lights()
    else
        -- GP_SERV_COMMAND_TALKNUMWORK: num[4] @0x08, MesNum @0x1A
        local mes = bit.band(read_u16_packet(b, 0x1A), 0x7FFF)
        local tier = read_u32_packet(b, 0x08)
        local offset = mes - ids[3]
        if offset >= 0 and offset <= 6 and tier <= 4 then
            add_estimated(offset + 1, tier)
            last_packet_gain = { index = offset + 1, t = os.clock() }
            save_lights()
        else
            last_unmatched_02a = { mes = mes, tier = tier, t = os.clock() }
        end
    end
end

-- Fallback: read the light totals from the chat text if the IDs ever shift.
local TEXT_LIGHTS = {
    { 'pearlescent', 1 }, { 'ebon', 4 }, { 'golden', 2 }, { 'silvery', 3 },
    { 'azure', 5 }, { 'ruby', 6 }, { 'amber', 7 },
}

-- "<name>'s body emits a faint pearlescent light!"
local TIER_WORDS = { faint = 0, mild = 1, strong = 2 }
local LIGHT_WORD_INDEX = {}
for _, t in ipairs(TEXT_LIGHTS) do LIGHT_WORD_INDEX[t[1]] = t[2] end

local function capture_light_gain_text(lower)
    local who, tierw, colour = lower:match("([%a]+)'s body emits an? (%a+) (%a+) light")
    if not who then return false end
    local index = LIGHT_WORD_INDEX[colour]
    if not index then return false end
    local me = player_name()
    if me and who ~= me:lower() then return true end -- someone else's light

    local now = os.clock()
    -- Already counted from the packet a moment ago?
    if last_packet_gain and last_packet_gain.index == index and now - last_packet_gain.t < 1.0 then
        return true
    end
    local tier = TIER_WORDS[tierw] or math.min(4, LIGHTS[index].max_tier)
    -- Learn the server's real BODY_EMITS id from the packet that carried this text.
    if last_unmatched_02a and now - last_unmatched_02a.t < 1.0 then
        local z = player_zone()
        learned_ids[z] = learned_ids[z] or {}
        learned_ids[z][3] = last_unmatched_02a.mes - (index - 1)
        if last_unmatched_02a.tier <= 4 then tier = last_unmatched_02a.tier end
        last_unmatched_02a = nil
    end
    add_estimated(index, tier)
    save_lights()
    return true
end

-- Visitant time. LSB hides the buff timer, so the client only learns it from chat:
--   /heal                 "Your visitant status will wear off in 27 minutes."   (whole minutes)
--   warnings              "... wear off in 5 minutes / 30 seconds ..."
--   Sturdy Pyxis etc.     "... extended by 10 minutes."
local function capture_visitant_text(lower)
    if not lower:find('visitant', 1, true) and not lower:find('extended by', 1, true) then return false end
    local now = os.time()
    local n, unit = lower:match('wear off in (%d+) (%a+)')
    if n then
        n = tonumber(n)
        if unit:sub(1, 3) == 'min' then
            -- /heal reports whole minutes (rounded down). Countdown warnings fire right
            -- at 5/4/3/2/1 minutes, so only pad the bigger numbers.
            state.visitant_end = now + n * 60 + (n > 5 and 30 or 0)
            state.visitant_exact = false
        else
            state.visitant_end = now + n
            state.visitant_exact = true
        end
        save_lights()
        return true
    end
    local add, aunit = lower:match('extended by (%d+) (%a+)')
    if add and state.visitant_end then
        add = tonumber(add) * ((aunit:sub(1, 3) == 'min') and 60 or 1)
        state.visitant_end = math.max(state.visitant_end, now) + add
        save_lights()
        return true
    end
    if lower:find('visitant status', 1, true) and (lower:find('wore off', 1, true) or lower:find('worn off', 1, true)) then
        state.visitant_end = now
        state.visitant_exact = true
        save_lights()
        return true
    end
    return false
end

local function capture_lights_text(e)
    local msg = e.message
    if type(msg) ~= 'string' or not in_abyssea() then return end
    local lower = msg:lower()
    if capture_visitant_text(lower) then return end
    if lower:find('body emits', 1, true) then
        capture_light_gain_text(lower)
        return
    end
    local found = 0
    for _, t in ipairs(TEXT_LIGHTS) do
        local v = lower:match(t[1] .. '%s*:%s*(%d+)')
        if v then found = found + 1 end
    end
    if found < 2 then return end
    for _, t in ipairs(TEXT_LIGHTS) do
        local v = lower:match(t[1] .. '%s*:%s*(%d+)')
        if v then set_exact(t[2], tonumber(v)) end
    end
    state.lights_known = true
    state.lights_checked = os.time()
    save_lights()
end

--------------------------------------------------------------------------------
-- Atma / abyssite ownership
--------------------------------------------------------------------------------

local function count_atma()
    local owned = 0
    for _, a in ipairs(ATMA) do
        if has_key_item(a[1]) then owned = owned + 1 end
    end
    return owned, #ATMA
end

local function count_abyssites()
    local owned, total = 0, 0
    for _, g in ipairs(ABYSSITES) do
        for _, gem in ipairs(g[2]) do
            total = total + 1
            if has_key_item(gem[1]) then owned = owned + 1 end
        end
    end
    return owned, total
end

--------------------------------------------------------------------------------
-- Stagger alerts
--
-- LSB's mobutils::WeaknessTrigger sends a 0x028 action packet where the mob is
-- both actor and target, category 11 (MobSkillFinish), with a trigger animation:
--   1806 = red, 1807 = yellow, 1808 = blue, 1946 = white
-- The server also gives the mob 30s of Terror when a stagger lands.
--------------------------------------------------------------------------------

local STAGGER_TYPES = {
    [1806] = { key = 'red',    label = 'RED STAGGER!!',    desc = 'Frozen in its tracks',          color = { 1.00, 0.30, 0.26, 1 } },
    [1807] = { key = 'yellow', label = 'YELLOW STAGGER!!', desc = 'Unable to cast magic',          color = { 1.00, 0.84, 0.22, 1 } },
    [1808] = { key = 'blue',   label = 'BLUE STAGGER!!',   desc = 'Unable to use special attacks', color = { 0.36, 0.64, 1.00, 1 } },
    [1946] = { key = 'white',  label = 'WHITE STAGGER!!',  desc = 'Weakness triggered',            color = { 0.92, 0.94, 1.00, 1 } },
}
local STAGGER_BY_KEY = {}
for anim, def in pairs(STAGGER_TYPES) do STAGGER_BY_KEY[def.key] = anim end

local ALERT_POPUP_TIME = 5.0   -- seconds the big popup stays up
local ALERT_TERROR_TIME = 30.0 -- server applies 30s Terror on stagger

state.alerts = {}               -- { def, mob_id, mob_name, t0 }
state.alert_mode = 'target'     -- 'target' | 'any' | 'off'
state.staggered = {}            -- [mob server id] = { red = os.clock(), yellow = ..., blue = ..., white = ... }
state.target_id = 0
state.last_target_id = 0

-- Little-endian bit reader for action packets (bit 0 = LSB of byte 0).
local function read_bits(b, bit_offset, count)
    local value = 0
    for i = 0, count - 1 do
        local pos = bit_offset + i
        local byte = b[math.floor(pos / 8) + 1] or 0
        if bit.band(bit.rshift(byte, pos % 8), 1) == 1 then
            value = value + 2 ^ i
        end
    end
    return value
end

local function entity_name_by_id(server_id)
    local ok, name = pcall(function()
        local em = AshitaCore:GetMemoryManager():GetEntity()
        local index = bit.band(server_id, 0xFFF)
        if (tonumber(em:GetServerId(index)) or 0) == server_id then
            return em:GetName(index)
        end
        for i = 0, 2303 do
            if (tonumber(em:GetServerId(i)) or 0) == server_id then return em:GetName(i) end
        end
        return nil
    end)
    if ok and name and name ~= '' then return name end
    return 'Target'
end

local function push_alert(def, mob_id, mob_name)
    -- Replace an older alert of the same colour on the same mob.
    for i = #state.alerts, 1, -1 do
        local a = state.alerts[i]
        if a.def == def and a.mob_id == mob_id then table.remove(state.alerts, i) end
    end
    table.insert(state.alerts, 1, { def = def, mob_id = mob_id, mob_name = mob_name, t0 = os.clock() })
    while #state.alerts > 4 do table.remove(state.alerts) end
end

local function capture_stagger_packet(e)
    if e.id == 0x00A then state.staggered = {} return end   -- zoned: forget the old mobs
    if e.id ~= 0x028 then return end
    if not in_abyssea() then return end   -- staggers only happen in Abyssea
    -- Read the target count (bits 72-77) and category (bits 82-85) straight from the
    -- packet first: only category 11 (mob skill finish) can be a stagger, so every
    -- other action (melee, spells, most AoE) is skipped without unpacking it.
    local d = e.data
    if type(d) == 'string' then
        if #d < 26 then return end
        local b10, b11 = d:byte(10, 11)
        if bit.band(bit.rshift(b11, 2), 0x0F) ~= 11 or bit.band(b10, 0x3F) < 1 then return end
    end
    local b = e.data:bytes()
    if not b then return end

    local actor = read_bits(b, 40, 32)
    local targets = read_bits(b, 72, 6)
    local category = read_bits(b, 82, 4)
    if category ~= 11 or targets < 1 then return end
    if read_bits(b, 150, 32) ~= actor then return end

    local def = STAGGER_TYPES[read_bits(b, 191, 12)]
    if not def then return end

    -- remembered per mob for the stagger pop-outs ("STAGGERED" in their header),
    -- whatever the popup setting
    local rec = state.staggered[actor]
    if not rec then rec = {}; state.staggered[actor] = rec end
    rec[def.key] = os.clock()

    if state.alert_mode == 'off' then return end
    if state.alert_mode == 'target' and actor ~= state.target_id and actor ~= state.last_target_id then
        return
    end

    push_alert(def, actor, entity_name_by_id(actor))
end

local function update_target_id()
    local ok, sid = pcall(function()
        local mm = AshitaCore:GetMemoryManager()
        local index = mm:GetTarget():GetTargetIndex(0)
        if not index or index == 0 then return 0 end
        return tonumber(mm:GetEntity():GetServerId(index)) or 0
    end)
    sid = ok and sid or 0
    if sid ~= 0 then state.last_target_id = sid end
    state.target_id = sid
end

ashita.events.register('packet_in', 'abyhub_packet_cb', function(e)
    capture_ki_packet(e)
    capture_lights_packet(e)
    capture_stagger_packet(e)
end)

ashita.events.register('text_in', 'abyhub_text_cb', function(e)
    capture_lights_text(e)
end)

-- Commands: /aby [...] and /abylights [...]
local HELP = {
    '/aby                         show / hide the window',
    '/aby ki | stagger | atma | empyrean | lights | tree | watch    open a tab',
    '/aby watch on | off | toggle mob watch pop-out (target casting / readying)',
    '/aby armor | nms | weapons [completed]    Empyrean views',
    '/aby job <JOB|auto>          Empyrean: show a job (auto = main job)',
    '/aby refresh                 Empyrean: rescan bags now',
    '/aby compact                 compact view (staggers / armour)',
    '/aby all                     staggers: show every blue window',
    '/aby alerts [target|any|off] stagger popups',
    '/aby test [red|yellow|blue|white]   test a stagger popup',
    '/aby reset                   re-centre the window',
    '/aby debug                   print window / scroll sizes (for bug reports)',
    '/abylights                   lights bar on / off (shows by itself in Abyssea)',
    '/abylights print             lights to chat',
    '/abylights stack             lights bar: stacked / one line (also on the LIGHTS tab)',
    '/abylights hide|show <light> stop / start tracking a light on the bar',
}
for _, l in ipairs(moblights.HELP) do HELP[#HELP + 1] = l end

local function msg(s) print(chat.header(addon.name):append(chat.message(s))) end

ashita.events.register('command', 'abyhub_command_cb', function(e)
    local args = e.command:args()
    if #args == 0 then return end
    local root = args[1]:lower()
    if root ~= '/aby' and root ~= '/abylights' then return end
    e.blocked = true

    local sub = (args[2] or ''):lower()

    -- /abylights [print]
    if root == '/abylights' then
        if sub == 'print' then
            local parts = {}
            for _, i in ipairs(LIGHT_DISPLAY_ORDER) do
                parts[#parts + 1] = ('%s %s%d'):format(LIGHTS[i].name, state.lights_approx[i] and '~' or '', state.lights[i])
            end
            msg(table.concat(parts, ' | '))
        elseif sub == 'debug' then
            local z = player_zone()
            local ids = zone_light_ids(z)
            msg(('Zone %d  light msg ids: %s  learned: %s  last unmatched 0x02A: %s'):format(
                z, ids and table.concat(ids, '/') or 'not Abyssea',
                learned_ids[z] and tostring(learned_ids[z][3]) or 'no',
                last_unmatched_02a and ('%d (tier %d, %.0fs ago)'):format(last_unmatched_02a.mes, last_unmatched_02a.tier, os.clock() - last_unmatched_02a.t) or 'none'))
        elseif sub == 'stack' then
            state.lights_stacked = not state.lights_stacked
            save_settings()
            msg(state.lights_stacked and 'Lights bar: stacked (one per row).' or 'Lights bar: one line.')
        elseif sub == 'hide' or sub == 'show' then
            local want = (args[3] or ''):lower()
            local found = nil
            for i, def in ipairs(LIGHTS) do
                if want ~= '' and (def.name:lower():sub(1, #want) == want or def.key == want) then found = i break end
            end
            if found then
                state.lights_hidden[found] = (sub == 'hide') or nil
                save_settings()
                msg(('%s light %s.'):format(LIGHTS[found].name, sub == 'hide' and 'hidden' or 'shown'))
            else
                msg('Usage: /abylights hide|show <pearl|ebon|golden|silvery|azure|ruby|amber>')
            end
        else
            state.lights_auto = not state.lights_auto
            save_settings()
            msg(state.lights_auto and 'Lights bar on: shows automatically in Abyssea.' or 'Lights bar off.')
        end
        return
    end

    local function open(tab)
        state.tab = tab
        state.visible[1] = true
        save_settings()
    end

    -- Empyrean views / options (handled by abyempy.lua)
    local rest = {}
    for i = 2, #args do rest[#rest + 1] = args[i] end

    if sub == '' then
        state.visible[1] = not state.visible[1]
    elseif sub == 'show' then
        state.visible[1] = true
    elseif sub == 'hide' then
        state.visible[1] = false
    elseif sub == 'debug' then
        win_debug_request = true
    elseif sub == 'reset' then
        win_reset_request = true
        state.visible[1] = true
    elseif sub == 'ki' or sub == 'keyitems' then
        open(1)
    elseif sub == 'stagger' or sub == 'staggers' then
        open(2)
    elseif sub == 'atma' or sub == 'abyssites' then
        open(3)
    elseif sub == 'lights' then
        open(5)
    elseif sub == 'tree' or sub == 'nmtree' then
        open(7)
    elseif sub == 'watch' or sub == 'mobwatch' or sub == 'mw' then
        local mw_args = {}
        for i = 3, #args do mw_args[#mw_args + 1] = args[i] end
        if state.mobwatch.command(mw_args) then open(8) end
    elseif sub == 'empyrean' or sub == 'empy' then
        open(4)
    elseif sub == 'armor' or sub == 'sets' or sub == 'armour' or sub == 'nms' or sub == 'weapons' or sub == 'job' or sub == 'refresh' then
        if empy.command(rest) then open(4) end
    elseif sub == 'ml' or sub == 'moblights' then
        local ml_args = {}
        for i = 3, #args do ml_args[#ml_args + 1] = args[i] end
        local s2 = (ml_args[1] or ''):lower()
        if s2 == '' or s2 == 'config' or s2 == 'ui' then
            open(6)
        else
            moblights.command(ml_args)
        end
    elseif sub == 'compact' then
        if state.tab == 4 then
            empy.command({ 'compact' })
        else
            state.compact[1] = not state.compact[1]
        end
        state.visible[1] = true
    elseif sub == 'all' then
        state.show_all[1] = not state.show_all[1]
        open(2)
    elseif sub == 'alerts' then
        local want = (args[3] or ''):lower()
        if want == 'target' or want == 'any' or want == 'off' then
            state.alert_mode = want
        else
            local nxt = { target = 'any', any = 'off', off = 'target' }
            state.alert_mode = nxt[state.alert_mode] or 'target'
        end
        msg('Stagger popups: ' .. state.alert_mode)
    elseif sub == 'test' then
        local key = (args[3] or 'red'):lower()
        local anim = STAGGER_BY_KEY[key] or STAGGER_BY_KEY.red
        push_alert(STAGGER_TYPES[anim], 0, state.target ~= 'No target' and state.target or 'Test Fiend')
        -- also mark the current target, so the pop-outs show STAGGERED
        local tid = state.target_id ~= 0 and state.target_id or state.last_target_id
        if tid and tid ~= 0 then
            state.staggered[tid] = state.staggered[tid] or {}
            state.staggered[tid][STAGGER_TYPES[anim].key] = os.clock()
        end
    else
        msg('Commands:')
        for _, l in ipairs(HELP) do msg('  ' .. l) end
    end
end)


--------------------------------------------------------------------------------
-- UI
--------------------------------------------------------------------------------

local HUD, ui, CORNERS_ALL = T.HUD, T.ui, T.CORNERS_ALL

local ELEMENT_COLOR = {
    Fire = { 1.00, 0.42, 0.24, 1 }, Ice = { 0.58, 0.84, 1.00, 1 }, Wind = { 0.40, 0.94, 0.62, 1 },
    Earth = { 0.86, 0.72, 0.34, 1 }, Lightning = { 0.80, 0.58, 1.00, 1 }, Water = { 0.36, 0.58, 1.00, 1 },
    Light = { 1.00, 0.95, 0.76, 1 }, Dark = { 0.66, 0.44, 0.80, 1 },
}
local ELEMENT_LABEL = {
    Fire = 'FIRE', Ice = 'ICE', Wind = 'WIND', Earth = 'EARTH', Lightning = 'THUNDER',
    Water = 'WATER', Light = 'LIGHT', Dark = 'DARK',
}
local DAY_ELEMENT = {
    Firesday = 'Fire', Earthsday = 'Earth', Watersday = 'Water', Windsday = 'Wind',
    Iceday = 'Ice', Lightningday = 'Lightning', Lightsday = 'Light', Darksday = 'Dark',
}

local rgba, col, pulse, line_h, text_w, DL = T.rgba, T.col, T.pulse, T.line_h, T.text_w, T.DL
local text, rtext, fit, dot, diamond = T.text, T.rtext, T.fit, T.dot, T.diamond
local frame, pill_w, pill, bar, card_bg, card_title = T.frame, T.pill_w, T.pill, T.bar, T.card_bg, T.card_title
local hit, advance, avail_w = T.hit, T.advance, T.avail_w
local seg_tabs, seg_width, toggle_chip, panel, band = T.seg_tabs, T.seg_width, T.toggle_chip, T.panel, T.band

local function fmt_earth(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    if seconds >= 3600 then
        return ('%dh %02dm'):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60)
    end
    return ('%dm %02ds'):format(math.floor(seconds / 60), seconds % 60)
end

--------------------------------------------------------------------------------
-- Header + tabs
--------------------------------------------------------------------------------

-- Width the content needs: one-row header, three key item columns, readable lists.
-- Width of one key item zone card, and of three side by side.
local function ki_card_w()
    local longest = 0
    for _, area in ipairs(AREAS) do
        for _, ki in ipairs(area.kis) do longest = math.max(longest, text_w(ki[2])) end
    end
    return longest + 44
end
local function ki_three_col_w() return 3 * ki_card_w() + 20 end

-- The narrowest the window can go, per tab: KEY ITEMS stacks its zones when narrow,
-- so it only needs one card's width; EMPYREAN keeps its own minimum.
local function content_width()
    local u = text_w('0')
    local tab = state.tab or 1
    if (state.search[1] or ''):find('%S') then return 64 * u end
    if tab == 1 then return math.max(ki_card_w() + 20, 46 * u) end
    if tab == 4 then return math.max(empy.min_width(), 46 * u) end
    if tab == 5 or tab == 6 or tab == 7 or tab == 8 then return 52 * u end
    return 64 * u
end

local JOB_ABBR = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
    'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' }

-- "RDM75/BLM37" for the logged-in character (nil if not available).
local function job_string()
    local ok, r = pcall(function()
        local p = AshitaCore:GetMemoryManager():GetPlayer()
        local mj, ml = tonumber(p:GetMainJob()) or 0, tonumber(p:GetMainJobLevel()) or 0
        local sj, sl = tonumber(p:GetSubJob()) or 0, tonumber(p:GetSubJobLevel()) or 0
        if not JOB_ABBR[mj] then return nil end
        local out = ('%s%d'):format(JOB_ABBR[mj], ml)
        if JOB_ABBR[sj] and sl > 0 then out = out .. ('/%s%d'):format(JOB_ABBR[sj], sl) end
        return out
    end)
    return ok and r or nil
end

-- Current zone name (from the game's resources), or nil.
local function zone_label()
    local z = player_zone()
    if not z or z == 0 then return nil end
    local ok, name = pcall(function()
        return AshitaCore:GetResourceManager():GetString('zones.names', z)
    end)
    if ok and type(name) == 'string' and name ~= '' then return name end
    return nil
end

-- Search box in the header: magnifier, placeholder, and an x to clear it.
local function search_box(x, y, w)
    local lh = line_h()
    local h = lh + 10
    local cx, cy = imgui.GetCursorScreenPos()
    imgui.SetCursorScreenPos({ x, y })
    imgui.PushStyleColor(ImGuiCol_FrameBg, HUD.inset)
    imgui.PushStyleColor(ImGuiCol_FrameBgHovered, HUD.inset)   -- same fill as the clear-button strip;
    imgui.PushStyleColor(ImGuiCol_FrameBgActive, HUD.inset)    -- focus shows on the border instead
    imgui.PushStyleVar(ImGuiStyleVar_FramePadding, { 28, 5 })
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, 6)
    imgui.PushItemWidth(w - 24)
    imgui.InputText('##aby_search', state.search, 64)
    local active = imgui.IsItemActive()
    imgui.PopItemWidth()
    imgui.PopStyleVar(2)
    imgui.PopStyleColor(3)
    imgui.SetCursorScreenPos({ cx, cy })
    local dl = DL()
    local q = state.search[1] or ''
    -- the input is a little narrower than the box, leaving room for the clear button
    dl:AddRectFilled({ x + w - 26, y }, { x + w, y + h }, col(HUD.inset), 6)
    dl:AddRect({ x + 0.5, y + 0.5 }, { x + w - 0.5, y + h - 0.5 }, col(HUD.edge, active and 0.8 or 0.25), 6, CORNERS_ALL, 1)
    if active then T.chamfer_line(x - 1, y - 1, w + 2, h + 2, 7, col(HUD.edge, 0.12), 3) end
    local my = y + h * 0.5
    local mc = (active or q ~= '') and HUD.accent or HUD.muted
    dl:AddCircle({ x + 13, my - 1 }, 4.5, col(mc), 12, 1.4)
    dl:AddLine({ x + 16, my + 2 }, { x + 19.5, my + 5.5 }, col(mc), 1.6)
    if q == '' and not active then text(x + 28, y + 5, HUD.faint, 'Search everything...') end
    if q ~= '' then
        local bx = x + w - 22
        local clicked, hov = hit('##aby_search_clear', bx, y + 3, 18, h - 6)
        local c = hov and HUD.text or HUD.muted
        dl:AddLine({ bx + 5, my - 4 }, { bx + 13, my + 4 }, col(c), 1.5)
        dl:AddLine({ bx + 13, my - 4 }, { bx + 5, my + 4 }, col(c), 1.5)
        if clicked then state.search[1] = '' end
    end
end

-- The value in the middle of a stepper: click it to type a number instead.
-- Returns the typed number once (Enter or click away), else nil; and whether it is being typed in.
local typed_entry
do
local num_edit = { id = nil, buf = { '' }, frames = 0 }
function typed_entry(id, x, y, w, h, raw)
    if num_edit.id ~= id then
        local clicked, hov = hit(id .. '_type', x, y, w, h)
        if hov then
            imgui.SetTooltip('Click to type a value')
            pcall(imgui.SetMouseCursor, ImGuiMouseCursor_TextInput)
        end
        if clicked then num_edit.id, num_edit.buf[1], num_edit.frames = id, raw, 0 end
        return nil, false
    end
    local lh = line_h()
    local cx, cy = imgui.GetCursorScreenPos()
    imgui.SetCursorScreenPos({ x, y + (h - lh - 4) * 0.5 })
    imgui.PushStyleColor(ImGuiCol_FrameBg, HUD.inset)
    imgui.PushStyleColor(ImGuiCol_FrameBgHovered, HUD.inset)
    imgui.PushStyleColor(ImGuiCol_FrameBgActive, HUD.inset)
    imgui.PushStyleVar(ImGuiStyleVar_FramePadding, { 4, 2 })
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, 4)
    imgui.PushItemWidth(w)
    if num_edit.frames == 0 then pcall(imgui.SetKeyboardFocusHere) end
    local flags = bit.bor(ImGuiInputTextFlags_EnterReturnsTrue or 0, ImGuiInputTextFlags_AutoSelectAll or 0,
        ImGuiInputTextFlags_CharsDecimal or 0)
    local entered = imgui.InputText(id .. '_input', num_edit.buf, 16, flags)
    local active = imgui.IsItemActive()
    imgui.PopItemWidth()
    imgui.PopStyleVar(2)
    imgui.PopStyleColor(3)
    imgui.SetCursorScreenPos({ cx, cy })
    num_edit.frames = num_edit.frames + 1
    if entered or (not active and num_edit.frames > 3) then
        num_edit.id = nil
        local v = tonumber(((num_edit.buf[1] or ''):gsub('[^%d%.%-]', '')))
        return v, false
    end
    return nil, true
end
end

-- Vanacore's < 100% > scale stepper: 75% to 150% in steps of 5%.
-- Returns the new value when an arrow was clicked (else nil), and its width.
local SCALE_MIN, SCALE_MAX = 0.75, 1.5
local function scale_stepper_w()
    local h = line_h() + 10
    return h * 2 + text_w('150%') + 10
end
local function scale_stepper(id, x, y, value)
    local dl = DL()
    local lh = line_h()
    local h = lh + 10
    local aw = h
    local w = scale_stepper_w()
    value = value or 1
    dl:AddRect({ x + 0.5, y + 0.5 }, { x + w - 0.5, y + h - 0.5 }, col(HUD.faint, 0.6), 6, CORNERS_ALL, 1)
    local new = nil
    for k, dir in ipairs({ -1, 1 }) do
        local bx = (dir < 0) and x or (x + w - aw)
        local clicked, hov = hit(id .. k, bx, y, aw, h)
        if hov then
            dl:AddRectFilled({ bx + 2, y + 2 }, { bx + aw - 2, y + h - 2 }, col(HUD.sel_fill, 0.8), 4)
            imgui.SetTooltip(dir < 0 and 'Smaller' or 'Bigger')
        end
        local mx, my, e = bx + aw * 0.5, y + h * 0.5, lh * 0.25
        local c = col(hov and HUD.text or HUD.muted)
        dl:AddLine({ mx - dir * e * 0.5, my - e }, { mx + dir * e * 0.5, my }, c, 1.5)
        dl:AddLine({ mx + dir * e * 0.5, my }, { mx - dir * e * 0.5, my + e }, c, 1.5)
        if clicked then new = value + dir * 0.05 end
    end
    local pct = math.floor(value * 100 + 0.5)
    local typed, editing = typed_entry(id, x + aw, y, w - aw * 2, h, tostring(pct))
    if not editing then
        local txt = ('%d%%'):format(pct)
        text(x + (w - text_w(txt)) * 0.5, y + (h - lh) * 0.5, HUD.text, txt)
    end
    if new then
        new = math.max(SCALE_MIN, math.min(SCALE_MAX, math.floor(new * 20 + 0.5) / 20))
    elseif typed then
        new = math.max(SCALE_MIN, math.min(SCALE_MAX, math.floor(typed + 0.5) / 100))
    end
    if new and math.abs(new - value) < 1e-6 then new = nil end
    return new, w
end

local function render_header()
    local lh = line_h()
    ki_follow_zone()
    local ki_owned, ki_total = count_owned(ki_view.exp)
    local have = has_required_page()
    local tabs = {
        { 1, 'KEY ITEMS', have and ('%d/%d'):format(ki_owned, ki_total) or nil },
        { 2, 'STAGGERS', state.vana_ok and blue_window():upper() or nil },
        { 3, 'ATMA', have and ('%d/%d'):format(count_atma()) or nil },
        { 4, 'EMPYREAN', nil },
        { 5, 'LIGHTS', nil },
        { 6, 'MOB LIGHTS', nil },
        { 7, 'NM TREE', nil },
        { 8, 'MOB WATCH', (state.mobwatch and state.mobwatch.s.on) and 'ON' or nil },
    }
    band('aby_hdr', function(x, y, w)
        -- row 1: two-tone title, Vana'diel clock and close on the right
        local row_h = math.floor(lh * 1.5 + 6)
        T.title_text(x, y, row_h, 'ABYSSEA TOOLKIT', HUD.text)
        local title_w = T.title_w('ABYSSEA TOOLKIT')
        local bs = lh + 6
        local bx = x + w - bs
        if T.close_button(bx, y + (row_h - bs) * 0.5, bs) then state.visible[1] = false end
        local right = bx - 10
        local clock_w = 0
        if state.vana_ok then
            local day = current_day()
            local dc = ELEMENT_COLOR[DAY_ELEMENT[day] or ''] or HUD.text
            local clock = ('%02d:%02d'):format(state.vana_hour, state.vana_minute)
            clock_w = T.dot_pill_w(clock, day)
            right = right - clock_w
            T.dot_pill(nil, right, y + (row_h - (lh + 8)) * 0.5, clock, dc, day, dc, true)
        end
        -- search box between the title and the clock
        local sx = x + title_w + 16
        local sw = math.min(420, right - 14 - sx)
        if sw >= 150 then search_box(sx, y + (row_h - (lh + 10)) * 0.5, sw) end

        -- row 2: whose data this is (name bright, so mains and alts are easy to tell
        -- apart), then jobs and zone in the muted info colour
        local iy = y + row_h + 2
        local who = player_name()
        local info_w = 0
        if who then
            text(x, iy, HUD.text, who)
            local ix = x + text_w(who)
            local rest = {}
            local jobs = job_string()
            if jobs and jobs ~= '' then rest[#rest + 1] = jobs end
            local zn = zone_label()
            if zn then rest[#rest + 1] = zn end
            if #rest > 0 then
                local s = '  \194\183  ' .. table.concat(rest, '  \194\183  ')
                text(ix, iy, HUD.muted, s)
                ix = ix + text_w(s)
            end
            info_w = ix - x
        else
            text(x, iy, HUD.muted, 'Not logged in')
        end

        -- row 3: tabs as a segmented control
        local ty = iy + lh + 10
        local tabs_w = seg_width(tabs, false)
        local ssw = scale_stepper_w()
        local picked, th
        if tabs_w + 16 + ssw <= w then
            picked, _, th = seg_tabs('aby_tab', tabs, state.tab, x, ty, HUD.accent, false)
        else
            -- narrow window: the tabs wrap onto two rows, the scale box at the end of the second
            local half = math.ceil(#tabs / 2)
            local ta, tb = {}, {}
            for i, tab in ipairs(tabs) do if i <= half then ta[#ta + 1] = tab else tb[#tb + 1] = tab end end
            local pa, _, tha = seg_tabs('aby_tab_a', ta, state.tab, x, ty, HUD.accent, false)
            ty = ty + tha + 6
            local pb
            pb, _, th = seg_tabs('aby_tab_b', tb, state.tab, x, ty, HUD.accent, false)
            picked = pa or pb
            tabs_w = math.max(seg_width(ta, false), seg_width(tb, false))
        end
        if picked and picked ~= state.tab then state.tab = picked; save_settings() end
        -- window scale, at the right end of the (last) tab row
        local new = scale_stepper('##aby_scale', x + w - ssw, ty + (th - (lh + 10)) * 0.5, state.ui_scale)
        if new then
            state.rescale = new / (state.ui_scale or 1)   -- the window grows / shrinks with it
            state.ui_scale = new
            save_settings()
        end
        ui.header_need = math.max(title_w + 20 + 230 + (state.vana_ok and (T.dot_pill_w('00:00', 'Lightningday') + 10) or 0) + bs,
            info_w, tabs_w + 16 + ssw) + 12
        return ty + th - y + 4
    end, { line = true })
end


--------------------------------------------------------------------------------
-- Key items tab
--------------------------------------------------------------------------------

local function boss_owned(boss)
    local owned = 0
    for _, id in ipairs(boss.kis) do
        if has_key_item(id) then owned = owned + 1 end
    end
    return owned
end

local function draw_check(cx, cy, r, owned)
    local dl = DL()
    if owned then
        dl:AddCircleFilled({ cx, cy }, r, col(HUD.owned, 0.95), 16)
        dl:AddLine({ cx - r * 0.45, cy + r * 0.02 }, { cx - r * 0.1, cy + r * 0.38 }, col(HUD.window_bg), 1.6)
        dl:AddLine({ cx - r * 0.1, cy + r * 0.38 }, { cx + r * 0.5, cy - r * 0.35 }, col(HUD.window_bg), 1.6)
    else
        dl:AddCircle({ cx, cy }, r - 0.5, col(HUD.faint), 16, 1.2)
    end
end

-- Small checkbox: "show this boss's key items on screen". s = box size. Returns clicked.
local function pin_box(id, x, y, s, on, tip_on, tip_off)
    local dl = DL()
    local clicked, hov = hit(id, x - 2, y - 2, s + 4, s + 4)
    if on then
        dl:AddRectFilled({ x, y }, { x + s, y + s }, col(HUD.accent, hov and 1.0 or 0.9), 3)
        dl:AddLine({ x + s * 0.22, y + s * 0.52 }, { x + s * 0.42, y + s * 0.74 }, col(HUD.window_bg), 1.8)
        dl:AddLine({ x + s * 0.42, y + s * 0.74 }, { x + s * 0.80, y + s * 0.28 }, col(HUD.window_bg), 1.8)
    else
        dl:AddRect({ x, y }, { x + s, y + s }, col(hov and HUD.accent or HUD.faint), 3, CORNERS_ALL, 1.2)
    end
    if hov then
        local tip = on and (tip_on or 'Showing on screen - click to hide') or (tip_off or 'Show these key items on screen')
        if tip ~= '' then imgui.SetTooltip(tip) end
    end
    return clicked
end

local function toggle_pin(boss)
    state.pinned[boss.name] = (not state.pinned[boss.name]) or nil
    state.pins_dirty = true
    save_settings()
end

-- Draws one zone card at (x, y) with width w and fixed height h. Returns content height.
local function draw_zone_card(area, x, y, w, h)
    local dl = DL()
    local lh = line_h()
    local owned = count_area_owned(area)
    local done = owned == #area.kis
    card_bg(x, y, w, h, done and HUD.owned or nil)
    local clipped = T.push_clip(x, y, x + w, y + h)

    local px, py, pw = x + 10, y + 9, w - 20
    local count = ('%d/%d'):format(owned, #area.kis)
    text(px, py, HUD.accent2, area.name)
    text(px + pw - text_w(count), py, done and HUD.owned or HUD.muted, count)
    py = py + lh + 6
    bar(px, py, pw, 4, owned / math.max(1, #area.kis), done and HUD.owned or HUD.accent)
    py = py + 4 + 9

    for _, boss in ipairs(BOSSES) do
        if boss.area == area.name then
            local bo = boss_owned(boss)
            local ready = bo == #boss.kis
            local block_h = (lh + 6) + #boss.kis * (lh + 2)
            if ready then
                local g = 0.6 + pulse(2.5) * 0.4
                dl:AddRectFilled({ px - 6, py - 4 }, { px + pw + 6, py + block_h }, col(HUD.gold, 0.07 * g), 6)
                dl:AddRect({ px - 6, py - 4 }, { px + pw + 6, py + block_h }, col(HUD.gold, 0.35 * g), 6, CORNERS_ALL, 1.0)
            end
            text(px, py, ready and HUD.gold or HUD.text, boss.name)
            -- on-screen checkbox at the far right, the count / READY just left of it
            local bs = math.floor(lh * 0.8)
            local bx = px + pw - bs
            if pin_box('##pin_' .. boss.name, bx, py + (lh - bs) * 0.5, bs, state.pinned[boss.name]) then toggle_pin(boss) end
            local rx = bx - 8
            if ready then
                pill(rx - pill_w('READY'), py, 'READY', HUD.gold, 0.18)
            else
                local bc = ('%d/%d'):format(bo, #boss.kis)
                text(rx - text_w(bc), py, bo > 0 and HUD.subtext or HUD.faint, bc)
            end
            py = py + lh + 6
            for _, id in ipairs(boss.kis) do
                local has = has_key_item(id)
                local _, hov = hit(('##ki%d'):format(id), px - 4, py - 1, pw + 8, lh + 2)
                if hov then
                    dl:AddRectFilled({ px - 4, py - 1 }, { px + pw + 4, py + lh + 1 }, col(HUD.sel_fill, 0.55), 4)
                    imgui.SetTooltip(('%s   [%s]\nPops %s\nDropped by %s  -  %s'):format(get_ki_name(area, id),
                        has and 'owned' or 'missing', boss.name, KI_SOURCE[id] or '?', area.name:gsub('%-', ' - ', 1)))
                end
                draw_check(px + 6, py + lh * 0.5, 5, has)
                text(px + 18, py, has and HUD.owned or HUD.muted, get_ki_name(area, id))
                py = py + lh + 2
            end
            py = py + 7
        end
    end

    T.pop_clip(clipped)
    return (py - y) + 2
end

local function render_key_items()
    local dl = DL()
    local lh = line_h()
    local x, y = imgui.GetCursorScreenPos()
    local w = avail_w()

    if not has_required_page() then
        local h = lh * 2 + 34
        card_bg(x, y, w, h, HUD.warn, 0.6 + pulse(2) * 0.4)
        dot(x + 18, y + 14 + lh * 0.5, 4, HUD.warn, 0.4 + pulse(2) * 0.6)
        text(x + 30, y + 14, HUD.warn, 'WAITING FOR KEY ITEM DATA')
        text(x + 30, y + 18 + lh, HUD.muted, 'Zone once after loading the addon.')
        advance(w, h)
        return
    end

    ki_follow_zone()
    local exp = ki_view.exp

    -- Expansion picker: VISION / SCARS / HEROES
    band('ki_exp', function(bx, by, bw)
        local items = {}
        for _, e in ipairs(KI_EXPANSIONS) do
            local o, t = count_owned(e.key)
            items[#items + 1] = { e.key, e.label, ('%d/%d'):format(o, t), (t > 0 and o == t) and HUD.owned or nil }
        end
        local p, _, th = seg_tabs('ki_exp', items, exp, bx, by, HUD.gold, true)
        if p then ki_view.exp = p end
        return th
    end)
    exp = ki_view.exp
    x, y = imgui.GetCursorScreenPos()

    -- Summary strip (single row)
    local owned, total = count_owned(exp)
    local ready = 0
    local area_exp = {}
    for _, area in ipairs(AREAS) do area_exp[area.name] = area.exp end
    for _, boss in ipairs(BOSSES) do
        if area_exp[boss.area] == exp and boss_owned(boss) == #boss.kis then ready = ready + 1 end
    end
    local sh = lh + 16
    card_bg(x, y, w, sh, HUD.accent, 0.6)
    local tx = x + 10
    local src = ki_data_source()
    text(tx, y + 8, src == 'live' and HUD.muted or HUD.warn, 'POP KEY ITEMS')
    local _, src_hov = hit('##ki_src', x, y, text_w('POP KEY ITEMS') + 20, sh)
    if src_hov then
        imgui.SetTooltip(({
            live   = 'Key item list from the server (this session).',
            saved  = 'Key item list saved from your last zone.\nUpdates by itself the next time you zone or get / use a key item.',
            memory = 'Key items read from game memory (may miss some you own).\nZone once to load the full list.',
        })[src])
    end
    tx = tx + text_w('POP KEY ITEMS') + 10
    local cnt = ('%d / %d'):format(owned, total)
    text(tx, y + 8, HUD.text, cnt)
    tx = tx + text_w(cnt) + 12
    local ready_label = ready > 0 and ('%d READY'):format(ready) or nil
    local pct = ('%d%%'):format(math.floor(owned / math.max(1, total) * 100 + 0.5))
    local right = x + w - 10 - (ready_label and (pill_w(ready_label) + 10) or 0)
    local bw = right - tx - text_w(pct) - 10
    bar(tx, y + sh * 0.5 - 2, bw, 4, owned / math.max(1, total), HUD.owned)
    text(tx + bw + 8, y + 8, HUD.faint, pct)
    if ready_label then
        pill(x + w - 10 - pill_w(ready_label), y + 8, ready_label, HUD.gold, 0.12 + pulse(2.5) * 0.10)
    end
    advance(w, sh)

    -- Zone cards: three columns on wide windows, stacked when narrow.
    x, y = imgui.GetCursorScreenPos()
    local gap = 10
    local cols = (w >= ki_three_col_w()) and 3 or 1
    local cw = (w - gap * (cols - 1)) / cols
    local shown = {}
    for _, area in ipairs(AREAS) do if area.exp == exp then shown[#shown + 1] = area end end
    if cols == 3 then
        local key = 'ki_row_' .. exp
        local h = ui.h[key] or 200
        local max_h = 0
        for i, area in ipairs(shown) do
            max_h = math.max(max_h, draw_zone_card(area, x + (i - 1) * (cw + gap), y, cw, h))
        end
        ui.h[key] = max_h
        advance(w, h)
    else
        for i, area in ipairs(shown) do
            local key = 'ki_' .. exp .. i
            local h = ui.h[key] or 200
            local cx, cy = imgui.GetCursorScreenPos()
            ui.h[key] = draw_zone_card(area, cx, cy, cw, h)
            advance(w, h)
        end
    end
end

--------------------------------------------------------------------------------
-- Staggers tab
--------------------------------------------------------------------------------

local BLUE_WINDOWS = {
    { name = 'Piercing', start = 6 * 60,  stop = 14 * 60, next = 'Slashing' },
    { name = 'Slashing', start = 14 * 60, stop = 22 * 60, next = 'Blunt' },
    { name = 'Blunt',    start = 22 * 60, stop = 30 * 60, next = 'Piercing' },
}

-- Earth seconds per Vana'diel minute (25x speed).
local VANA_MIN_TO_EARTH_SEC = 60 / 25

local function blue_window_info()
    local now = state.vana_hour * 60 + state.vana_minute
    local active = blue_window()
    for _, wnd in ipairs(BLUE_WINDOWS) do
        if wnd.name == active then
            local t = now
            if t < wnd.start then t = t + 1440 end
            local elapsed = t - wnd.start
            local remaining = wnd.stop - t
            return wnd, elapsed / (wnd.stop - wnd.start), remaining * VANA_MIN_TO_EARTH_SEC
        end
    end
    return BLUE_WINDOWS[1], 0, 0
end

local function render_status_tiles()
    local dl = DL()
    local lh = line_h()
    local x, y = imgui.GetCursorScreenPos()
    local w = avail_w()
    local gap = 10
    local th = lh * 2.6 + 22
    local tw = (w - gap * 2) / 3

    -- Target
    local has_target = state.target ~= 'No target'
    card_bg(x, y, tw, th, has_target and HUD.owned or nil, 0.8)
    text(x + 12, y + 8, HUD.muted, 'TARGET')
    local clipped2 = T.push_clip(x, y, x + tw - 8, y + th)
    text(x + 12, y + 10 + lh, has_target and HUD.text or HUD.faint, state.target, 1.25)
    T.pop_clip(clipped2)
    if has_target then dot(x + tw - 14, y + 8 + lh * 0.5, 3.5, HUD.owned, 0.5 + pulse(3) * 0.5) end

    -- Vana'diel time + day
    local tx = x + tw + gap
    local day = current_day()
    local element = DAY_ELEMENT[day]
    local ec = ELEMENT_COLOR[element or ''] or HUD.text
    card_bg(tx, y, tw, th, state.vana_ok and ec or nil, 0.7)
    text(tx + 12, y + 8, HUD.muted, "VANA'DIEL")
    if state.vana_ok then
        local clock = ('%02d:%02d'):format(state.vana_hour, state.vana_minute)
        text(tx + 12, y + 9 + lh, HUD.text, clock, 1.5)
        text(tx + 12 + text_w(clock) * 1.5 + 10, y + 15 + lh, ec, day)
        local day_left = (1440 - (state.vana_hour * 60 + state.vana_minute)) * VANA_MIN_TO_EARTH_SEC
        bar(tx + 12, y + th - 9, tw - 24, 4, (state.vana_hour * 60 + state.vana_minute) / 1440, ec)
        local nd = fmt_earth(day_left)
        text(tx + tw - 12 - text_w(nd), y + 8, HUD.faint, nd)
    else
        text(tx + 12, y + 10 + lh, HUD.warn, 'Clock unavailable')
    end

    -- Blue window
    local bx = x + (tw + gap) * 2
    local wnd, frac, left = blue_window_info()
    card_bg(bx, y, tw, th, state.vana_ok and HUD.blue or nil, 0.8)
    text(bx + 12, y + 8, HUD.muted, 'BLUE WINDOW')
    if state.vana_ok then
        text(bx + 12, y + 10 + lh, HUD.blue, wnd.name:upper(), 1.25)
        local nxt = ('%s %s'):format(wnd.next, fmt_earth(left))
        text(bx + tw - 12 - text_w(nxt), y + 8, HUD.faint, nxt)
        bar(bx + 12, y + th - 9, tw - 24, 4, frac, HUD.blue)
    else
        text(bx + 12, y + 10 + lh, HUD.faint, '--')
    end

    advance(w, th)
end

local function render_controls()
    band('aby_ctl', function(x, y, w)
        local c1, w1 = toggle_chip('##aby_all', 'Show all', state.show_all[1], x, y, HUD.accent)
        if c1 then state.show_all[1] = not state.show_all[1] end
        local c2, w2 = toggle_chip('##aby_compact', 'Compact', state.compact[1], x + w1 + 8, y, HUD.accent)
        if c2 then state.compact[1] = not state.compact[1] end
        local label3 = state.alert_mode == 'any' and 'Stagger popups (any mob)' or 'Stagger popups'
        local c3 = toggle_chip('##aby_alerts', label3, state.alert_mode ~= 'off', x + w1 + w2 + 16, y, HUD.gold)
        if c3 then state.alert_mode = (state.alert_mode == 'off') and 'target' or 'off' end
        return line_h() + 10
    end)
end

local function render_red()
    panel('red', HUD.red, function(x, y, w)
        local lh = line_h()
        local hbs = math.floor(lh * 0.8)
        card_title(x, y, w - hbs - 10, HUD.red, 'RED', 'Elemental weapon skills', ('%d skills'):format(#RED))
        state.stagpins.section_box('R', x + w - hbs, y + (lh - hbs) * 0.5, hbs)
        local py = y + lh + 8
        local gap = 14
        local need = 0
        for _, r in ipairs(RED) do
            need = math.max(need, lh + 18 + text_w(r[2]) + 8 + text_w(r[1]) + 12 + text_w(ELEMENT_LABEL[r[4]] or r[4]) + 6)
        end
        local cols = math.max(1, math.min(3, math.floor((w + gap) / (need + gap))))
        local cw = (w - gap * (cols - 1)) / cols
        local rh = lh + (state.compact[1] and 4 or 6)
        local rows = math.ceil(#RED / cols)
        for i, s in ipairs(RED) do
            local c = math.floor((i - 1) / rows)
            local r = (i - 1) % rows
            local cx, cy = x + c * (cw + gap), py + r * rh
            local ec = ELEMENT_COLOR[s[4]] or HUD.text
            local tag = ELEMENT_LABEL[s[4]] or s[4]
            DL():AddRectFilled({ cx, cy - 2 }, { cx + cw, cy + lh + 2 }, col(ec, 0.05), 4)
            local bs = math.floor(lh * 0.8)
            local bw = state.stagpins.box('R', s[2], cx + 4, cy + (lh - bs) * 0.5, bs)
            dot(cx + 4 + bw + 4, cy + lh * 0.5, 3.5, ec)
            text(cx + 14 + bw + 4, cy, HUD.text, s[2])
            text(cx + 14 + bw + 4 + text_w(s[2]) + 8, cy, HUD.faint, s[1])
            text(cx + cw - 6 - text_w(tag), cy, ec, tag)
        end
        return (py - y) + rows * rh - 4
    end)
end

local function render_blue()
    local active = blue_window()
    panel('blue', HUD.blue, function(x, y, w)
        local lh = line_h()
        local hbs = math.floor(lh * 0.8)
        card_title(x, y, w, HUD.blue, 'BLUE', 'Physical weapon skills')
        pill(x + w - hbs - 10 - pill_w(active:upper()), y, active:upper(), HUD.blue, 0.16 + pulse(2) * 0.08)
        state.stagpins.section_box('B', x + w - hbs, y + (lh - hbs) * 0.5, hbs)
        local py = y + lh + 9
        local gap = 14
        local need = 0
        for _, b in ipairs(BLUE) do need = math.max(need, lh + 14 + text_w(b[3]) + 8 + text_w(b[2]) + 10) end
        local cols = math.max(1, math.min(3, math.floor((w + gap) / (need + gap))))
        local cw = (w - gap * (cols - 1)) / cols
        local rh = lh + (state.compact[1] and 3 or 5)

        for _, wnd in ipairs(BLUE_WINDOWS) do
            local is_active = wnd.name == active
            if state.show_all[1] or is_active then
                local list = {}
                for _, s in ipairs(BLUE) do if s[1] == wnd.name then list[#list + 1] = s end end
                if state.show_all[1] then
                    local hc = is_active and HUD.blue or HUD.faint
                    text(x, py, hc, wnd.name:upper())
                    local hrs = ('%02d:00 - %02d:59'):format(wnd.start / 60, (wnd.stop / 60 - 1) % 24)
                    text(x + text_w(wnd.name:upper()) + 10, py, HUD.faint, hrs)
                    if is_active then
                        pill(x + text_w(wnd.name:upper()) + 10 + text_w(hrs) + 10, py, 'ACTIVE', HUD.blue, 0.12)
                    end
                    py = py + lh + 6
                end
                local rows = math.ceil(#list / cols)
                for i, s in ipairs(list) do
                    local c = math.floor((i - 1) / rows)
                    local r = (i - 1) % rows
                    local cx, cy = x + c * (cw + gap), py + r * rh
                    local tc = is_active and HUD.text or HUD.muted
                    local bs = math.floor(lh * 0.8)
                    local bw = state.stagpins.box('B', s[3], cx, cy + (lh - bs) * 0.5, bs)
                    dot(cx + bw + 4, cy + lh * 0.5, 3, is_active and HUD.blue or HUD.faint)
                    text(cx + bw + 14, cy, tc, s[3])
                    text(cx + bw + 14 + text_w(s[3]) + 8, cy, HUD.faint, s[2])
                end
                py = py + rows * rh + 8
            end
        end
        return (py - y) - 12
    end)
end

local function render_yellow()
    local prev_i = ((state.vana_weekday - 1) % 8) + 1
    local cur_i = state.vana_weekday + 1
    local next_i = ((state.vana_weekday + 1) % 8) + 1
    local tags = { [prev_i] = 'PREV', [cur_i] = 'TODAY', [next_i] = 'NEXT' }

    panel('yellow', HUD.yellow, function(x, y, w)
        local dl = DL()
        local lh = line_h()
        local hbs = math.floor(lh * 0.8)
        card_title(x, y, w - hbs - 10, HUD.yellow, 'YELLOW', 'Magic by day element', 'every day of the week')
        state.stagpins.section_box('Y', x + w - hbs, y + (lh - hbs) * 0.5, hbs)
        local py = y + lh + 9
        local tag_w = text_w('TODAY') + 10
        local day_w = 0
        for _, d in ipairs(YELLOW) do day_w = math.max(day_w, text_w(d[1])) end
        local left_w = tag_w + 12 + day_w + 16
        local order = { 1, 2, 3, 4, 5, 6, 7, 8 }   -- every day; PREV / TODAY / NEXT are tagged

        for _, i in ipairs(order) do
            local s = YELLOW[i]
            local tag = tags[i]
            local ec = ELEMENT_COLOR[s[2]] or HUD.text
            local today = i == cur_i
            local dim = tag == nil

            -- Day label
            local row_top = py
            if tag then
                text(x, py, today and HUD.yellow or HUD.muted, tag)
            end
            dot(x + tag_w + 3, py + lh * 0.5, 3.5, ec, today and (0.5 + pulse(2) * 0.5) or nil)
            text(x + tag_w + 12, py, dim and HUD.faint or (today and HUD.text or HUD.subtext), s[1])

            -- Spell chips (wrap inside the right column)
            local cx, cy = x + left_w, py
            local right = x + w
            local bs = math.floor(lh * 0.8)
            for spell in s[3]:gmatch('[^,]+') do
                spell = spell:gsub('^%s+', ''):gsub('%s+$', '')
                local sw = text_w(spell) + 14 + bs + 4
                if cx + sw > right and cx > x + left_w then
                    cx, cy = x + left_w, cy + lh + 6
                end
                if not state.compact[1] or today then
                    dl:AddRectFilled({ cx, cy - 1.5 }, { cx + sw, cy + lh + 1.5 }, col(ec, dim and 0.04 or (today and 0.16 or 0.08)), (lh + 3) * 0.5)
                    if today then
                        dl:AddRect({ cx, cy - 1.5 }, { cx + sw, cy + lh + 1.5 }, col(ec, 0.45), (lh + 3) * 0.5, CORNERS_ALL, 1.0)
                    end
                end
                state.stagpins.box('Y', spell, cx + 6, cy + (lh - bs) * 0.5, bs)
                text(cx + 6 + bs + 5, cy, rgba(ec, dim and 0.45 or (today and 1.0 or 0.80)), spell)
                cx = cx + sw + 6
            end
            py = cy + lh + (state.compact[1] and 6 or 9)

            if today then
                dl:AddRectFilled({ x - 14, row_top - 4 }, { x - 11, py - 8 }, col(HUD.yellow, 0.9), 1.5)
            end
        end
        return (py - y) - 12
    end)
end

local function render_staggers()
    render_status_tiles()
    imgui.Dummy({ 0, 2 })
    render_controls()
    imgui.Dummy({ 0, 2 })
    state.stagpins.options()
    imgui.Dummy({ 0, 2 })
    render_red()
    render_blue()
    render_yellow()

end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Lights bar (compact: one row of seven mini meters)
--------------------------------------------------------------------------------

local function fmt_ago(t)
    if not t then return nil end
    local s = math.max(0, os.time() - t)
    if s < 60 then return 'just now' end
    if s < 3600 then return ('%dm ago'):format(math.floor(s / 60)) end
    if s < 86400 then return ('%dh ago'):format(math.floor(s / 3600)) end
    return ('%dd ago'):format(math.floor(s / 86400))
end

local function mouse_over(x, y, w, h)
    local ok, mx, my = pcall(imgui.GetMousePos)
    if not ok or type(mx) ~= 'number' then return false end
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

-- The lights bar is drawn every frame, but what it shows (which lights, the layout, the
-- labels, values, colours and text widths) is worked out once and kept until something it
-- depends on changes: a light value, a bar option, the bar width or the text size.
-- The visitant timer text is rebuilt once a second. No tables are built per frame.
-- One cache per place the bar is drawn (the on-screen bar and the LIGHTS tab preview have
-- different widths, so sharing one would rebuild it every frame).
state.lb_caches = {
    win = { v = {}, a = {}, hid = {}, cells = {}, shown = {}, time = {} },
    tab = { v = {}, a = {}, hid = {}, cells = {}, shown = {}, time = {} },
}
state.lb_cache = state.lb_caches.win   -- also holds lights_width()'s cached result

-- The sync line (has an "x minutes ago" in it): only built while you hover.
function state.lb_sync_tip(c)
    local status
    if not c.known then
        status = '/heal in Abyssea to read your lights'
    elseif c.any_approx then
        status = ('Estimated since last sync (%s). /heal to resync.'):format(fmt_ago(state.lights_checked) or 'never')
    elseif state.lights_checked then
        status = ('Exact - synced %s'):format(fmt_ago(state.lights_checked))
    else
        status = 'Saved values'
    end
    return status .. (c.here and '' or '\n(last known - outside Abyssea)') .. '\nRight-click: open abyhub (LIGHTS tab)'
end

local function render_lights_bar(slot)
    local here = in_abyssea()
    if not here and not state.lights_known then return end

    local dl = DL()
    local lh = line_h()
    local x, y = imgui.GetCursorScreenPos()
    local w = avail_w()
    local c = state.lb_caches[slot or 'win']
    local stacked = state.lights_stacked == true
    local known = state.lights_known == true

    -- rebuild only when something changed (compared field by field, nothing allocated)
    local dirty = c.here ~= here or c.known ~= known or c.stacked ~= stacked or c.w ~= w or c.lh ~= lh
    if not dirty then
        for i = 1, 7 do
            if c.v[i] ~= (state.lights[i] or 0) or c.a[i] ~= (state.lights_approx[i] == true)
                or c.hid[i] ~= (state.lights_hidden[i] == true) then dirty = true; break end
        end
    end
    if dirty then
        c.here, c.known, c.stacked, c.w, c.lh = here, known, stacked, w, lh
        local any_approx = false
        for i = 1, 7 do
            c.v[i] = state.lights[i] or 0
            c.a[i] = state.lights_approx[i] == true
            c.hid[i] = state.lights_hidden[i] == true
            if c.a[i] then any_approx = true end
        end
        c.any_approx = any_approx
        if not known or any_approx then c.status_col = HUD.warn
        elseif state.lights_checked then c.status_col = HUD.owned
        else c.status_col = HUD.muted end

        -- which lights to show (picked on the LIGHTS tab), in display order
        local shown = c.shown
        for k = #shown, 1, -1 do shown[k] = nil end
        for _, i in ipairs(LIGHT_DISPLAY_ORDER) do
            if not c.hid[i] then shown[#shown + 1] = i end
        end
        local n = #shown

        c.label_w = stacked and 0 or (text_w('LIGHTS') + 22)
        c.time_w = here and (text_w('TIME') + text_w('~0:00:00') + 16) or 0
        c.cell_h = lh + 9
        if stacked then
            -- TIME as the first row (when in Abyssea), then one light per row, no header
            c.per_row, c.rows = 1, math.max(1, n)
            c.gx, c.gy = 10, 8 + (here and c.cell_h or 0)
            c.avail = w - 20
            c.h = 8 + (here and c.cell_h or 0) + c.rows * c.cell_h + 4
        else
            c.avail = w - 20 - c.label_w - (here and (c.time_w + 12) or 0)
            c.per_row = math.max(1, n)
            if n > 1 and c.avail / n < text_w('SILVERY') + text_w('~255') + 6 then c.per_row = math.ceil(n / 2) end
            c.rows = math.max(1, math.ceil(n / c.per_row))
            c.gx, c.gy = 10 + c.label_w, 8
            c.h = 8 + c.rows * c.cell_h + 4
        end
        c.cw = (c.avail - 10 * (c.per_row - 1)) / c.per_row

        for k, i in ipairs(shown) do
            local def = LIGHTS[i]
            local cell = c.cells[k] or {}
            c.cells[k] = cell
            local v = c.v[i]
            cell.i = i
            cell.ox = c.gx + ((k - 1) % c.per_row) * (c.cw + 10)
            cell.oy = c.gy + math.floor((k - 1) / c.per_row) * c.cell_h
            cell.tone = known and def.color or HUD.faint
            cell.val = (c.a[i] and '~' or '') .. tostring(v)
            cell.val_w = text_w(cell.val)
            cell.val_col = (v >= def.cap) and HUD.gold or (v > 0 and HUD.text or HUD.faint)
            cell.frac = v / def.cap
            cell.tip = ('%s light: %s%d / %d%s'):format(def.name, c.a[i] and '~' or '', v, def.cap,
                c.a[i] and '\nEstimated - /heal to sync' or '')
        end
        c.time_at = nil   -- redo the timer text too
    end

    -- visitant timer text: once a second, or when the end time changes
    local now = os.time()
    local tm = c.time
    if here and (c.time_at ~= now or tm.vend ~= state.visitant_end or tm.vexact ~= state.visitant_exact) then
        c.time_at, tm.vend, tm.vexact = now, state.visitant_end, state.visitant_exact
        local left = state.visitant_end and math.max(0, state.visitant_end - now) or nil
        tm.left = left
        if left == nil then
            tm.val, tm.col = '--:--', HUD.faint
            state.visitant_peak = nil
        else
            local hh, mm, ss = math.floor(left / 3600), math.floor(left % 3600 / 60), left % 60
            tm.val = hh > 0 and ('%d:%02d:%02d'):format(hh, mm, ss) or ('%d:%02d'):format(mm, ss)
            if not state.visitant_exact and left > 0 then tm.val = '~' .. tm.val end
            tm.col = (left <= 120 and HUD.bad) or (left <= 600 and HUD.warn) or HUD.text
            -- the stacked bar drains from the most time you've had this visit
            state.visitant_peak = math.max(state.visitant_peak or 0, left)
        end
        tm.val_w = text_w(tm.val)
        tm.frac = (left ~= nil and (state.visitant_peak or 0) > 0) and (left / state.visitant_peak) or 0
    end

    local h = c.h
    card_bg(x, y, w, h, here and HUD.accent or nil, 0.5)

    if not stacked then
        local lx, ly = x + 10, y + 8
        text(lx, ly, here and HUD.accent2 or HUD.muted, 'LIGHTS')
        dot(lx + text_w('LIGHTS') + 8, ly + lh * 0.5, 3, c.status_col, c.any_approx and (0.4 + pulse(2) * 0.6) or nil)
        if mouse_over(x, y, c.label_w + 10, h) then imgui.SetTooltip(state.lb_sync_tip(c)) end
    end

    local cw = c.cw
    if #c.shown == 0 then
        text(x + c.gx, y + c.gy, HUD.faint, 'No lights picked - right-click for settings')
    end
    for k = 1, #c.shown do
        local cell = c.cells[k]
        local def = LIGHTS[cell.i]
        local cx, cy = x + cell.ox, y + cell.oy
        text(cx, cy, cell.tone, def.label)
        text(cx + cw - cell.val_w, cy, cell.val_col, cell.val)
        bar(cx, cy + lh + 2, cw, 3, cell.frac, def.color)
        if mouse_over(cx, cy, cw, c.cell_h - 2) then
            imgui.SetTooltip(stacked and (cell.tip .. '\n\n' .. state.lb_sync_tip(c)) or cell.tip)
        end
    end

    -- Visitant time: a first row laid out like a light (stacked), or at the end of the bar
    if here then
        local left = tm.left
        local tx, ty, tw
        if stacked then
            tx, ty, tw = x + 10, y + 8, w - 20
        else
            tx, ty, tw = x + w - 10 - c.time_w, y + 8, c.time_w
            dl:AddRectFilled({ tx - 7, y + 6 }, { tx - 6, y + h - 6 }, col(HUD.text, 0.10))
        end
        text(tx, ty, HUD.accent2, 'TIME')
        local vx = tx + tw - tm.val_w
        if left ~= nil and left <= 120 and left > 0 then
            dl:AddRectFilled({ vx - 4, ty - 1 }, { vx + tm.val_w + 4, ty + lh + 1 }, col(HUD.bad, 0.10 + pulse(4) * 0.15), 4)
        end
        text(vx, ty, tm.col, tm.val)
        if stacked then
            bar(tx, ty + lh + 2, tw, 3, tm.frac, (left ~= nil and left <= 600) and tm.col or HUD.accent2)
        elseif c.rows > 1 then
            text(tx, ty + c.cell_h, HUD.faint, 'visitant')
        end
        local hov = stacked and mouse_over(tx, ty, tw, c.cell_h - 2) or (not stacked and mouse_over(tx - 6, y, c.time_w + 10, h))
        if hov then
            local tip = (left == nil) and 'Visitant time remaining\n/heal in Abyssea to read it'
                or ('Visitant time remaining%s\n/heal to resync'):format(
                    state.visitant_exact and '' or '\n~ = read in whole minutes, may be up to 30s off')
            imgui.SetTooltip(stacked and (tip .. '\n\n' .. state.lb_sync_tip(c)) or tip)
        end
    end

    advance(w, h)
end

--------------------------------------------------------------------------------
-- Lights tab: the on-screen lights bar and the mob light circles
--------------------------------------------------------------------------------

-- A row of toggle chips that wraps onto new lines. items = { { id, label, on, color, fn }, ... }
-- Returns the height used.
local function chip_rows(x, y, w, items)
    local lh = line_h()
    local cx, cy = x, y
    local row_h = lh + 10
    for _, it in ipairs(items) do
        local cw = T.toggle_w(it[2])
        if cx > x and cx + cw > x + w then cx, cy = x, cy + row_h + 6 end
        local clicked, used = toggle_chip(it[1], it[2], it[3], cx, cy, it[4])
        if clicked then it[5]() end
        cx = cx + (used or cw) + 14
    end
    return (cy - y) + row_h
end

-- "SIZE  < 100% >" on its own row. key = the state field it changes. Returns the height used.
local function size_row(id, x, y, key)
    local lh = line_h()
    local h = lh + 10
    text(x, y + (h - lh) * 0.5, HUD.muted, 'SIZE')
    local new = scale_stepper(id, x + text_w('SIZE') + 12, y, state[key])
    if new then state[key] = new; save_settings() end
    return h
end

local function render_lights_tab()
    local lh = line_h()

    panel('lt_bar', HUD.accent, function(x, y, w)
        card_title(x, y, w, HUD.accent2, 'LIGHTS BAR', 'on screen while you are in Abyssea')
        local h = lh + 10
        h = h + chip_rows(x, y + h, w, {
            { '##lt_auto', 'Show the lights bar', state.lights_auto, HUD.accent,
              function() state.lights_auto = not state.lights_auto; save_settings() end },
            { '##lt_stack', 'Stack lights (one per row)', state.lights_stacked, HUD.accent,
              function() state.lights_stacked = not state.lights_stacked; save_settings() end },
        })
        h = h + 8
        h = h + size_row('##lt_bar_size', x, y + h, 'lights_scale')
        return h
    end)

    panel('lt_pins', HUD.accent, function(x, y, w)
        local n = 0
        for _ in pairs(state.pinned) do n = n + 1 end
        card_title(x, y, w, HUD.accent2, 'KEY ITEMS PANEL', 'the bosses you tick on the KEY ITEMS tab',
            n > 0 and ('%d boss%s on screen'):format(n, n == 1 and '' or 'es') or 'none ticked yet')
        local h = lh + 10
        h = h + chip_rows(x, y + h, w, {
            { '##lt_p_aby', 'Only in Abyssea', state.pins_only_aby, HUD.accent,
              function() state.pins_only_aby = not state.pins_only_aby; save_settings() end },
            { '##lt_p_compact', 'Compact (bosses + counts only)', state.pins_compact, HUD.accent,
              function() state.pins_compact = not state.pins_compact; save_settings() end },
            { '##lt_p_need', 'Only key items I still need', state.pins_hide_owned, HUD.accent,
              function() state.pins_hide_owned = not state.pins_hide_owned; save_settings() end },
            { '##lt_p_src', 'Show which NM drops it', state.pins_show_source, HUD.accent,
              function() state.pins_show_source = not state.pins_show_source; save_settings() end },
        })
        h = h + 8
        h = h + size_row('##lt_pins_size', x, y + h, 'pins_scale')
        return h
    end)

    panel('lt_track', HUD.accent, function(x, y, w)
        card_title(x, y, w, HUD.accent2, 'LIGHTS TO TRACK', 'shown on the lights bar')
        local items = {}
        for _, i in ipairs(LIGHT_DISPLAY_ORDER) do
            local def = LIGHTS[i]
            items[#items + 1] = { '##lt_show' .. i, def.name, not state.lights_hidden[i], def.color,
                function() state.lights_hidden[i] = (not state.lights_hidden[i]) or nil; save_settings() end }
        end
        return lh + 10 + chip_rows(x, y + lh + 10, w, items)
    end)

    -- What the bar looks like right now (your current values).
    if in_abyssea() or state.lights_known then
        render_lights_bar('tab')
    end
end

--------------------------------------------------------------------------------
-- MOB LIGHTS tab: the coloured circles above mob names (abymoblights.lua draws them).
--------------------------------------------------------------------------------

local TAB_FN = {}   -- tab renderers defined in their own blocks (keeps the main chunk under 200 locals)
do
-- "< 25 y >" stepper for a number. Returns the new value when an arrow was clicked (else nil).
local function num_stepper(id, x, y, value, lo, hi, step, fmt, widest)
    local dl = DL()
    local lh = line_h()
    local h = lh + 10
    local aw = h
    local w = h * 2 + text_w(widest or fmt:format(hi)) + 10
    dl:AddRect({ x + 0.5, y + 0.5 }, { x + w - 0.5, y + h - 0.5 }, col(HUD.faint, 0.6), 6, CORNERS_ALL, 1)
    local new = nil
    for k, dir in ipairs({ -1, 1 }) do
        local bx = (dir < 0) and x or (x + w - aw)
        local clicked, hov = hit(id .. k, bx, y, aw, h)
        if hov then dl:AddRectFilled({ bx + 2, y + 2 }, { bx + aw - 2, y + h - 2 }, col(HUD.sel_fill, 0.8), 4) end
        local mx, my, e = bx + aw * 0.5, y + h * 0.5, lh * 0.25
        local c = col(hov and HUD.text or HUD.muted)
        dl:AddLine({ mx - dir * e * 0.5, my - e }, { mx + dir * e * 0.5, my }, c, 1.5)
        dl:AddLine({ mx + dir * e * 0.5, my }, { mx - dir * e * 0.5, my + e }, c, 1.5)
        if clicked then new = value + dir * step end
    end
    local typed, editing = typed_entry(id, x + aw, y, w - aw * 2, h, ('%g'):format(math.floor(value * 100 + 0.5) / 100))
    if not editing then
        local txt = fmt:format(value)
        text(x + (w - text_w(txt)) * 0.5, y + (h - lh) * 0.5, HUD.text, txt)
    end
    if new then
        new = math.max(lo, math.min(hi, math.floor(new / step + 0.5) * step))
    elseif typed then
        new = math.max(lo, math.min(hi, math.floor(typed * 100 + 0.5) / 100))
    end
    if new and math.abs(new - value) < 1e-6 then new = nil end
    return new, w
end
state.num_stepper = num_stepper   -- this do-block's locals aren't visible to the module wiring below

-- A filled light circle with its number inside, like the ones above the mobs.
local function light_circle(cx, cy, r, c, s)
    local dl = DL()
    dl:AddCircleFilled({ cx, cy }, r, col(c), 20)
    dl:AddCircle({ cx, cy }, r, col({ 0, 0, 0, 0.85 }), 20, 1)
    local tw = text_w(s)
    local lh = line_h()
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        text(cx - tw * 0.5 + d[1], cy - lh * 0.5 + d[2], { 0, 0, 0, 1 }, s)
    end
    text(cx - tw * 0.5, cy - lh * 0.5, HUD.text, s)
end

local ml_view = { zone = nil }

local function ml_title_case(n)
    return (n:gsub("(%a)([%w'%-]*)", function(a, b) return a:upper() .. b end))
end

function TAB_FN.moblights()
    local lh = line_h()
    local ML = moblights.LIGHTS or {}
    local function mlcol(key, fallback) return (ML[key] and ML[key].color) or fallback end
    local function flip(key) return function() moblights.set(key, not moblights.get(key)) end end
    local function on(key) return moblights.get(key) == true end

    panel('ml_show', HUD.accent, function(x, y, w)
        local z = moblights.data.zones[moblights.current_zone()]
        card_title(x, y, w, HUD.accent2, 'MOB LIGHTS', 'coloured circles above mob names',
            z and z.name:gsub('^Abyssea %- ', '') or 'not in Abyssea', z and HUD.gold or HUD.faint)
        local h = lh + 10
        h = h + chip_rows(x, y + h, w, {
            { '##ml_on', 'Show light circles', on('enabled'), HUD.accent, flip('enabled') },
            { '##ml_bg', 'Dark backing behind circles', on('background'), HUD.accent, flip('background') },
        })
        h = h + 8

        local rh = lh + 10
        local lx = x + text_w('HEIGHT') + 16
        for _, l in ipairs({ 'SHOW ON', 'SIZE', 'RANGE', 'LEFT / RIGHT', 'UP / DOWN' }) do
            lx = math.max(lx, x + text_w(l) + 16)
        end

        -- SHOW ON  [ All mobs | My target only ]
        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'SHOW ON')
        local only = on('only_target')
        local picked, _, sth = seg_tabs('ml_who', { { 'all', 'All mobs' }, { 'target', 'My target only' } },
            only and 'target' or 'all', lx, y + h, HUD.accent, true)
        if picked and (picked == 'target') ~= only then moblights.set('only_target', picked == 'target') end
        h = h + math.max(rh, sth or rh) + 8

        -- SIZE  < 100% >  (100% = 14 px circles)
        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'SIZE')
        local cur = (tonumber(moblights.get('font_size')) or 14) / 14
        local new = scale_stepper('##ml_size', lx, y + h, cur)
        if new then moblights.set('font_size', 14 * new) end
        h = h + rh + 8

        -- RANGE  < 25 y >
        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'RANGE')
        local rng = tonumber(moblights.get('range')) or 25
        local nr, rw = num_stepper('##ml_range', lx, y + h, rng, 5, 50, 1, '%.0f yalms')
        if nr then moblights.set('range', nr + 0.0) end
        text(lx + rw + 12, y + h + (rh - lh) * 0.5, HUD.faint, 'how far away mobs get circles')
        h = h + rh + 8

        -- HEIGHT  < 2.4 >
        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'HEIGHT')
        local ht = tonumber(moblights.get('height')) or 2.4
        local nh, hw = num_stepper('##ml_height', lx, y + h, ht, 0, 6, 0.2, '%.1f', '6.0')
        if nh then moblights.set('height', nh) end
        text(lx + hw + 12, y + h + (rh - lh) * 0.5, HUD.faint, 'yalms above the mob, raise it if the circles cover the name')
        h = h + rh + 8

        -- LEFT / RIGHT and UP / DOWN: nudge the circles on screen, in pixels
        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'LEFT / RIGHT')
        local ox = tonumber(moblights.get('offset_x')) or 0
        local nox, ow = num_stepper('##ml_offx', lx, y + h, ox, -300, 300, 5, '%+.0f px', '+300 px')
        if nox then moblights.set('offset_x', nox) end
        text(lx + ow + 12, y + h + (rh - lh) * 0.5, HUD.faint, '- = left, + = right')
        h = h + rh + 8

        text(x, y + h + (rh - lh) * 0.5, HUD.muted, 'UP / DOWN')
        local oy = tonumber(moblights.get('offset_y')) or 0
        local noy = num_stepper('##ml_offy', lx, y + h, oy, -300, 300, 5, '%+.0f px', '+300 px')
        if noy then moblights.set('offset_y', noy) end
        text(lx + ow + 12, y + h + (rh - lh) * 0.5, HUD.faint, '- = down, + = up')
        if (ox ~= 0 or oy ~= 0) then
            local label = 'CENTRE'
            local px = lx + ow + 12 + text_w('- = down, + = up') + 16
            local _, hov = hit('##ml_off0', px, y + h + (rh - lh) * 0.5 - 3, pill_w(label), lh + 6)
            pill(px, y + h + (rh - lh) * 0.5, label, HUD.accent, hov and 0.30 or 0.14)
            if hov then
                imgui.SetTooltip('Put the circles back above the mob')
                if call(imgui.IsMouseClicked, 0) then moblights.set('offset_x', 0); moblights.set('offset_y', 0) end
            end
        end
        h = h + rh

        if not moblights.camera_ok() then
            h = h + 8
            text(x, y + h, HUD.warn, 'Camera not read yet - circles appear once you are in game.')
            h = h + lh
        end
        return h
    end)

    panel('ml_what', HUD.accent, function(x, y, w)
        card_title(x, y, w, HUD.accent2, 'WHAT TO SHOW', 'Azure, Ruby and Amber always show')
        local h = lh + 10
        h = h + chip_rows(x, y + h, w, {
            { '##ml_pe', 'Pearlescent (5, NMs 10)', on('show_pearl'), mlcol('pearl', HUD.accent), flip('show_pearl') },
            { '##ml_eb', 'Ebon on NMs', on('show_ebon'), mlcol('ebon', HUD.purple), flip('show_ebon') },
            { '##ml_zero', 'Lights a mob gives 0 of', on('show_zero'), HUD.accent, flip('show_zero') },
            { '##ml_dim', 'Grey out lights I have capped', on('dim_capped'), HUD.accent, flip('dim_capped') },
        })
        return h
    end)

    panel('ml_how', HUD.accent, function(x, y, w)
        card_title(x, y, w, HUD.accent2, 'HOW EACH LIGHT DROPS', 'from the killing blow')
        local h = lh + 12
        local r = lh * 0.5 + 2
        local rows = {
            { 'pearl', 'Pearlescent', 'melee or damage-over-time kill (5 chance, NMs always 10)', '5' },
            { 'azure', 'Azure', 'spell kill', '8' },
            { 'ruby', 'Ruby', 'physical weapon skill kill', '8' },
            { 'amber', 'Amber', 'magical (elemental) weapon skill kill', '8' },
            { 'ebon', 'Ebon', 'any NM kill', '+' },
        }
        local nx = x + r * 2 + 10
        local dx = nx + text_w('Pearlescent') + 18
        for _, row in ipairs(rows) do
            local c = mlcol(row[1], HUD.text)
            light_circle(x + r, y + h + lh * 0.5, r, c, row[4])
            text(nx, y + h, c, row[2])
            text(dx, y + h, HUD.subtext, row[3])
            h = h + math.max(lh, r * 2) + 6
        end
        h = h + 2
        text(x, y + h, HUD.faint, 'Golden and Silvery only come from a Red Sturdy Pyxis. 16-128 = Ephemerals and avatars (varies).')
        return h + lh
    end)

    panel('ml_ring', HUD.accent, function(x, y, w)
        card_title(x, y, w, HUD.accent2, 'GROUND MARKER', 'a shape on the ground under each mob that has lights')
        local dl = DL()
        local rh = lh + 10
        local pv = 170                        -- preview column on the right
        local cw = w - pv - 16
        local h = lh + 10
        local lx = x
        for _, l in ipairs({ 'SHAPE', 'DESIGN', 'SIZE', 'RANGE', 'SPEED', 'THICKNESS', 'COLOUR', 'NM COLOUR', '2ND COLOUR', 'OPACITY' }) do
            lx = math.max(lx, x + text_w(l) + 16)
        end

        local function row_label(l) text(x, y + h + (rh - lh) * 0.5, HUD.muted, l) end
        -- A row of options as buttons that wrap inside the left column (items: { key, label, tooltip }).
        local function seg_row(l, sid, items, key)
            row_label(l)
            local cur = moblights.get(key)
            local bx, by = lx, y + h
            local bh = rh
            for _, it in ipairs(items) do
                local bw = text_w(it[2]) + 22
                if bx > lx and bx + bw > x + cw then bx, by = lx, by + bh + 6 end
                local sel = (cur == it[1])
                local clicked, hov = hit(sid .. it[1], bx, by, bw, bh)
                dl:AddRectFilled({ bx, by }, { bx + bw, by + bh }, col(sel and HUD.sel_fill or HUD.inset, sel and 1 or (hov and 1 or 0.8)), 6)
                dl:AddRect({ bx + 0.5, by + 0.5 }, { bx + bw - 0.5, by + bh - 0.5 },
                    col(sel and HUD.accent or HUD.edge, sel and 0.8 or (hov and 0.45 or 0.18)), 6, CORNERS_ALL, 1)
                text(bx + 11, by + (bh - lh) * 0.5, sel and HUD.text or (hov and HUD.subtext or HUD.muted), it[2])
                if hov and it[3] then imgui.SetTooltip(it[3]) end
                if clicked and not sel then moblights.set(key, it[1]) end
                bx = bx + bw + 6
            end
            h = (by - y) + bh + 8
        end
        -- Faint hint after a control, only if it fits before the preview.
        local function hint_at(hx, s)
            if hx + text_w(s) <= x + cw then text(hx, y + h + (rh - lh) * 0.5, HUD.faint, s) end
        end
        local function num_row(l, nid, key, lo, hi, step, fmt, widest, hint, k)
            k = k or 1
            row_label(l)
            local v = (tonumber(moblights.get(key)) or lo) * k
            local nv, nw = num_stepper(nid, lx, y + h, v, lo * k, hi * k, step, fmt, widest)
            if nv then moblights.set(key, nv / k) end
            if hint then hint_at(lx + nw + 12, hint) end
            h = h + rh + 8
        end
        local function colour_row(l, sid, key, with_match)
            row_label(l)
            local cur = moblights.get(key)
            local r = rh * 0.5 - 3
            local sx, sy = lx, y + h
            local list = {}
            if with_match then list[1] = { 'match', 'Same as the border', nil } end
            for _, pc in ipairs(moblights.RING_PALETTE or {}) do list[#list + 1] = pc end
            for _, pc in ipairs(list) do
                if sx > lx and sx + r * 2 + 6 > x + cw then sx, sy = lx, sy + rh + 4 end
                local mx, my = sx + r + 3, sy + rh * 0.5
                local clicked, hov = hit(sid .. pc[1], sx, sy, r * 2 + 6, rh)
                if pc[3] then
                    dl:AddCircleFilled({ mx, my }, r, col(pc[3], 1), 20)
                else
                    dl:AddCircle({ mx, my }, r - 1, col(HUD.muted), 20, 1.5)
                    dl:AddLine({ mx - r * 0.6, my + r * 0.6 }, { mx + r * 0.6, my - r * 0.6 }, col(HUD.muted), 1.5)
                end
                if cur == pc[1] then
                    dl:AddCircle({ mx, my }, r + 3, col(HUD.text), 20, 2)
                elseif hov then
                    dl:AddCircle({ mx, my }, r + 2.5, col(HUD.text, 0.45), 20, 1.5)
                end
                if hov then imgui.SetTooltip(pc[2]) end
                if clicked then moblights.set(key, pc[1]) end
                sx = sx + r * 2 + 10
            end
            h = (sy - y) + rh + 8
        end
        local function sub_title(l)
            h = h + 4
            text(x, y + h, HUD.accent2, l)
            h = h + lh + 8
        end

        h = h + chip_rows(x, y + h, cw, {
            { '##mr_on', 'Show marker under mobs', on('feet_ring'), HUD.accent, flip('feet_ring') },
            { '##mr_bold', 'Bolder on my target', on('ring_target_bold'), HUD.accent, flip('ring_target_bold') },
        })
        h = h + 10
        seg_row('SHAPE', 'mr_shape', moblights.RING_SHAPES, 'ring_shape')
        local ddesc
        for _, d in ipairs(moblights.RING_STYLES or {}) do
            if d[1] == moblights.get('ring_style') then ddesc = d[3] end
        end
        seg_row('DESIGN', 'mr_style', moblights.RING_STYLES or {}, 'ring_style')
        if ddesc then
            h = h - 4
            if lx + text_w(ddesc) <= x + cw then text(lx, y + h, HUD.faint, ddesc) end
            h = h + lh + 8
        end
        num_row('SIZE', '##mr_size', 'ring_size', 0.25, 4, 0.05, '%.2fx', '4.00x', 'grows with the mob')
        num_row('SPEED', '##mr_speed', 'ring_speed', 0.1, 3, 0.1, '%.1fx', '3.0x', 'moving designs')
        num_row('RANGE', '##mr_range', 'ring_range', 5, 50, 1, '%.0f yalms', nil, 'mobs this close')
        if moblights.marker_world and moblights.marker_world() then
            h = h + chip_rows(x, y + h, cw, {
                { '##mr_walls', 'Walls hide it', on('ring_walls'), HUD.accent, flip('ring_walls') },
            })
            h = h + 8
        end

        sub_title('BORDER')
        h = h + chip_rows(x, y + h, cw, {
            { '##mr_border', 'Show border', on('ring_border'), HUD.accent, flip('ring_border') },
        })
        h = h + 8
        if on('ring_border') then
            num_row('THICKNESS', '##mr_thick', 'ring_thick', 0.4, 3, 0.1, '%.1fx', '3.0x', 'dot size')
            colour_row('COLOUR', '##mr_bc', 'ring_color', false)
            colour_row('NM COLOUR', '##mr_nc', 'ring_nm_color', false)
            colour_row('2ND COLOUR', '##mr_ac', 'ring_accent', false)
        end

        sub_title('FILL')
        h = h + chip_rows(x, y + h, cw, {
            { '##mr_fill', 'Show fill', on('ring_fill'), HUD.accent, flip('ring_fill') },
        })
        h = h + 8
        if on('ring_fill') then
            num_row('OPACITY', '##mr_alpha', 'ring_fill_alpha', 0.05, 0.9, 5, '%.0f%%', '90%', nil, 100)
            colour_row('COLOUR', '##mr_fc', 'ring_fill_color', true)
        end

        -- live preview: a normal mob and an NM
        local px0, py0 = x + w - pv, y + lh + 10
        local ph = 130
        for n, nm in ipairs({ false, true }) do
            local by = py0 + (n - 1) * (ph + 10)
            dl:AddRectFilled({ px0, by }, { px0 + pv, by + ph }, col(HUD.inset), 6)
            dl:AddRect({ px0 + 0.5, by + 0.5 }, { px0 + pv - 0.5, by + ph - 0.5 }, col(HUD.card_line), 6, CORNERS_ALL, 1)
            local mr = 0.5 * (tonumber(moblights.get('ring_size')) or 1) + 0.5
            local ppy = (pv * 0.5 - 12) / (mr * 1.5 + 0.6)
            pcall(moblights.draw_preview, dl, px0 + pv * 0.5, by + ph * 0.5 + 6, ppy, nm)
            local l = nm and 'NM' or 'MOB'
            text(px0 + 8, by + 6, HUD.faint, l)
        end
        return math.max(h - 8, lh + 10 + ph * 2 + 10)
    end)

    panel('ml_mobs', HUD.accent, function(x, y, w)
        local cz = moblights.current_zone()
        if not ml_view.zone then ml_view.zone = moblights.data.zones[cz] and cz or 15 end
        local zone = moblights.data.zones[ml_view.zone]
        local names = {}
        for n in pairs(zone.mobs) do names[#names + 1] = n end
        table.sort(names, function(a, b)
            local na, nb = zone.nms[a] and 1 or 0, zone.nms[b] and 1 or 0
            if na ~= nb then return na < nb end
            return a < b
        end)
        card_title(x, y, w, HUD.accent2, 'MOBS', 'what each one gives', ('%d mobs'):format(#names))
        local h = lh + 10
        local picked, _, sth = seg_tabs('ml_zone', moblights.ZONE_ORDER, ml_view.zone, x, y + h, HUD.accent, true)
        if picked then ml_view.zone = picked end
        h = h + (sth or (lh + 10)) + 10

        -- column headers
        local r = lh * 0.5 + 2
        local cw = math.max(r * 2 + 4, text_w('AMBER')) + 18
        local cx3 = x + w - cw * 0.5
        local cx2, cx1 = cx3 - cw, cx3 - cw * 2
        for _, c in ipairs({ { cx1, 'AZURE', 'azure' }, { cx2, 'RUBY', 'ruby' }, { cx3, 'AMBER', 'amber' } }) do
            text(c[1] - text_w(c[2]) * 0.5, y + h, mlcol(c[3], HUD.muted), c[2])
        end
        text(x, y + h, HUD.muted, 'MONSTER')
        h = h + lh + 6
        T.rule(x, y + h - 3, w)

        local row_h = math.max(lh, r * 2) + 6
        local dl = DL()
        local pw = math.max(r * 2, text_w('16-128') + 10)
        for i, n in ipairs(names) do
            local ry = y + h
            if i % 2 == 0 then dl:AddRectFilled({ x - 6, ry - 1 }, { x + w + 6, ry + row_h - 1 }, col(HUD.track), 4) end
            local nm = zone.nms[n]
            local ty = ry + (row_h - lh) * 0.5 - 1
            text(x, ty, nm and HUD.gold or HUD.text, ml_title_case(n))
            if nm then text(x + text_w(ml_title_case(n)) + 8, ty, HUD.faint, 'NM') end
            local v = zone.mobs[n]
            for k, c in ipairs({ { cx1, 'azure' }, { cx2, 'ruby' }, { cx3, 'amber' } }) do
                local s = tostring(v[k])
                local cc = mlcol(c[2], HUD.text)
                local my = ry + row_h * 0.5 - 1
                if #s > 3 then   -- 16-128: a pill instead of a circle
                    dl:AddRectFilled({ c[1] - pw * 0.5, my - r }, { c[1] + pw * 0.5, my + r }, col(cc), r)
                    local tw = text_w(s)
                    text(c[1] - tw * 0.5, my - lh * 0.5, HUD.text, s)
                elseif s ~= '0' then
                    light_circle(c[1], my, r, cc, s)
                else
                    text(c[1] - text_w('-') * 0.5, my - lh * 0.5, HUD.faint, '-')
                end
            end
            h = h + row_h
        end
        h = h + 10
        local label = 'RESET MOB LIGHT SETTINGS'
        local _, hov = hit('##ml_reset', x, y + h - 3, pill_w(label), lh + 6)
        pill(x, y + h, label, HUD.bad, hov and 0.30 or 0.12)
        if hov then
            imgui.SetTooltip('Put every mob light option back to default')
            if call(imgui.IsMouseClicked, 0) then moblights.reset() end
        end
        return h + lh + 6
    end)
end

end -- mob lights tab

--------------------------------------------------------------------------------
-- Atma & abyssites tab: expansion -> zone sub-tabs
--------------------------------------------------------------------------------

local abyssite_tooltip, atma_tooltip

local GEM_COLOR = {
    ivory = { 0.95, 0.92, 0.82, 1 }, scarlet = { 1.00, 0.36, 0.30, 1 }, jade = { 0.56, 0.86, 0.62, 1 },
    sapphire = { 0.30, 0.50, 1.00, 1 }, indigo = { 0.50, 0.44, 0.92, 1 }, emerald = { 0.16, 0.78, 0.46, 1 },
    azure = { 0.42, 0.76, 1.00, 1 }, crimson = { 0.86, 0.16, 0.28, 1 }, viridian = { 0.26, 0.66, 0.58, 1 },
    vermillion = { 1.00, 0.48, 0.22, 1 }, lunar = { 0.82, 0.86, 1.00, 1 },
}
local function gem_name(gem, group)
    if gem == 'lunar' then return 'Lunar Abyssite' end
    if group == 'Discernment' then return 'Abyssite of Discernment' end
    if group == 'Cosmos' then return 'Abyssite of the Cosmos' end
    local suffix = group == 'Reaper' and 'the Reaper' or group
    return ('%s%s Abyssite of %s'):format(gem:sub(1, 1):upper(), gem:sub(2), suffix)
end

-- What each abyssite does (retail descriptions, FFXIclopedia). Notes mark where
-- the LSB server's code differs or doesn't implement it.
local ABYSSITE_FX = {
    Sojourn      = { 'Visitant time from each traverser stone +3 minutes (+10%).' },
    Celerity     = { 'Traverser stones replenish 4 hours sooner.', 'LSB: 1 hour sooner for each Celerity abyssite.' },
    Avarice      = { 'Hold one more traverser stone.' },
    Confluence   = { 'Veridical Conflux cruor cost -20%.' },
    Expertise    = { 'Martello recast 5 minutes shorter.' },
    Fortune      = { 'Treasure caskets appear more often in Abyssea.' },
    Kismet       = { 'Better luck with blue treasure caskets (EXP).' },
    Prosperity   = { 'Better luck with red treasure caskets.' },
    Destiny      = { 'Better luck with golden treasure caskets.' },
    Acumen       = { 'One fewer correct guess needed to open a casket.' },
    Lenity       = { 'EXP lost when knocked out in Abyssea -10%.' },
    Perspicacity = { 'Gain experience more readily in Abyssea.' },
    Reaper       = { 'Enemies yield 10% more cruor.' },
    Guerdon      = { 'Temporary items when you gain visitant status:' },
    Furtherance  = { 'Cruor Prospector attribute bonuses +10, other enhancements stronger.', 'LSB: +10 to each attribute boost per abyssite.' },
    Merit        = { 'Cruor Prospector HP bonus +10% and MP bonus +5%.', 'LSB: HP +10 / MP +5 per abyssite on those boosts.' },
    Lunar        = { 'One Atma infusion at an Atma Infusionist (two for two, three for three).' },
    Discernment  = { 'Sometimes shows a weakness hint when you weapon skill or cast on an Abyssea NM.' },
    Cosmos       = { 'Primeval Brew costs 200,000 cruor.' },
}
local GUERDON_ITEMS = {
    viridian = 'Lucid Potion I + Lucid Ether I', ivory = 'Catholicon + Dusty Elixir',
    vermillion = "Stalwart's Tonic + Ascetic's Tonic",
}

abyssite_tooltip = function(gem, group, has)
    local lines = { gem_name(gem, group) .. (has and '   [owned]' or '   [missing]'), '' }
    local fx = ABYSSITE_FX[group]
    if fx then
        lines[#lines + 1] = fx[1]
        if group == 'Guerdon' and GUERDON_ITEMS[gem] then lines[#lines + 1] = '  ' .. GUERDON_ITEMS[gem] end
        if fx[2] then lines[#lines + 1] = fx[2] end
    end
    if group ~= 'Lunar' and group ~= 'Discernment' and group ~= 'Cosmos' and group ~= 'Guerdon' then
        lines[#lines + 1] = 'Each colour is a separate abyssite; the effects stack.'
    end
    return table.concat(lines, '\n')
end

local EXPANSIONS = {
    { key = 'vision', label = 'VISION', color = { 0.48, 0.86, 1.00, 1 },
      zones = { { 15, 'Konschtat' }, { 45, 'Tahrongi' }, { 132, 'La Theine' } } },
    { key = 'scars',  label = 'SCARS',  color = { 1.00, 0.52, 0.42, 1 },
      zones = { { 215, 'Attohwa' }, { 216, 'Misareaux' }, { 217, 'Vunkerl' } } },
    { key = 'heroes', label = 'HEROES', color = { 1.00, 0.80, 0.36, 1 },
      zones = { { 218, 'Altepa' }, { 253, 'Uleguerand' }, { 254, 'Grauberg' } } },
}
local ZONE_NAME = {}
for _, e in ipairs(EXPANSIONS) do for _, z in ipairs(e.zones) do ZONE_NAME[z[1]] = z[2] end end

-- Atma names, sources and effects (abyatma.lua: retail values from bg-wiki).
local ATMA_FX = require('abyatma')

atma_tooltip = function(a, has)
    local fx = ATMA_FX[a[1]] or {}
    local lines = { (fx.name or ('Atma: ' .. a[2])) .. (has and '   [owned]' or '   [missing]') }
    if a[3] then
        lines[#lines + 1] = ('From %s  -  Abyssea - %s'):format(a[3], ZONE_NAME[a[4]] or '?')
    elseif fx.src and fx.src ~= '' then
        lines[#lines + 1] = 'From ' .. fx.src
    end
    lines[#lines + 1] = ''
    if #fx > 0 then
        for _, l in ipairs(fx) do lines[#lines + 1] = '  ' .. l end
    else
        lines[#lines + 1] = 'No effect listed.'
    end
    return table.concat(lines, '\n')
end

local ZONE_EXPANSION = {}
for _, e in ipairs(EXPANSIONS) do for _, z in ipairs(e.zones) do ZONE_EXPANSION[z[1]] = e.key end end

ui.atma_group = ui.atma_group or 'vision'
ui.atma_zone = ui.atma_zone or { vision = 15, scars = 215, heroes = 218 }
ui.atma_filter = ui.atma_filter or 'all'
ui.atma_last_zone = ui.atma_last_zone or -1

-- Follow the player into whichever Abyssea zone they enter.
local function follow_zone()
    local z = player_zone()
    if z == ui.atma_last_zone then return end
    ui.atma_last_zone = z
    local g = ZONE_EXPANSION[z]
    if g then
        ui.atma_group = g
        ui.atma_zone[g] = z
    end
end

local function atma_count_where(pred)
    local owned, total = 0, 0
    for _, a in ipairs(ATMA) do
        if pred(a) then
            total = total + 1
            if has_key_item(a[1]) then owned = owned + 1 end
        end
    end
    return owned, total
end

local function count_badge(o, t) return ('%d/%d'):format(o, t) end
local function badge_col(o, t) return (t > 0 and o == t) and HUD.owned or nil end

local function render_atma_list(pred, accent)
    panel('atma_list', accent, function(x, y, w)
        local dl = DL()
        local lh = line_h()
        local list = {}
        for _, a in ipairs(ATMA) do
            if pred(a) then
                local has = has_key_item(a[1])
                if ui.atma_filter == 'all' or (ui.atma_filter == 'owned') == has then
                    list[#list + 1] = { a, has }
                end
            end
        end
        if #list == 0 then
            local msg = ui.atma_filter == 'owned' and 'None owned here yet.' or 'All collected here!'
            text(x, y, ui.atma_filter == 'owned' and HUD.muted or HUD.owned, msg)
            return lh
        end
        local gap = 18
        local need = 0
        for _, item in ipairs(list) do
            local a = item[1]
            need = math.max(need, 16 + text_w(a[2]) + (a[3] and (12 + text_w(a[3])) or 0) + 8)
        end
        local cols = math.max(1, math.min(3, math.floor((w + gap) / (need + gap))))
        local cw = (w - gap * (cols - 1)) / cols
        local rh = lh + 5
        local rows = math.ceil(#list / cols)
        for i, item in ipairs(list) do
            local a, has = item[1], item[2]
            local c = math.floor((i - 1) / rows)
            local r = (i - 1) % rows
            local cx, cy = x + c * (cw + gap), y + r * rh
            if r % 2 == 0 then dl:AddRectFilled({ cx - 4, cy - 2 }, { cx + cw + 4, cy + lh + 2 }, col(HUD.text, 0.025), 4) end
            local _, hov = hit(('##atma%d'):format(a[1]), cx - 4, cy - 2, cw + 8, lh + 4)
            if hov then
                dl:AddRectFilled({ cx - 4, cy - 2 }, { cx + cw + 4, cy + lh + 2 }, col(HUD.sel_fill, 0.55), 4)
                imgui.SetTooltip(atma_tooltip(a, has))
            end
            draw_check(cx + 5, cy + lh * 0.5, 5, has)
            text(cx + 16, cy, has and HUD.text or HUD.muted, a[2])
            if a[3] then
                -- NM name right-aligned; shortened rather than clipped if space is tight.
                local nm = a[3]
                local room = cw - 16 - text_w(a[2]) - 12
                while #nm > 3 and text_w(nm) > room do nm = nm:sub(1, -2) end
                if nm ~= a[3] then nm = nm:sub(1, -2) .. '.' end
                if text_w(nm) <= room then
                    text(cx + cw - text_w(nm), cy, has and HUD.faint or HUD.subtext, nm)
                end
            end
        end
        return rows * rh - 5
    end)
end

local function render_abyssite_grid()
    panel('abyssites', HUD.accent, function(x, y, w)
        local dl = DL()
        local lh = line_h()
        local name_w = 0
        for _, g in ipairs(ABYSSITES) do name_w = math.max(name_w, text_w(g[1])) end
        local gap = 26
        local col_need = name_w + 12 + 9 * 15 + 10 + text_w('0/9')
        local cols = math.max(1, math.min(3, math.floor((w + gap) / (col_need + gap))))
        local cw = (w - gap * (cols - 1)) / cols
        local rh = lh + 6
        local rows = math.ceil(#ABYSSITES / cols)
        for gi, g in ipairs(ABYSSITES) do
            local c = math.floor((gi - 1) / rows)
            local r = (gi - 1) % rows
            local cx, cy = x + c * (cw + gap), y + r * rh
            local owned = 0
            for _, gem in ipairs(g[2]) do if has_key_item(gem[1]) then owned = owned + 1 end end
            local all = owned == #g[2]
            text(cx, cy, all and HUD.owned or (owned > 0 and HUD.text or HUD.muted), g[1])
            local gx = cx + name_w + 12
            for k, gem in ipairs(g[2]) do
                local gc = GEM_COLOR[gem[2]] or HUD.text
                local has = has_key_item(gem[1])
                local dx, dy = gx + (k - 1) * 15 + 5, cy + lh * 0.5
                local _, hov = hit(('##gem%d'):format(gem[1]), dx - 6, dy - 6, 12, 12)
                if has then
                    dl:AddCircleFilled({ dx, dy }, 7, col(gc, 0.16), 16)
                    dl:AddCircleFilled({ dx, dy }, 4.5, col(gc), 16)
                else
                    dl:AddCircle({ dx, dy }, 4.5, col(gc, 0.45), 16, 1.1)
                end
                if hov then
                    dl:AddCircle({ dx, dy }, 7.5, col(HUD.text, 0.8), 16, 1.1)
                    imgui.SetTooltip(abyssite_tooltip(gem[2], g[1], has))
                end
            end
            local cnt = ('%d/%d'):format(owned, #g[2])
            text(gx + 9 * 15 + 8, cy, all and HUD.owned or HUD.faint, cnt)
        end
        return rows * rh - 6
    end)
end

local function render_atma_tab()
    if not has_required_page() then
        local x, y = imgui.GetCursorScreenPos()
        local w = avail_w()
        local lh = line_h()
        local h = lh * 2 + 24
        card_bg(x, y, w, h, HUD.warn, 0.6 + pulse(2) * 0.4)
        dot(x + 16, y + 10 + lh * 0.5, 4, HUD.warn, 0.4 + pulse(2) * 0.6)
        text(x + 28, y + 10, HUD.warn, 'WAITING FOR KEY ITEM DATA')
        text(x + 28, y + 13 + lh, HUD.muted, 'Zone once after loading the addon.')
        advance(w, h)
        return
    end

    follow_zone()
    local exp = nil
    for _, e in ipairs(EXPANSIONS) do if e.key == ui.atma_group then exp = e end end

    band('atma_nav', function(x, y, w)
        -- Level 1: expansions + other + abyssites
        local items = {}
        for _, e in ipairs(EXPANSIONS) do
            local zs = {}
            for _, z in ipairs(e.zones) do zs[z[1]] = true end
            local o, t = atma_count_where(function(a) return zs[a[4]] end)
            items[#items + 1] = { e.key, e.label, count_badge(o, t), badge_col(o, t) }
        end
        local oo, ot = atma_count_where(function(a) return a[4] == 0 end)
        items[#items + 1] = { 'other', 'OTHER', count_badge(oo, ot), badge_col(oo, ot) }
        local ao, at = count_abyssites()
        items[#items + 1] = { 'sites', 'ABYSSITES', count_badge(ao, at), badge_col(ao, at) }

        local picked, _, th = seg_tabs('atma_grp', items, ui.atma_group, x, y, HUD.gold, true)
        if picked then ui.atma_group = picked end
        local row_y = y + th + 6

        -- Level 2: zones (for expansions) + filter, on one row
        local zh = th
        if exp then
            local zitems = {}
            for _, z in ipairs(exp.zones) do
                local o, t = atma_count_where(function(a) return a[4] == z[1] end)
                local here = player_zone() == z[1]
                zitems[#zitems + 1] = { z[1], (here and '> ' or '') .. z[2], count_badge(o, t), badge_col(o, t) }
            end
            local zp
            zp, _, zh = seg_tabs('atma_zone', zitems, ui.atma_zone[exp.key], x, row_y, exp.color, true)
            if zp then ui.atma_zone[exp.key] = zp end
        end
        if ui.atma_group ~= 'sites' then
            local fitems = { { 'all', 'All' }, { 'owned', 'Owned' }, { 'missing', 'Missing' } }
            local fp = seg_tabs('atma_filter', fitems, ui.atma_filter, x + w - seg_width(fitems, true), row_y, HUD.accent, true)
            if fp then ui.atma_filter = fp end
        end
        if exp or ui.atma_group ~= 'sites' then return th + 6 + zh end
        return th
    end)

    -- The group may have just been changed by a click in the strip above, so
    -- look the expansion up again rather than reusing the one from before it.
    exp = nil
    for _, e in ipairs(EXPANSIONS) do if e.key == ui.atma_group then exp = e end end

    if ui.atma_group == 'sites' then
        render_abyssite_grid()
    elseif ui.atma_group == 'other' or exp == nil then
        render_atma_list(function(a) return a[4] == 0 end, HUD.muted)
    else
        local zid = ui.atma_zone[exp.key]
        render_atma_list(function(a) return a[4] == zid end, exp.color)
    end
end

--------------------------------------------------------------------------------
-- Search results: everything that matches the header's search box, grouped.
-- Clicking a result opens it (tab, zone / expansion, Empyrean job / weapon)
-- and clears the search.
--------------------------------------------------------------------------------

local SR = { PER_GROUP = 12, more = {}, icons = require('abyicons') }

function SR.words()
    local q = (state.search[1] or ''):lower()
    local words = {}
    for w in q:gmatch('%S+') do words[#words + 1] = w end
    return words, q:gsub('^%s+', ''):gsub('%s+$', '')
end

function SR.has_all(hay, words)
    for _, w in ipairs(words) do
        if not hay:find(w, 1, true) then return false end
    end
    return true
end

function SR.collect(words)
    local has = SR.has_all
    local page = has_required_page()
    local groups = {}
    local function add(title, rows) if #rows > 0 then groups[#groups + 1] = { title = title, rows = rows } end end
    local function owned_tag(o)
        if not page then return nil, nil end
        return o and 'OWNED' or 'MISSING', o and HUD.owned or HUD.faint
    end

    -- key items + zone bosses
    local kis, bosses = {}, {}
    local boss_of = {}
    for _, b in ipairs(BOSSES) do for _, k in ipairs(b.kis) do boss_of[k] = b end end
    for _, area in ipairs(AREAS) do
        local zone = area.name:gsub('^Abyssea%-', '')
        for _, ki in ipairs(area.kis) do
            local src = KI_SOURCE[ki[1]]
            local b = boss_of[ki[1]]
            local hay = ('%s %s %s %s key item pop'):format(ki[2], type(src) == 'string' and src or '', b and b.name or '', area.name):lower()
            if has(hay, words) then
                local parts = {}
                if type(src) == 'string' then parts[#parts + 1] = 'from ' .. src end
                if b then parts[#parts + 1] = 'pops ' .. b.name end
                parts[#parts + 1] = zone
                local st, sc = owned_tag(has_key_item(ki[1]))
                local exp = area.exp
                kis[#kis + 1] = { label = ki[2], sub = table.concat(parts, '  \194\183  '), status = st, status_col = sc,
                    mark = HUD.accent2, go = function() state.tab = 1; ki_view.exp = exp end }
            end
        end
    end
    for _, b in ipairs(BOSSES) do
        local hay = (b.name .. ' ' .. b.area .. ' boss nm'):lower()
        if has(hay, words) then
            local o = boss_owned(b)
            local exp = 'vision'
            for _, a in ipairs(AREAS) do if a.name == b.area then exp = a.exp end end
            bosses[#bosses + 1] = { label = b.name, sub = b.area .. ('  \194\183  %d/%d pop key items'):format(o, #b.kis),
                status = page and (o == #b.kis and 'READY' or nil) or nil, status_col = HUD.owned, mark = HUD.gold,
                go = function() state.tab = 1; ki_view.exp = exp end }
        end
    end
    add('KEY ITEMS', kis)
    add('ZONE BOSSES', bosses)

    -- staggers
    local stag = {}
    local function to_staggers() state.tab = 2; state.show_all[1] = true end
    for _, r in ipairs(RED) do
        if has(('%s %s %s red stagger elemental ws'):format(r[2], r[1], r[4]):lower(), words) then
            stag[#stag + 1] = { label = r[2], sub = ('Red  \194\183  %s  \194\183  %s'):format(r[1], ELEMENT_LABEL[r[4]] or r[4]),
                mark = (ELEMENT_MARKERS[r[4]] or {}).color or HUD.red, go = to_staggers }
        end
    end
    for _, b in ipairs(BLUE) do
        if has(('%s %s %s blue stagger physical ws'):format(b[3], b[2], b[1]):lower(), words) then
            local now = state.vana_ok and blue_window() == b[1]
            stag[#stag + 1] = { label = b[3], sub = ('Blue  \194\183  %s  \194\183  %s window'):format(b[2], b[1]),
                status = now and 'NOW' or nil, status_col = HUD.blue, mark = HUD.blue, go = to_staggers }
        end
    end
    for _, yd in ipairs(YELLOW) do
        local hay = ('%s %s %s yellow stagger magic spell'):format(yd[1], yd[2], yd[3]):lower()
        if has(hay, words) then
            local spell = nil
            for sp in yd[3]:gmatch('[^,]+') do
                sp = sp:gsub('^%s+', '')
                if not spell and has(sp:lower(), words) then spell = sp end
            end
            local today = state.vana_ok and yd[1] == current_day()
            stag[#stag + 1] = { label = spell or yd[1], sub = ('Yellow  \194\183  %s  \194\183  %s magic'):format(yd[1], yd[2]),
                status = today and 'TODAY' or nil, status_col = HUD.yellow,
                mark = ELEMENT_COLOR[yd[2]] or HUD.yellow, go = to_staggers }
        end
    end
    add('STAGGERS', stag)

    -- atma
    local atma = {}
    for _, a in ipairs(ATMA) do
        local fx = ATMA_FX[a[1]] or {}
        local zone = ZONE_NAME[a[4]] or 'Other'
        local base = ('atma of %s %s %s'):format(a[2], type(a[3]) == 'string' and a[3] or (fx.src or ''), zone):lower()
        local via = nil
        if not has(base, words) then
            for _, l in ipairs(fx) do
                if has(base .. ' ' .. l:lower(), words) then via = l; break end
            end
        end
        if has(base, words) or via then
            local sub = (type(a[3]) == 'string' and ('from ' .. a[3] .. '  \194\183  ') or '') .. zone
            if via then sub = via .. '  \194\183  ' .. zone end
            local st, sc = owned_tag(has_key_item(a[1]))
            local g, z = ZONE_EXPANSION[a[4]], a[4]
            atma[#atma + 1] = { label = 'Atma of ' .. a[2], sub = sub, status = st, status_col = sc, mark = HUD.purple,
                go = function()
                    state.tab = 3
                    ui.atma_filter = 'all'
                    if g then ui.atma_group = g; ui.atma_zone[g] = z else ui.atma_group = 'other' end
                end }
        end
    end
    add('ATMA', atma)

    -- abyssites
    local sites = {}
    for _, grp in ipairs(ABYSSITES) do
        local fx = table.concat(ABYSSITE_FX[grp[1]] or {}, ' ')
        for _, gem in ipairs(grp[2]) do
            local name = gem_name(gem[2], grp[1])
            if has((name .. ' abyssite ' .. grp[1] .. ' ' .. fx):lower(), words) then
                local st, sc = owned_tag(has_key_item(gem[1]))
                sites[#sites + 1] = { label = name, sub = (ABYSSITE_FX[grp[1]] or {})[1], status = st, status_col = sc,
                    mark = GEM_COLOR[gem[2]] or HUD.text,
                    go = function() state.tab = 3; ui.atma_group = 'sites' end }
            end
        end
    end
    add('ABYSSITES', sites)

    -- Empyrean (abyempy.lua)
    local ok, eg = pcall(empy.search, words)
    if ok and eg then
        for _, g in ipairs(eg) do
            for _, r in ipairs(g.rows) do
                local go = r.go
                r.go = function() go(); state.tab = 4 end
            end
            add(g.title, g.rows)
        end
    end
    return groups
end

function SR.render()
    local lh = line_h()
    local words, q = SR.words()
    local x, y = imgui.GetCursorScreenPos()
    local w = avail_w()
    if #q < 2 then
        card_bg(x, y, w, lh + 22, nil)
        text(x + 16, y + 11, HUD.muted, 'Keep typing - at least 2 letters.')
        advance(w, lh + 22)
        return
    end
    local groups = SR.collect(words)
    local total = 0
    for _, g in ipairs(groups) do total = total + #g.rows end

    -- summary line
    text(x + 2, y, HUD.muted, ('%d result%s for '):format(total, total == 1 and '' or 's'))
    text(x + 2 + text_w(('%d result%s for '):format(total, total == 1 and '' or 's')), y, HUD.text, '"' .. q .. '"')
    rtext(x + w - 2, y, HUD.faint, 'click a result to open it')
    advance(w, lh + 2)
    if total == 0 then
        x, y = imgui.GetCursorScreenPos()
        card_bg(x, y, w, lh * 2 + 26, nil)
        text(x + 16, y + 11, HUD.text, 'Nothing found.')
        text(x + 16, y + 15 + lh, HUD.muted, 'Try a key item, NM, atma, abyssite, weapon skill, spell, set, seal or weapon name.')
        advance(w, lh * 2 + 26)
        return
    end

    local rh = math.max(lh + 12, 28)
    local picked = nil
    for gi, g in ipairs(groups) do
        local open = SR.more[g.title]
        local n = open and #g.rows or math.min(#g.rows, SR.PER_GROUP)
        local extra = #g.rows - n
        local hh = lh + 14
        local h = hh + n * rh + (extra > 0 and (lh + 12) or 0) + 8
        x, y = imgui.GetCursorScreenPos()
        card_bg(x, y, w, h, HUD.accent, 0.4)
        local dl = DL()
        text(x + 14, y + 9, HUD.accent, g.title)
        rtext(x + w - 14, y + 9, HUD.faint, tostring(#g.rows))
        dl:AddRectFilled({ x + 10, y + hh }, { x + w - 10, y + hh + 1 }, col(HUD.edge, 0.16))
        local ry = y + hh + 2
        for ri = 1, n do
            local r = g.rows[ri]
            local clicked, hov = hit(('##sr_%d_%d'):format(gi, ri), x + 6, ry, w - 12, rh)
            if hov then
                dl:AddRectFilled({ x + 6, ry }, { x + w - 6, ry + rh }, col(HUD.sel_fill), 5)
                T.chamfer_line(x + 6.5, ry + 0.5, w - 13, rh - 1, 5, col(HUD.accent, 0.8), 1.2)
            end
            local cy = ry + rh * 0.5
            local tx = x + 34
            if not (r.icon and SR.icons.draw(r.icon, x + 12, cy - 10, 20, 1)) then
                diamond(x + 22, cy, 4.5, r.mark or HUD.accent2, true, 0.4)
                tx = x + 34
            else
                tx = x + 40
            end
            local right = x + w - 16
            local sw = 0
            if r.status then
                pill(right - pill_w(r.status), cy - lh * 0.5, r.status, r.status_col or HUD.muted, 0.08)
                sw = pill_w(r.status) + 12
            end
            local lw = math.min(text_w(r.label), (right - sw - tx) * 0.55)
            local label = fit(r.label, lw + 1)
            text(tx, cy - lh * 0.5, hov and HUD.text or HUD.subtext, label)
            if r.sub then
                local sx = tx + text_w(label) + 14
                text(sx, cy - lh * 0.5, HUD.faint, fit(r.sub, right - sw - sx))
            end
            if clicked then picked = r end
            ry = ry + rh
        end
        if extra > 0 then
            local label = ('+ %d more'):format(extra)
            local clicked, hov = hit(('##sr_more_%d'):format(gi), x + 14, ry + 4, text_w(label) + 10, lh + 4)
            text(x + 14, ry + 6, hov and HUD.text or HUD.accent2, label)
            if clicked then SR.more[g.title] = true end
        end
        advance(w, h)
        imgui.Dummy({ 0, 2 })
    end
    if picked then
        picked.go()
        state.search[1] = ''
        SR.more = {}
        save_settings()
    end
end

--------------------------------------------------------------------------------
-- Stagger alert overlay (its own window, centred on screen, click-through)
--------------------------------------------------------------------------------

local function ease_out_back(t)
    local c1, c3 = 1.70158, 2.70158
    return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end

local function render_alerts()
    if #state.alerts == 0 then return end
    local now = os.clock()

    -- Popups only: each alert lives for ALERT_POPUP_TIME, then is gone.
    for i = #state.alerts, 1, -1 do
        if now - state.alerts[i].t0 > ALERT_POPUP_TIME then
            table.remove(state.alerts, i)
        end
    end
    if #state.alerts == 0 then return end

    local io_ok, io = pcall(imgui.GetIO)
    local sw = (io_ok and io and io.DisplaySize and io.DisplaySize.x) or 1920
    local sh = (io_ok and io and io.DisplaySize and io.DisplaySize.y) or 1080

    local ww, wh = 900, 360
    local vp = main_viewport()
    imgui.SetNextWindowPos({ vp[1] + (vp[3] - ww) * 0.5, vp[2] + vp[4] * 0.20 }, ImGuiCond_Always)
    imgui.SetNextWindowSize({ ww, wh }, ImGuiCond_Always)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 })
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0)
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 })

    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoMove,
        ImGuiWindowFlags_NoInputs, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoSavedSettings,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBackground or 0, NO_DOCK)

    place_window({}, ww, wh)
    if imgui.Begin('##abyhub_stagger_alerts', true, flags) then
        local wx, wy = imgui.GetWindowPos()
        local lh = line_h()
        local y = wy

        for _, a in ipairs(state.alerts) do
            local age = now - a.t0
            local c = a.def.color
            local appear = math.min(1, age / 0.22)
            local fade = age > ALERT_POPUP_TIME - 0.7 and math.max(0, (ALERT_POPUP_TIME - age) / 0.7) or 1
            local alpha = math.min(1, appear * 1.3) * fade
            local scale = 2.6 * (0.85 + 0.15 * ease_out_back(appear))

            local label = a.def.label
            local tw = text_w(label) * scale
            local tx, ty = wx + (ww - tw) * 0.5, y

            -- Dark outline for readability, soft coloured glow, then the text.
            for _, o in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 }, { -1, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 } }) do
                text(tx + o[1], ty + o[2], { 0, 0, 0, 0.75 * alpha }, label, scale)
            end
            local glow = (0.25 + pulse(6) * 0.15) * alpha
            for _, o in ipairs({ { -4, 0 }, { 4, 0 }, { 0, -4 }, { 0, 4 } }) do
                text(tx + o[1], ty + o[2], rgba(c, glow * 0.5), label, scale)
            end
            text(tx, ty, rgba(c, alpha), label, scale)

            y = y + lh * scale + 10
        end
    end
    imgui.End()

    imgui.PopStyleColor(1)
    imgui.PopStyleVar(2)
end

-- Standalone floating lights window (toggle with /abylights).
local function lights_width()
    local here, lh, stacked = in_abyssea(), line_h(), state.lights_stacked == true
    local n = 0
    for i = 1, 7 do if not state.lights_hidden[i] then n = n + 1 end end
    local lc = state.lb_cache
    if lc.lw_here == here and lc.lw_lh == lh and lc.lw_stacked == stacked and lc.lw_n == n then return lc.lw end
    lc.lw_here, lc.lw_lh, lc.lw_stacked, lc.lw_n = here, lh, stacked, n
    lc.lw = state.lights_width_calc()
    return lc.lw
end
function state.lights_width_calc()
    local cell = text_w('SILVERY') + text_w('~255') + 14
    local time_w = in_abyssea() and (text_w('TIME') + text_w('~0:00:00') + 16 + 12) or 0
    local n = 0
    for i = 1, 7 do if not state.lights_hidden[i] then n = n + 1 end end
    if state.lights_stacked then
        return 20 + math.max(text_w('TIME') + text_w('~0:00:00') + 24, cell + 40)
    end
    n = math.max(1, n)
    return text_w('LIGHTS') + 22 + 20 + n * cell + (n - 1) * 10 + time_w
end

local render_lights_window -- defined after push_style/pop_style

local push_style, pop_style = T.push_style, T.pop_style

local lights_h = nil   -- lights window content height, measured each frame
local lights_win = {}  -- lights window position (kept on screen)

render_lights_window = function()
    -- Only while you're in an Abyssea zone (and the auto lights bar is on).
    if not state.lights_auto or not in_abyssea() then return end

    push_style()
    local scale = state.lights_scale or 1
    local font_pushed = T.push_font(scale)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 })
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 })
    imgui.PushStyleColor(ImGuiCol_Border, { 0, 0, 0, 0 })
    -- Fixed size from the content (no auto-resize; see the main window).
    local lw = lights_width() * (font_pushed == 'sized' and 1 or scale) + ui.inset * 2
    local lhh = lights_h or (line_h() * 2 + 30)
    imgui.SetNextWindowSize({ lw, lhh }, ImGuiCond_Always)
    place_window(lights_win, lw, lhh)
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoResize,
        ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoFocusOnAppearing,
        ImGuiWindowFlags_NoMove, NO_DOCK)
    undock_next()
    state.lights_open[1] = true
    if imgui.Begin('Abyssea Lights##abyhub_lights', state.lights_open, flags) then
        if font_pushed ~= 'sized' then pcall(imgui.SetWindowFontScale, scale) end
        pcall(imgui.SetScrollX, 0)
        pcall(imgui.SetScrollY, 0)
        local saved_cw, saved_left = ui.cw, ui.left_x
        local _, top = imgui.GetCursorScreenPos()
        T.begin_content(lw)
        render_lights_bar()
        T.end_content()
        local _, bottom = imgui.GetCursorScreenPos()
        lights_h = math.max(20, bottom - top)

        -- Right-click the bar: open abyhub on its LIGHTS tab.
        if call(imgui.IsWindowHovered) and call(imgui.IsMouseClicked, 1) then
            state.tab = 5
            state.visible[1] = true
            save_settings()
        end

        drag_window(lights_win)
        ui.cw, ui.left_x = saved_cw, saved_left
    end
    imgui.End()
    imgui.PopStyleColor(2)
    imgui.PopStyleVar(1)
    T.pop_font(font_pushed)
    pop_style()
end

-- On-screen key item panel: the bosses you ticked on the KEY ITEMS tab, with their
-- pop key items (owned / missing). Untick a boss here or on the tab to remove it.
local AREA_BY_NAME = {}
for _, area in ipairs(AREAS) do AREA_BY_NAME[area.name] = area end

local pins_h = nil    -- panel content height, measured each frame
local pins_win = {}   -- panel position (kept on screen)

-- The on-screen key item panel is drawn every frame (ImGui keeps nothing between frames),
-- but what it shows - which bosses, which rows, owned or not, the labels and the widths -
-- is worked out here and only rebuilt when something changes: a pin or a format option,
-- the text size, or (checked twice a second) the key items you own.
local pins_model = { at = -10, key = nil, sig = nil, list = {}, w = 0, h = 0 }

local function pinned_bosses()
    local m = pins_model
    local key = ('%s|%s|%s|%.2f'):format(tostring(state.pins_compact), tostring(state.pins_hide_owned),
        tostring(state.pins_show_source), line_h())
    local now = os.clock()
    if not state.pins_dirty and key == m.key and now - m.at < 0.5 then return m.list end
    m.at = now
    -- what you own right now, for the pinned bosses only
    local owned_sig, pinned = {}, {}
    for _, boss in ipairs(BOSSES) do
        if state.pinned[boss.name] then
            pinned[#pinned + 1] = boss
            owned_sig[#owned_sig + 1] = boss.name
            for _, id in ipairs(boss.kis) do owned_sig[#owned_sig + 1] = has_key_item(id) and '1' or '0' end
        end
    end
    owned_sig[#owned_sig + 1] = has_required_page() and 'L' or 'N'
    local sig = table.concat(owned_sig, ',')
    if not state.pins_dirty and key == m.key and sig == m.sig then return m.list end
    state.pins_dirty = nil
    m.key, m.sig = key, sig

    local lh = line_h()
    local bs = math.floor(lh * 0.8)
    local w = state.pins_compact and 120 or 180
    local list = {}
    for _, boss in ipairs(pinned) do
        local area = AREA_BY_NAME[boss.area]
        local e = { boss = boss, owned = boss_owned(boss), rows = {} }
        e.ready = e.owned == #boss.kis
        e.count = ('%d/%d'):format(e.owned, #boss.kis)
        w = math.max(w, text_w(boss.name) + 16 + pill_w('READY') + 8 + bs)
        if not state.pins_compact then
            for _, id in ipairs(boss.kis) do
                local has = has_key_item(id)
                if not (state.pins_hide_owned and has) then
                    local name = area and get_ki_name(area, id) or ('KI ' .. id)
                    local src = (state.pins_show_source and KI_SOURCE[id]) and ('  -  ' .. KI_SOURCE[id]) or nil
                    local r = { id = id, has = has, name = name, src = src, name_w = text_w(name),
                                tip = ('%s   [%s]\nDropped by %s'):format(name, has and 'owned' or 'missing', KI_SOURCE[id] or '?') }
                    e.rows[#e.rows + 1] = r
                    w = math.max(w, 18 + r.name_w + (src and text_w(src) or 0))
                end
            end
        end
        list[#list + 1] = e
    end
    local h = 9
    if not has_required_page() then h = h + lh + 6 end
    for _, e in ipairs(list) do
        h = h + (lh + 6) + #e.rows * (lh + 2) + (state.pins_compact and 0 or 7)
    end
    m.list, m.w, m.h = list, w + 20, h
    return list
end

local function pins_width(list)
    return pins_model.w
end

local function render_pins_panel(list)
    local dl = DL()
    local lh = line_h()
    local x, y = imgui.GetCursorScreenPos()
    local w = avail_w()
    local h = pins_model.h
    card_bg(x, y, w, h, HUD.accent, 0.5)

    local px, py, pw = x + 10, y + 9, w - 20
    if not has_required_page() then
        text(px, py, HUD.warn, 'Zone once to load key items')
        py = py + lh + 6
    end
    local bs = math.floor(lh * 0.8)
    for _, e in ipairs(list) do
        local boss = e.boss
        text(px, py, e.ready and HUD.gold or HUD.text, boss.name)
        local bx = px + pw - bs
        if pin_box('##spin_' .. boss.name, bx, py + (lh - bs) * 0.5, bs, true) then toggle_pin(boss) end
        local rx = bx - 8
        if e.ready then
            pill(rx - pill_w('READY'), py, 'READY', HUD.gold, 0.18)
        else
            text(rx - text_w(e.count), py, e.owned > 0 and HUD.subtext or HUD.faint, e.count)
        end
        py = py + lh + 6
        for _, r in ipairs(e.rows) do
            local _, hov = hit(('##spki%d'):format(r.id), px - 4, py - 1, pw + 8, lh + 2)
            if hov then
                dl:AddRectFilled({ px - 4, py - 1 }, { px + pw + 4, py + lh + 1 }, col(HUD.sel_fill, 0.55), 4)
                imgui.SetTooltip(r.tip)
            end
            draw_check(px + 6, py + lh * 0.5, math.max(4, lh * 0.3), r.has)
            text(px + 18, py, r.has and HUD.owned or HUD.muted, r.name)
            if r.src then text(px + 18 + r.name_w, py, HUD.faint, r.src) end
            py = py + lh + 2
        end
        if not state.pins_compact then py = py + 7 end
    end
    advance(w, h)
end

-- NM TREE tab (abynmtree.lua)
TAB_FN.nmtree = require('abynmtree')({
    T = T, state = state, BOSSES = BOSSES, AREAS = AREAS, KI_SOURCE = KI_SOURCE, KI_EXPANSIONS = KI_EXPANSIONS,
    AREA_BY_NAME = AREA_BY_NAME, boss_owned = boss_owned, has_key_item = has_key_item, get_ki_name = get_ki_name,
    draw_check = draw_check, pin_box = pin_box, toggle_pin = toggle_pin, count_owned = count_owned,
    ki_follow_zone = ki_follow_zone, ki_view = ki_view,
}).render

-- On-screen stagger panel + the tick boxes on the STAGGERS tab (abystagpins.lua)
state.stagpins = require('abystagpins')({
    imgui = imgui, bit = bit, T = T, state = state, RED = RED, BLUE = BLUE, YELLOW = YELLOW,
    ELEMENT_COLOR = ELEMENT_COLOR, ELEMENT_LABEL = ELEMENT_LABEL, weekdays = weekdays,
    blue_window = blue_window, in_abyssea = in_abyssea, save_settings = save_settings,
    pin_box = pin_box, scale_stepper = scale_stepper, scale_stepper_w = scale_stepper_w,
    push_style = push_style, pop_style = pop_style, main_viewport = main_viewport,
    place_window = place_window, drag_window = drag_window, undock_next = undock_next,
    NO_DOCK = NO_DOCK, call = call,
})

-- MOB WATCH tab + its pop-out (abymobwatch.lua; was the mobwatch addon)
state.mobwatch = require('abymobwatch')({
    imgui = imgui, bit = bit, T = T, state = state, in_abyssea = in_abyssea, save_settings = save_settings,
    chip_rows = chip_rows, scale_stepper = scale_stepper, scale_stepper_w = scale_stepper_w, num_stepper = state.num_stepper,
    push_style = push_style, pop_style = pop_style, main_viewport = main_viewport,
    place_window = place_window, drag_window = drag_window, undock_next = undock_next,
    NO_DOCK = NO_DOCK, call = call, msg = msg,
})


local function render_pins_window()
    local list = pinned_bosses()
    if #list == 0 then return end
    if state.pins_only_aby and not in_abyssea() then return end

    push_style()
    local scale = state.pins_scale or 1
    local font_pushed = T.push_font(scale)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 })
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0, 0, 0, 0 })
    imgui.PushStyleColor(ImGuiCol_Border, { 0, 0, 0, 0 })
    local pw = pins_width(list) * (font_pushed == 'sized' and 1 or scale) + ui.inset * 2
    local ph = pins_h or (line_h() * 4 + 30)
    imgui.SetNextWindowSize({ pw, ph }, ImGuiCond_Always)
    if not pins_win.pos then   -- first time: left side of the screen, below the top
        local vp = main_viewport()
        pins_win.pos = { vp[1] + 20, vp[2] + vp[4] * 0.25 }
    end
    place_window(pins_win, pw, ph)
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoResize,
        ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoFocusOnAppearing,
        ImGuiWindowFlags_NoMove, NO_DOCK)
    undock_next()
    pins_win.open = pins_win.open or { true }
    pins_win.open[1] = true
    if imgui.Begin('Abyssea Key Items##abyhub_pins', pins_win.open, flags) then
        if font_pushed ~= 'sized' then pcall(imgui.SetWindowFontScale, scale) end
        pcall(imgui.SetScrollX, 0)
        pcall(imgui.SetScrollY, 0)
        local saved_cw, saved_left = ui.cw, ui.left_x
        local _, top = imgui.GetCursorScreenPos()
        T.begin_content(pw)
        render_pins_panel(list)
        T.end_content()
        local _, bottom = imgui.GetCursorScreenPos()
        pins_h = math.max(20, bottom - top)
        -- Right-click the panel: open abyhub on its KEY ITEMS tab.
        if call(imgui.IsWindowHovered) and call(imgui.IsMouseClicked, 1) then
            state.tab = 1
            state.visible[1] = true
            save_settings()
        end
        drag_window(pins_win)
        ui.cw, ui.left_x = saved_cw, saved_left
    end
    imgui.End()
    imgui.PopStyleColor(2)
    imgui.PopStyleVar(1)
    T.pop_font(font_pushed)
    pop_style()
end

-- Visitant status doesn't survive leaving Abyssea, so forget the old timer when
-- you come back in from outside.
local visitant_last_zone = nil
local function track_visitant_zone()
    local z = player_zone()
    if z == 0 then return end
    if visitant_last_zone ~= nil and z ~= visitant_last_zone
        and ABYSSEA_ZONES[z] ~= nil and ABYSSEA_ZONES[visitant_last_zone] == nil then
        state.visitant_end = nil
        state.visitant_exact = false
    end
    visitant_last_zone = z
end

-- Main window size bookkeeping (see the present callback).
local win = { content_h = nil, reset = false }

ashita.events.register('unload', 'abyhub_unload_cb', function()
    flush_lights(true)
end)

ashita.events.register('d3d_present', 'abyhub_present_cb', function()
    flush_lights(false)
    track_visitant_zone()
    update_vana_time()
    update_target()
    update_target_id()
    load_lights()
    load_ki_cache()
    render_alerts()
    render_lights_window()
    render_pins_window()
    state.stagpins.render_window()
    state.mobwatch.render_window()

    if not state.visible[1] then return end

    push_style()
    local font_pushed = T.push_font(state.ui_scale)

    -- The header's < 100% > stepper changed the scale: the window grows / shrinks with it.
    if state.rescale and win.size then
        win.size = { win.size[1] * state.rescale, win.size[2] * state.rescale }
        win.set_size = true
    end
    state.rescale = nil

    -- Size: you can resize the window (bottom-right corner). It starts at a size that
    -- fits the content (or the size you left it at), can't go below the width the
    -- layout needs, and can't be stretched past the game window's edges.
    local io_ok, io = pcall(imgui.GetIO)
    local sh = (io_ok and io and io.DisplaySize and io.DisplaySize.y) or 1080
    local PAD_X, PAD_Y, SCROLL_W = 14, 12, 12
    local min_cw = content_width() + ui.inset * 2
    local min_w = min_cw + PAD_X * 2 + SCROLL_W
    local fit_w = math.max(min_cw, (ui.header_need or 0) + ui.inset * 2,
        (state.tab or 1) == 1 and ki_three_col_w() + ui.inset * 2 or 0) + PAD_X * 2
    local fit_h = math.min((win.content_h or 300) + PAD_Y * 2, math.floor(sh * 0.85))
    if win_reset_request then win.reset, win_reset_request = true, false end
    local vp = main_viewport()
    if win.reset or not win.size then
        -- first open (or /aby reset): saved size, else fit the content. Fitting runs
        -- for a few frames, because the content is only measured once it's drawn.
        local sz = (not win.reset) and state.win_size or nil
        win.size = sz and { sz[1], sz[2] } or { fit_w, fit_h }
        win.fit_frames = sz and 0 or 3
        win.set_size = true
    elseif (win.fit_frames or 0) > 0 then
        win.fit_frames = win.fit_frames - 1
        win.size = { fit_w, fit_h }
        win.set_size = true
    end
    if win.reset then
        win.pos = { vp[1] + (vp[3] - win.size[1]) * 0.5, vp[2] + (vp[4] - win.size[2]) * 0.5 }
        win.reset, win.drag = false, nil
    end
    -- room left to the right / below the window, so a resize can't cross the edge
    local px, py = (win.pos or { vp[1], vp[2] })[1], (win.pos or { vp[1], vp[2] })[2]
    local max_w = math.max(min_w, vp[1] + vp[3] - px)
    local max_h = math.max(160, vp[2] + vp[4] - py)
    if type(imgui.SetNextWindowSizeConstraints) == 'function' then
        imgui.SetNextWindowSizeConstraints({ math.min(min_w, max_w), 160 }, { max_w, max_h })
    end
    if win.set_size then
        imgui.SetNextWindowSize({ math.min(win.size[1], max_w), math.min(win.size[2], max_h) }, ImGuiCond_Always)
        win.set_size = false
    end
    place_window(win, win.size[1], win.size[2])
    -- Scroll range = exactly what was drawn last frame, so scrolling stops at the
    -- last panel instead of running on into empty space.
    if win.content_h and type(imgui.SetNextWindowContentSize) == 'function' then
        imgui.SetNextWindowContentSize({ 0, win.content_h })
    end

    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse,
        ImGuiWindowFlags_NoMove, NO_DOCK)
    undock_next()
    if imgui.Begin('Abyssea Toolkit##abyhub_combined', state.visible, flags) then
        -- Window scale: the font was pushed at that size, or (older ImGui / no Segoe UI) scale the window's text.
        if font_pushed ~= 'sized' then pcall(imgui.SetWindowFontScale, state.ui_scale or 1) end
        pcall(imgui.SetScrollX, 0)      -- never scroll sideways
        local _, top = imgui.GetCursorScreenPos()
        -- current size (after any resize this frame); remember it
        local ww, wh = imgui.GetWindowSize()
        if tonumber(ww) and tonumber(wh) then
            if (win.fit_frames or 0) == 0 and (not state.win_size or math.abs(state.win_size[1] - ww) > 0.5 or math.abs(state.win_size[2] - wh) > 0.5) then
                state.win_size = { math.floor(ww), math.floor(wh) }
                win.size = { ww, wh }
                win.size_dirty = os.clock()
            end
        end
        if win.size_dirty and os.clock() - win.size_dirty > 1.0 and not call(imgui.IsMouseDown, 0) then
            win.size_dirty = nil
            save_settings()
        end
        -- content fills the window width (never narrower than the layout needs)
        local scrolling = (win.content_h or 0) > (tonumber(wh) or 0) - PAD_Y * 2
        local cw = math.max(min_cw, (tonumber(ww) or fit_w) - PAD_X * 2 - (scrolling and SCROLL_W or 0))
        T.draw_window_frame()
        T.begin_content(cw)
        render_header()
        if (state.search[1] or ''):find('%S') then
            SR.render()
        elseif state.tab == 1 then
            render_key_items()
        elseif state.tab == 3 then
            render_atma_tab()
        elseif state.tab == 4 then
            empy.tick()
            empy.render()
        elseif state.tab == 5 then
            render_lights_tab()
        elseif state.tab == 6 then
            TAB_FN.moblights()
        elseif state.tab == 7 then
            TAB_FN.nmtree()
        elseif state.tab == 8 then
            state.mobwatch.render_tab()
        else
            render_staggers()
        end
        T.end_content()
        local _, bottom = imgui.GetCursorScreenPos()
        win.content_h = math.max(60, bottom - top)
        -- Never scroll further than the content: the last panel can sit at the
        -- bottom edge, but there's no empty space below it.
        local view_h = (tonumber(wh) or 0) - PAD_Y * 2
        local max_scroll = math.max(0, win.content_h - view_h)
        local sy = tonumber(call(imgui.GetScrollY)) or 0
        if sy > max_scroll + 0.5 then pcall(imgui.SetScrollY, max_scroll) end
        if win_debug_request then
            win_debug_request = false
            msg(('window %dx%d, content %d, scroll %d / imgui max %s, our max %d'):format(
                tonumber(ww) or -1, tonumber(wh) or -1, win.content_h, sy,
                tostring(call(imgui.GetScrollMaxY)), max_scroll))
        end
        drag_window(win)
    end

    imgui.End()
    T.pop_font(font_pushed)
    pop_style()
end)

ashita.events.register('load', 'abyhub_load_cb', function()
    T.load_font()
    init_vana_time()
    load_settings()
    empy.load()
    print(chat.header(addon.name):append(chat.success(
        ('v%s loaded - Abyssea + Empyrean toolkit. /aby to open, /aby help for commands.'):format(addon.version)
    )))
end)
