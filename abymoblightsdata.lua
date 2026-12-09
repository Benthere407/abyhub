--[[
    abylights - per-mob Abyssea light data for CatsEyeXI.

    CatsEyeXI currently has only Vision of Abyssea open (Konschtat, La Theine,
    Tahrongi). Its Abyssea page lists no light changes from retail, so the
    Azure / Ruby / Amber values below are the per-monster values from the
    bg-wiki "Abyssea Lights" zone tables.

    Each mob entry is { azure, ruby, amber }. A string such as '16-128' means
    the amount varies (Ephemeral mobs and the roaming Avatar NMs).

    How each light is earned (by the killing blow):
      Pearlescent : melee hit or damage-over-time kill. Normal mobs: chance of 5.
                    NMs: guaranteed, twice the normal amount (10).
      Azure       : magic (spell) kill
      Ruby        : physical weapon skill kill
      Amber       : magical (elemental) weapon skill kill
      Ebon        : defeating NMs
      Golden / Silvery : only from Red Sturdy Pyxis, never from a kill.
--]]

local data = {};

data.caps = { pearl = 230, azure = 255, ruby = 255, amber = 255, ebon = 200, golden = 200, silvery = 200 };

data.pearl_normal = 5;
data.pearl_nm     = 10;

-- zone id -> { name, mobs = { [lowercase name] = { az, ru, am } }, nms = { [lowercase name] = true } }
data.zones = {
    [15] = {
        name = 'Abyssea - Konschtat',
        mobs = {
            ["ab'xzomit"]              = { 8, 16, 8 },
            ['cryptonberry occultist'] = { 16, 16, 16 },
            ['dapifer imp']            = { 16, 16, 8 },
            ['deep eye']               = { 8, 8, 8 },
            ['dybbuk']                 = { 8, 8, 8 },
            ['gneiss leech']           = { 8, 8, 8 },
            ['gunge slug']             = { 8, 16, 8 },
            ['hoary ragwort']          = { 8, 8, 8 },
            ['highland rafflesia']     = { 8, 16, 8 },
            ['highland treant']        = { 8, 8, 16 },
            ['ley clionid']            = { 8, 8, 8 },
            ['licorice']               = { 8, 8, 16 },
            ['mesa wivre']             = { 16, 8, 8 },
            ['morboling']              = { 16, 8, 16 },
            ['qaitu']                  = { 16, 16, 8 },
            ['razorback']              = { 8, 8, 8 },
            ['shadow funguar']         = { 8, 8, 8 },
            ['shadow lizard']          = { 8, 8, 0 },
            ['sods limule']            = { 8, 8, 8 },
            ['tonberry bedeviler']     = { 16, 8, 16 },
            ['trotting sapling']       = { 8, 0, 8 },
            ['viridis wyvern']         = { 8, 16, 16 },
            ['ypotryll']               = { 8, 16, 8 },
            ['ephemeral clionid']      = { '16-128', 16, 16 },
            ['ephemeral limule']       = { 16, '16-128', 16 },
            ['pavan']                  = { 16, 16, '16-128' },
        },
        nms = {
            'Alkonost', 'Arimaspi', 'Ashtaerh the Gallvexed', 'Bakka', 'Balaur', 'Bloodeye Vileberry', 'Bloodguzzler',
            'Bombadeel', 'Clingy Clare', 'Eccentric Eve', 'Fear Gorta', 'Fistule', 'Gangly Gean', 'Guimauve',
            'Keratyrannos', 'Kukulkan', 'Raskovnik', 'Tonberry Lieje', 'Depths Digester', 'Hadal Satiator', 'Hexenpilz',
            'Khalamari', 'Lentor', 'Meanderer', 'Pavan', 'Sarcophilus', 'Siranpa-Kamuy', 'Turul',
        },
    },

    [132] = {
        name = 'Abyssea - La Theine',
        mobs = {
            ['angler tiger']       = { 8, 8, 8 },
            ['bathyal gigas']      = { 8, 8, 8 },
            ['black merino']       = { 8, 8, 8 },
            ['brae opo-opo']       = { 8, 8, 8 },
            ['cankercap']          = { 8, 8, 8 },
            ['crapaudy']           = { 8, 8, 8 },
            ['crepuscule puk']     = { 8, 8, 8 },
            ['demersal gigas']     = { 8, 8, 8 },
            ['farfadet']           = { 8, 8, 8 },
            ['geier']              = { 8, 8, 8 },
            ['gigadaphnia']        = { 8, 8, 8 },
            ['great wasp']         = { 8, 8, 8 },
            ['hadal gigas']        = { 8, 8, 8 },
            ['hammering ram']      = { 8, 8, 8 },
            ['irate sheep']        = { 8, 8, 8 },
            ['luison']             = { 8, 8, 8 },
            ['pasture funguar']    = { 8, 8, 8 },
            ['plateau glider']     = { 8, 8, 8 },
            ['plateau hare']       = { 8, 8, 8 },
            ['poroggo seducteur']  = { 8, 8, 8 },
            ['psychopomp']         = { 8, 8, 8 },
            ['rock grinder']       = { 8, 8, 8 },
            ['sentinel crab']      = { 8, 8, 8 },
            ['veld clionid']       = { 8, 8, 8 },
            ['ephemeral clionid']  = { '16-128', 16, 16 },
            ['ephemeral limule']   = { 16, '16-128', 16 },
            ['akash']              = { 16, 16, '16-128' },
        },
        nms = {
            'Adamastor', 'Akash', 'Baba Yaga', 'Briareus', 'Carabosse', 'Chasmic Hornet', 'Dozing Dorian', 'Grandgousier',
            'Hadhayosh', 'Irrlicht', 'Karkinos', 'Keesha Poppo', 'Mangy-tailed Marvin', 'Meditator', 'La Theine Liege',
            'Lugarhoo', 'Megantereon', 'Megamaw Mikey', 'Nahn', 'Nguruvilu', 'Ovni', 'Pantagruel', 'Piasa',
            'Poroggo Dom Juan', 'Ruminator', 'Toppling Tuber', 'Brooder', 'Trudging Thomas',
        },
    },

    [45] = {
        name = 'Abyssea - Tahrongi',
        mobs = {
            ['beholder']           = { 8, 0, 0 },
            ['canyon eft']         = { 8, 0, 0 },
            ['canyon scorpion']    = { 8, 8, 0 },
            ['gully clionid']      = { 8, 0, 8 },
            ['blood bat']          = { 8, 0, 0 },
            ['bog body']           = { 8, 8, 0 },
            ['caoineag']           = { 8, 0, 0 },
            ['cluckatrice']        = { 8, 0, 0 },
            ['hieracosphinx']      = { 8, 8, 0 },
            ['gulch limule']       = { 8, 0, 0 },
            ['jaguarundi']         = { 8, 0, 0 },
            ['lamenter']           = { 8, 0, 0 },
            ['naul']               = { 8, 8, 8 },
            ['nematocera']         = { 8, 8, 0 },
            ['pachypodium']        = { 8, 0, 0 },
            ['thalassinon']        = { 8, 8, 8 },
            ['vermes carnium']     = { 8, 8, 8 },
            ['wiederganger']       = { 8, 8, 0 },
            ['ephemeral clionid']  = { '16-128', 16, 16 },
            ['ephemeral limule']   = { 16, '16-128', 16 },
            ['bhumi']              = { 16, 16, '16-128' },
        },
        nms = {
            'Abas', 'Adze', 'Alectryon', 'Bhumi', 'Cannered Noz', 'Chloris', 'Chukwa', 'Cuelebre', 'Glavoid', 'Halimede',
            'Hedetet', 'Hungerer', 'Iratham', 'Lachrymater', 'Lacovie', 'Manananggal', 'Mictlantecuhtli', 'Minhocao',
            'Muscaliet', 'Myrmecoleon', 'Ophanim', 'Quetzalli', 'Rubicund Adenium', 'Tefenet', 'Treble Noctules',
            'Usurper', 'Vetehinen', 'Yearner',
        },
    },
};

-- Turn NM name lists into lowercase lookup sets.
for _, z in pairs(data.zones) do
    local set = {};
    for _, n in ipairs(z.nms) do set[n:lower()] = true; end
    z.nms = set;
end

return data;
