-- Lightweight installed-effect metadata; no application closures or effect loads.
local options = {}
local names, titles, ids = {}, {}, {}
local function exists(path)
    local f = io.open(path, "r")
    if not f then return false end
    io.close(f)
    return true
end
-- Single source of stable IDs, filenames and titles. Register directly
-- to avoid allocating a temporary table per entry on constrained radios.
do
    local function add(id, file, title)
        if not exists("/SCRIPTS/EdgeFXScreen/effects/" .. file .. ".lua") then return end
        names[id], titles[id] = file, title
        ids[#ids + 1] = id
    end
    -- Register in title order for the picker and fullscreen wheel.
    add(5, "wireframe", "Angel")
    add(98, "arcgap", "Arc Gap")
    add(88, "attractor", "Attractor")
    add(48, "circuitry", "Circuitry")
    add(29, "iris", "Cybernetic Iris")
    add(3, "rain", "Digital Rain")
    add(20, "dottunnel", "Dot Tunnel")
    add(28, "doublehelix", "Double Helix")
    add(43, "doyle", "Doyle Spiral")
    add(78, "drip", "Drip")
    add(6, "field", "Field")
    add(4, "copters", "Flying Copters")
    add(8, "hyperspace", "Hyperspace")
    add(25, "hypotrochoid", "Hypotrochoid")
    add(35, "kaleidoscope", "Kaleidoscope")
    add(23, "lissajous", "Lissajous")
    add(99, "logobounce", "Logo Bounce")
    add(27, "stringart", "Modular String Art")
    add(1, "mystify", "Mystify")
    add(10, "noids", "Noids")
    add(51, "opart", "Op Art")
    add(79, "orrery", "Orrery")
    add(73, "strata", "Parallax Strata")
    add(66, "pendulumwave", "Pendulum Wave")
    add(97, "phaseportrait", "Phase Portrait")
    add(9, "phosphor", "Phosphor")
    add(49, "billiards", "Photon Billiards")
    add(50, "pulsar", "Pulsar Waveforms")
    add(34, "pursuit", "Pursuit Curves")
    add(81, "rainfall", "Rain")
    add(30, "rosette", "Sacred Geometry")
    add(12, "saturn", "Saturn")
    add(82, "snow", "Snow")
    add(74, "sonar", "Sonar")
    add(70, "stagewash", "Stage Wash")
    add(2, "starfield", "Starfield")
    add(85, "tide", "Tide")
    add(13, "triad", "Triad")
    add(33, "truchet", "Truchet")
    add(22, "vectorballs", "Vector Balls")
    add(71, "waterfall", "Waterfall")
    add(39, "wavelattice", "Wave Lattice")
    add(40, "wormhole", "Wormhole")
end
local count = #ids
local positions = {}
for i = 1, count do positions[ids[i]] = i end
local namedChoice = type(CHOICE) == "number"
local choiceOffset = namedChoice and 1 or 0
-- Preserve the six typed slots stored in each model.
local sync = "Sync screensaver theme"
options[1] = namedChoice and {sync, CHOICE, 1, {"On", "Off"}} or {sync, VALUE, 1, 1, 2}
local fpsPeriods = {0, 5, 10, 15, 20}
options[2] = namedChoice and {"FPS", CHOICE, 2, {"Auto", "20", "10", "6.7", "5"}}
    or {"FPS", VALUE, 1, 0, #fpsPeriods - 1}
options[3] = {"Speed", VALUE, 100, 25, 200}
options[4] = {"Sleep", VALUE, 60, 0, 300}
options[5] = namedChoice and {"Stick tracking", CHOICE, 3, {"Off", "Subtle", "Direct"}}
    or {"Stick tracking", VALUE, 2, 0, 2}
options[6] = {"Stick strength", VALUE, 100, 0, 100}

return {version="1.0.0-alpha.1",options=options,names=names,titles=titles,ids=ids,count=count,positions=positions,choiceOffset=choiceOffset,fpsPeriods=fpsPeriods}
