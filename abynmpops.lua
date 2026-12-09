--[[
    How each Abyssea NM is spawned, for abyhub's NM TREE tab.
    Source: LandSandBoat (base branch) zones' npcs/qm_*.lua, data/zones/<zone>/mobs.yaml,
    scripts/globals/abyssea.lua; cross-checked with bg-wiki.

    [nm name] = {
        kind     = 'trade'  (traded to its ???), 'timed' (roams / respawns, no ???),
                   'lottery' (placeholder lottery), 'fished'
        pop      = { 'Trade item', ... }                 -- trade NMs
        from     = { ['Trade item'] = 'what drops it' }  -- normal mobs in the same zone
        from_nm  = { ['Trade item'] = 'NM name' }        -- dropped by another trade NM (shown nested)
        note     = 'extra line'
    }
--]]
return {
    ---------------------------------------------------------------- Abyssea-Konschtat
    ['Alkonost']     = { kind = 'trade', pop = { 'Giant Bugard Tusk' },   from = { ['Giant Bugard Tusk'] = 'Ypotryll (bugard)' } },
    ['Arimaspi']     = { kind = 'trade', pop = { 'Clouded Lens' },        from = { ['Clouded Lens'] = 'Deep Eye (ahriman)' } },
    ['Keratyrannos'] = { kind = 'trade', pop = { 'Armored Dragonhorn' },  from = { ['Armored Dragonhorn'] = 'Mesa Wivre (wivre)' } },
    ['Clingy Clare'] = { kind = 'trade', pop = { 'Tiny Morbol Vine' },    from = { ['Tiny Morbol Vine'] = 'Morboling (morbol)' } },
    ['Gangly Gean']    = { kind = 'timed' },
    ['Raskovnik']      = { kind = 'timed' },
    ['Fistule']        = { kind = 'timed', note = 'needs Bloodguzzler, Guimauve or Lentor nearby to absorb' },
    ['Tonberry Lieje'] = { kind = 'lottery' },
    -- trade NMs that drop no pop key item
    ['Bloodguzzler'] = { kind = 'trade', pop = { 'Vial of Eft Blood' },   from = { ['Vial of Eft Blood'] = 'Gneiss Leech (leech)' } },
    ['Lentor']       = { kind = 'trade', pop = { 'Giant Slug Eyestalk' }, from = { ['Giant Slug Eyestalk'] = 'Gunge Slug (slug)' } },

    ---------------------------------------------------------------- Abyssea-Tahrongi
    ['Ophanim'] = { kind = 'trade', pop = { 'Shriveled Wing', 'Tarnished Pincer', 'Bloodshot Hecteye' },
        from    = { ['Bloodshot Hecteye'] = 'Beholder (hecteyes)' },
        from_nm = { ['Shriveled Wing'] = 'Halimede', ['Tarnished Pincer'] = 'Vetehinen' } },
    ['Treble Noctules'] = { kind = 'trade', pop = { 'Bloody Fang', 'Exorcised Skull' },
        from    = { ['Bloody Fang'] = 'Blood Bat (bat)' },
        from_nm = { ['Exorcised Skull'] = 'Cannered Noz' } },
    ['Hedetet'] = { kind = 'trade', pop = { 'Venomous Scorpion Stinger', 'Clump of Acidic Humus' },
        from    = { ['Venomous Scorpion Stinger'] = 'Canyon Scorpion (scorpion)' },
        from_nm = { ['Clump of Acidic Humus'] = 'Gancanagh' } },
    ['Alectryon'] = { kind = 'trade', pop = { 'Chunk of Cockatrice Tailmeat', 'Quivering Eft Egg' },
        from    = { ['Chunk of Cockatrice Tailmeat'] = 'Cluckatrice (cockatrice)' },
        from_nm = { ['Quivering Eft Egg'] = 'Abas' } },
    ['Muscaliet'] = { kind = 'trade', pop = { 'Resilient Mane', 'Smooth Whisker' },
        from    = { ['Resilient Mane'] = 'Hieracosphinx (manticore)' },
        from_nm = { ['Smooth Whisker'] = 'Tefenet' } },
    ['Adze']     = { kind = 'timed' },
    ['Minhocao'] = { kind = 'timed' },
    ['Chukwa']   = { kind = 'timed' },
    -- sub-pop NMs: their drops feed the NMs above
    ['Halimede']     = { kind = 'trade', pop = { 'High-Quality Clionid Wing' },  from = { ['High-Quality Clionid Wing'] = 'Gully Clionid (clionid)' } },
    ['Vetehinen']    = { kind = 'trade', pop = { 'High-Quality Limule Pincer' }, from = { ['High-Quality Limule Pincer'] = 'Gulch Limule (limule)' } },
    ['Cannered Noz'] = { kind = 'trade', pop = { 'Baleful Skull' },              from = { ['Baleful Skull'] = 'Caoineag (corpselight)' } },
    ['Gancanagh']    = { kind = 'trade', pop = { 'Clump of Alkaline Humus' },    from = { ['Clump of Alkaline Humus'] = 'Pachypodium' } },
    ['Abas']         = { kind = 'trade', pop = { 'Eft Egg' },                    from = { ['Eft Egg'] = 'Canyon Eft (eft)' } },
    ['Tefenet']      = { kind = 'trade', pop = { 'Shocking Whisker' },           from = { ['Shocking Whisker'] = 'Jaguarundi (coeurl)' } },

    ---------------------------------------------------------------- Abyssea-La Theine
    ['Trudging Thomas'] = { kind = 'trade', pop = { 'Raw Mutton Chop' },             from = { ['Raw Mutton Chop'] = 'Hammering Ram (ram)' } },
    ['Megantereon']     = { kind = 'trade', pop = { 'Gargantuan Black Tiger Fang' }, from = { ['Gargantuan Black Tiger Fang'] = 'Angler Tiger (tiger)' } },
    ['Adamastor']       = { kind = 'trade', pop = { 'Trophy Shield' },               from = { ['Trophy Shield'] = 'Bathyal Gigas (gigas)' } },
    ['Pantagruel']      = { kind = 'trade', pop = { 'Oversized Sock' },              from = { ['Oversized Sock'] = 'Hadal Gigas (gigas)' } },
    ['Grandgousier']    = { kind = 'trade', pop = { 'Massive Armband' },             from = { ['Massive Armband'] = 'Demersal Gigas (gigas)' } },
    ['La Theine Liege'] = { kind = 'trade', pop = { 'Transparent Insect Wing' },     from = { ['Transparent Insect Wing'] = 'Plateau Glider (fly)' } },
    ['Baba Yaga']       = { kind = 'trade', pop = { 'Piceous Scale' },               from = { ['Piceous Scale'] = 'Farfadet (pixie)' } },
    ['Nahn']            = { kind = 'fished', note = 'its key item is used to fish up Karkinos' },
}
