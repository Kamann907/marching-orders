-- Marching Orders: options live on the Journal's Settings page (UI/Pages.lua). The step box's gear, the menu and
-- /mo options come here.
local _, ns = ...

local Options = {}
ns.Options = Options

function Options.Toggle()
	ns.Journal.Toggle("settings")
end
