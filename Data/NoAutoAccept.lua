-- Quests Marching Orders never auto accepts: escorts and events that start the moment you accept,
-- so the player gets a chance to eat, drink and get ready first. Route steps that mention
-- an escort are caught too (see Route.AcceptByHand), which covers quests new to Forever.
-- List from Questie (github.com/Questie/Questie, Modules/Auto/DisallowedIDs.lua), GPL-3.0.
local _, ns = ...

ns.NoAutoAccept = {
	[155] = true, -- The Defias Traitor (The Defias Brotherhood)
	[219] = true, -- Corporal Keeshan (Missing In Action)
	[309] = true, -- Miran (Protecting the Shipment)
	[349] = true, -- Stranglethorn Fever (Consumes items)
	[434] = true, -- Tyrion (The Attack!)
	[435] = true, -- Deathstalker Erland (Escorting Erland)
	[648] = true, -- Homing Robot OOX-17/TN (Rescue OOX-17/TN!)
	[660] = true, -- Kinelory (Hints of a New Plague?)
	[665] = true, -- Professor Phizzlethorpe (Sunken Treasure)
	[667] = true, -- Shakes O'Breen (Death From Below)
	[731] = true, -- Prospector Remtravel (The Absent Minded Prospector)
	[836] = true, -- Homing Robot OOX-09/HL (Rescue OOX-09/HL!)
	[863] = true, -- Wizzlecrank's Shredder (The Escape)
	[898] = true, -- Gilthares Firebough (Free From the Hold)
	[938] = true, -- Mist (Mist)
	[945] = true, -- Therylune (Therylune's Escape)
	[976] = true, -- Feero Ironhand (Supplies to Auberdine)
	[994] = true, -- Volcor (Escape Through Force)
	[995] = true, -- Volcor (Escape Through Stealth)
	[1144] = true, -- Willix the Importer (Willix the Importer)
	[1120] = true, -- Get the Gnomes Drunk
	[1121] = true, -- Get the Goblins Drunk
	[1222] = true, -- Stinky Ignatz (Stinky's Escape)
	[1270] = true, -- Stinky Ignatz (Stinky's Escape)
	[1273] = true, -- Ogron (Questioning Reethe)
	[1324] = true, -- Private Hendel (The Missing Diplomat)
	[1393] = true, -- Galen Goodward (Galen's Escape)
	[1440] = true, -- Dalinda Malem (Return to Vahlarriel)
	[1560] = true, -- Tooga (Tooga's Quest)
	[2742] = true, -- Rin'ji (Rin'ji is Trapped!)
	[2767] = true, -- Homing Robot OOX-22/FE (Rescue OOX-22/FE!)
	[2845] = true, -- Shay Leafrunner (Wandering Shay)
	[2904] = true, -- Kernobee (A Fine Mess)
	[3367] = true, -- Dorius Stonetender (Suntara Stones)
	[3382] = true, -- Captain Vanessa Beltis (A Crew Under Fire)
	[3525] = true, -- Belnistrasz (Extinguishing the Idol)
	[3526] = true, -- Goblin Engineering (NPC 4586)
	[3629] = true, -- Goblin Engineering (NPC 5174)
	[3630] = true, -- Gnome Engineering (NPC 5518)
	[3632] = true, -- Gnome Engineering (NPC 5174)
	[3633] = true, -- Goblin Engineering (NPC 3494)
	[3634] = true, -- Gnome Engineering (NPC 3494)
	[3635] = true, -- Gnome Engineering (NPC 4586)
	[3644] = true, -- Goblin Membership Card Renewal
	[3645] = true, -- Gnome Membership Card Renewal
	[3646] = true, -- Goblin Membership Card Renewal
	[3647] = true, -- Gnome Membership Card Renewal
	[3982] = true, -- Commander Gor'shak (What Is Going On?)
	[4121] = true, -- Grark Lorkrub (Precarious Predicament)
	[4181] = true, -- Goblin Engineering (NPC 5518)
	[4245] = true, -- A-Me 01 (Chasing A-Me 01)
	[4261] = true, -- Arei (Ancient Spirit)
	[4322] = true, -- Marshal Windsor (Jail Break!)
	[4491] = true, -- Ringo (A Little Help From My Friends)
	[4770] = true, -- Pao'ka Swiftmountain (Homeward Bound)
	[4901] = true, -- Ranshalla (Guardians of the Altar)
	[4904] = true, -- Lakota Windsong (Free at Last)
	[4962] = true, -- Shard of a Felhound Warlock special quest
	[4963] = true, -- Shard of an Infernal Warlock special quest
	[4966] = true, -- Kanati Greycloud (Protect Kanati Greycloud)
	[5162] = true, -- Wrath of the Blue Flight (Flies you from Winterspring to WPL)
	[5203] = true, -- Captured Arko'narin (Rescue From Jaedenar)
	[5321] = true, -- Kerlonian Evershade (The Sleeper Has Awakened)
	[5713] = true, -- Sentinel Aynasha (One Shot. One Kill.)
	[5821] = true, -- Cork Gizelton (Bodyguard for Hire)
	[5943] = true, -- Rigger Gizelton (Gizelton Caravan)
	[5944] = true, -- Highlord Taelan Fordring (In Dreams)
	[6132] = true, -- Melizza Brimbuzzle (Get Me Out of Here!)
	[6403] = true, -- Reginald Windsor (The Great Masquerade)
	[6482] = true, -- Ruul Snowhoof (Freedom to Ruul)
	[6523] = true, -- Kaya Flathoof (Protect Kaya)
	[6544] = true, -- Torek (Torek's Assault)
	[6641] = true, -- Muglash (Vorsha the Lasher)
	[7046] = true, -- Celebras the Redeemed (The Scepter of Celebras)
}

-- Objectives under water: quest = { [which objective] = how many yards down }. (tools/underwater: where the old game's spawns lie, against
-- the surface on the walking map; read through by hand, and Forever's own by where they are. Mobs that come up to you are left out.)
ns.Underwater = {
	[1686] = { 20, 36 }, [4681] = { 14 }, [877] = { 17 }, [3741] = { 14 }, [125] = { 39 }, [982] = { 21, 42 }, [1708] = { 13 }, [1107] = { 60 }, [1202] = { 26 },
	[6142] = { 25 }, [705] = { 60 }, [629] = { 60 }, [207] = { [2] = 60 }, [611] = { 16 }, [662] = { 35, 40, 41, 48 }, [664] = { 47, 41 }, [666] = { 46 },
	[1166] = { [3] = 8 }, [2641] = { 16 }, [1475] = { 40 }, [89015] = { 20 }, [91611] = { 20 }, [5181] = { 18 }, [5845] = { 9 }, [6161] = { 29, 21 },
	[6143] = { 26, 21, 19 }, [825] = { 10 }, [324] = { 13 }, [526] = { 13 }, [8231] = { 10 }, [1456] = { 16 },
	[87760] = { 20 }, [95773] = { 20 }, [95770] = { 20 }, [98197] = { 10, 10 }, [92706] = { 15 }, [95254] = { 15 }, [90789] = { 20 }, [79677] = { [2] = 30 },
}
