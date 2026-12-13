-- Potent | Volleyball Legends
-- POTENT_PAYLOAD
-- Glassmorphic floating UI built to the supplied megaprompt.

-- Check for table that is shared between executions. loadstring chunks on some
-- executors start without it, so fall back to a fresh table instead of bailing.
if not shared then
	shared = {}
end

-- Services.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

-- Executor compatibility layer. Missing APIs degrade instead of erroring.
-- rawget keeps a sandboxed env with a throwing __index from aborting the load;
-- the plain index pass catches executors that expose globals through a metatable.
local callerEnv = type(getfenv) == "function" and getfenv() or _G

local function executorApi(name)
	local sources = { callerEnv, _G }
	if type(getgenv) == "function" then
		local ok, sharedEnv = pcall(getgenv)
		if ok and type(sharedEnv) == "table" and sharedEnv ~= callerEnv then
			sources[#sources + 1] = sharedEnv
		end
	end
	for _, source in ipairs(sources) do
		if type(source) == "table" then
			local ok, value = pcall(rawget, source, name)
			if ok and type(value) == "function" then
				return value
			end
			local indexOk, indexed = pcall(function()
				return source[name]
			end)
			if indexOk and type(indexed) == "function" then
				return indexed
			end
		end
	end
	return nil
end

local env = {
	getHui = executorApi("gethui"),
	clipboard = executorApi("setclipboard") or executorApi("toclipboard"),
	writeFile = executorApi("writefile"),
	readFile = executorApi("readfile"),
	fileExists = executorApi("isfile"),
	cclosure = executorApi("newcclosure"),
	hookMeta = executorApi("hookmetamethod"),
	namecall = executorApi("getnamecallmethod"),
	checker = executorApi("checkcaller"),
	rawMeta = executorApi("getrawmetatable"),
	setReadonly = executorApi("setreadonly"),
	makeWriteable = executorApi("makewriteable"),
	makeReadonly = executorApi("makereadonly"),
	hookFunction = executorApi("hookfunction"),
	restoreFunction = executorApi("restorefunction"),
	setIdentity = executorApi("setthreadidentity"),
	getIdentity = executorApi("getthreadidentity"),
	getGc = executorApi("getgc"),
	filterGc = executorApi("filtergc"),
}

-- A module the game already loaded must be fetched with a normal require so the
-- same table comes back; changing identity first gives a separate copy, and a
-- hook installed on that copy never runs in game. Identity only drops when the
-- module is not loaded yet, since then its code would see executor globals.
function env.requireSecure(moduleScript)
	-- type() reports "userdata" for Instances; typeof() is the one that says
	-- "Instance". The guard used to reject every real Instance and silently
	-- return nil, which is why the hitbox patch never found its module.
	if typeof(moduleScript) ~= "Instance" then
		return nil
	end
	local okRequire, module = pcall(require, moduleScript)
	if okRequire then
		return module
	end
	if env.setIdentity and env.getIdentity then
		local okIdentity, identity = pcall(env.getIdentity)
		if okIdentity and type(identity) == "number" then
			pcall(env.setIdentity, 2)
			local okRetry, retried = pcall(require, moduleScript)
			pcall(env.setIdentity, identity)
			if okRetry then
				return retried
			end
		end
	end
	return nil
end

-- Metatable lock toggle used by the manual __namecall fallback.
function env.setWritable(meta, writable)
	if writable then
		if env.setReadonly then
			pcall(env.setReadonly, meta, false)
		end
		if env.makeWriteable then
			pcall(env.makeWriteable, meta)
		end
	else
		if env.setReadonly then
			pcall(env.setReadonly, meta, true)
		end
		if env.makeReadonly then
			pcall(env.makeReadonly, meta)
		end
	end
end

-- Autoload and early injection can run before LocalPlayer exists.
local localPlayer = Players.LocalPlayer
if not localPlayer then
	repeat
		task.wait()
		localPlayer = Players.LocalPlayer
	until localPlayer
end
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Constants.
local VERSION = "1.3.0"
local CONFIG_FILE = "potent_volleyball_legends.json"
local TABS = {
	{ key = "combat", labelKey = "tab.combat", icon = "⚔" },
	{ key = "visuals", labelKey = "tab.visuals", icon = "◉" },
	{ key = "utility", labelKey = "tab.utility", icon = "⚙" },
}

local COLORS = {
	window = Color3.fromRGB(20, 22, 27),
	card = Color3.fromRGB(28, 31, 38),
	hover = Color3.fromRGB(36, 40, 50),
	control = Color3.fromRGB(45, 49, 60),
	text = Color3.fromRGB(240, 243, 250),
	subtext = Color3.fromRGB(145, 152, 168),
	white = Color3.fromRGB(255, 255, 255),
	danger = Color3.fromRGB(255, 107, 107),
	ally = Color3.fromRGB(120, 220, 170),
}

-- State.
local App = {
	version = VERSION,
	open = false,
	dead = false,
	language = "id",
	menuKey = Enum.KeyCode.RightShift,
	minimizeKey = Enum.KeyCode.RightControl,
	minimized = false,
	menuListening = false,
	bindingFeature = nil,
	bindingListening = false,
	popoutOpen = false,
	positions = {},
	customThemes = {},
	features = {},
	featureById = {},
	tabs = {},
	textBindings = {},
	languageListeners = {},
	themeListeners = {},
	accentListeners = {},
	glassListeners = {},
	connections = {},
	drawings = {},
	unloadHooks = {},
	safeMode = false,
	kickShieldEnabled = false,
}

-- Re-run cleanup from a previous execution.
if shared.PotentVBL and type(shared.PotentVBL.Destroy) == "function" then
	pcall(function()
		shared.PotentVBL:Destroy()
	end)
end

shared.PotentVBL = App

-- Theme.
local theme = {
	accent = Color3.fromRGB(115, 145, 255),
	glass = 1,
	hue = 0.61,
	saturation = 0.55,
	value = 1,
}

local function colorToHsv(color)
	local ok, h, s, v = pcall(function()
		return color:ToHSV()
	end)
	if ok and type(h) == "number" then
		return h, s, v
	end
	return 0, 0, 1
end

-- Localization.
local STRINGS = {
	en = {
		["app.name"] = "POTENT",
		["app.subtitle"] = "VOLLEYBALL LEGENDS",
		["tab.combat"] = "Combat",
		["tab.visuals"] = "Visuals",
		["tab.utility"] = "Utility",
		["ui.search"] = "Search features...",
		["ui.noResults"] = "No features match that search.",
		["ui.activity"] = "Activity",
		["ui.activityEmpty"] = "No activity yet.",
		["ui.messagePlaceholder"] = "Message...",
		["ui.send"] = "Send",
		["ui.themes"] = "Themes",
		["ui.saveCurrent"] = "Save current",
		["ui.randomize"] = "Randomize",
		["ui.accent"] = "Accent color",
		["ui.glass"] = "Glass opacity",
		["ui.bind"] = "Bind",
		["ui.listening"] = "Listening...",
		["ui.bindHint"] = "Press Esc or Backspace to clear.",
		["ui.mode"] = "Mode",
		["ui.toggle"] = "Toggle",
		["ui.hold"] = "Hold",
		["ui.keybindTitle"] = "Keybind",
		["ui.player"] = "Player",
		["ui.version"] = "Version",
		["ui.menuKey"] = "Menu key",
		["ui.minimize"] = "Minimize",
		["ui.minimizeKey"] = "Minimize key",
		["log.minimizeKey"] = "Minimize key set.",
		["ui.language"] = "Language",
		["ui.pressKey"] = "Press a key...",
		["ui.saveConfig"] = "Save",
		["ui.loadConfig"] = "Load",
		["ui.unload"] = "Unload",
		["ui.on"] = "On",
		["ui.off"] = "Off",
		["ui.close"] = "×",
		["log.enabled"] = "%s enabled.",
		["log.disabled"] = "%s disabled.",
		["log.configSaved"] = "Config saved.",
		["log.configLoaded"] = "Config loaded.",
		["log.configFailed"] = "Config could not be loaded.",
		["log.language"] = "Language updated.",
		["log.theme"] = "Theme updated.",
		["log.themeSaved"] = "Custom theme saved.",
		["log.maxServe"] = "Max serve fired.",
		["log.maxServeFail"] = "Max serve remote not found.",
		["log.loaded"] = "Potent loaded. Press %s to open.",
		["log.kickBlocked"] = "Kick shield blocked a client-side kick.",
		["log.banGuardServe"] = "Max serve blocked: safe mode is on.",
		["log.savedMemory"] = "Config saved in memory (no file API).",
		["log.loadedMemory"] = "Config loaded from memory.",
		["log.copyUnsupported"] = "Clipboard unavailable.",
		["log.noDrawing"] = "Drawing library unavailable; visuals disabled.",
		["log.kickUnsupported"] = "Kick shield unsupported by this executor.",
		["log.powerFail"] = "Power hook failed: %s",
		["log.powerOn"] = "Power hook active (%s).",
		["log.autoHitFail"] = "Auto hit %s failed: %s",
		["log.safeOff"] = "Safe mode off. High values are now live.",
		["log.keybinds"] = "VBL keybinds: set %s / dive %s.",
		["ui.panic"] = "Panic unload",
		["feature.fastSpike.name"] = "Fast Spike",
		["feature.fastSpike.desc"] = "Forces spike charge and aims flat so the ball clears the net.",
		["feature.fastDive.name"] = "Fast Dive",
		["feature.fastDive.desc"] = "Raises dive speed through Multiplier_DiveSpeed.",
		["feature.jumpPower.name"] = "Jump Power",
		["feature.jumpPower.desc"] = "Multiplies jump height.",
		["feature.moveSpeed.name"] = "Move Speed",
		["feature.moveSpeed.desc"] = "Multiplies movement speed.",
		["feature.servePower.name"] = "Serve Power",
		["feature.servePower.desc"] = "Rewrites serve power before it is sent.",
		["feature.setPower.name"] = "Set Power",
		["feature.setPower.desc"] = "Full set charge with a straight, camera-aimed set.",
		["feature.bumpPower.name"] = "Bump Power",
		["feature.bumpPower.desc"] = "Clean bump: charge 0, straight aim.",
		["feature.blockPower.name"] = "Block Power",
		["feature.blockPower.desc"] = "Forces full block charge and special.",
		["feature.tiltPower.name"] = "Tilt Power",
		["feature.tiltPower.desc"] = "Hold A or D to curve the spike.",
		["feature.powerDiag.name"] = "Power Hook Test",
		["feature.powerDiag.desc"] = "Installs the ball hook and logs why it fails.",
		["setting.powerReport"] = "Report",
		["feature.autoHit.name"] = "Auto Hit",
		["feature.autoHit.desc"] = "Runs the game's own move for you when the ball is within range.",
		["feature.autoBlock.name"] = "Auto Block",
		["feature.autoBlock.desc"] = "Blocks when an enemy spike is about to cross the net while you are airborne near it.",
		["feature.playerEsp.name"] = "Player ESP",
		["feature.playerEsp.desc"] = "Boxes, names and tracers for players.",
		["feature.ballEsp.name"] = "Ball ESP",
		["feature.ballEsp.desc"] = "Tracks the ball with a marker and tracer.",
		["feature.ballPredict.name"] = "Ball Predictor",
		["feature.ballPredict.desc"] = "Draws the predicted path and landing spot.",
		["feature.hitboxView.name"] = "Hitbox Viewer",
		["feature.hitboxView.desc"] = "Draws the selected move hitbox at real scale.",
		["feature.hitboxExtender.name"] = "Hitbox Extender",
		["feature.hitboxExtender.desc"] = "Scales hitbox parts for easier contact.",
		["feature.airRotate.name"] = "Air Rotate",
		["feature.airRotate.desc"] = "Keeps rotation enabled while airborne.",
		["feature.protection.name"] = "Protection",
		["feature.protection.desc"] = "Safe mode, kick shield and End-key panic unload.",
		["feature.maxServe.name"] = "Max Serve",
		["feature.maxServe.desc"] = "Forces 0.95 serve power. Z fires one.",
		["setting.multiplier"] = "Multiplier",
		["setting.multiplierDesc"] = "1.0 keeps the default speed.",
		["setting.charge"] = "Charge",
		["setting.chargeDesc"] = "1.0 is the game's maximum charge.",
		["setting.dropAngle"] = "Drop angle",
		["setting.dropAngleDesc"] = "Downward tilt in degrees; 0 aims flat at the court.",
		["setting.powerPercent"] = "Serve power %",
		["setting.powerPercentDesc"] = "Sent as 0.01-0.98. Above 0.98 cancels the serve.",
		["setting.scale"] = "Hitbox scale",
		["setting.scaleDesc"] = "0.10 matches the hitbox size used in play.",
		["setting.preview"] = "Preview",
		["setting.previewDesc"] = "Auto follows your last move.",
		["setting.tiltStrength"] = "Curve strength",
		["setting.tiltStrengthDesc"] = "A/D curve amount on the spike.",
		["setting.size"] = "Size multiplier",
		["setting.sizeDesc"] = "Scales each hitbox from its original size.",
		["setting.move"] = "Move",
		["setting.moveDesc"] = "Which hitbox parts are scaled.",
		["setting.radius"] = "Radius",
		["setting.radiusDesc"] = "Distance in studs from your character.",
		["setting.autoHitAction"] = "Action",
		["setting.autoHitActionDesc"] = "Which hit Auto Hit performs when the ball is in range.",
		["action.auto"] = "Auto",
		["action.set"] = "Set",
		["action.spike"] = "Spike",
		["action.bump"] = "Bump",
		["action.block"] = "Block",
		["action.dive"] = "Dive",
		["setting.zoneDepth"] = "Zone depth",
		["setting.zoneDepthDesc"] = "How close you must be to the net. Studs.",
		["setting.blockReach"] = "Block reach",
		["setting.blockReachDesc"] = "How far sideways the incoming ball can be. Studs.",
		["setting.blockWindow"] = "Trigger window",
		["setting.blockWindowDesc"] = "Seconds before the ball reaches the net to press block.",
		["setting.safeMode"] = "Safe mode",
		["setting.safeModeDesc"] = "Caps power, speed and jump values at safe limits.",
		["setting.kickShield"] = "Kick shield",
		["setting.kickShieldDesc"] = "Swallows client-side Kick calls. Server kicks cannot be stopped. Off by default for stability.",
		["setting.showNames"] = "Show names",
		["setting.showDistance"] = "Show distance",
		["setting.showTracer"] = "Show tracers",
		["setting.tracerDesc"] = "Line from your screen edge to the target.",
		["setting.showFacing"] = "Facing direction",
		["setting.facingDesc"] = "Draws a line in the direction each player is looking.",
		["setting.predict"] = "Predict landing",
		["setting.predictDesc"] = "Uses velocity and gravity; collisions can change it.",
		["setting.zHotkey"] = "Z hotkey",
		["setting.zHotkeyDesc"] = "Press Z to fire the serve.",
		["setting.serveNow"] = "Serve now",
		["move.all"] = "All",
		["move.spike"] = "Spike",
		["move.dive"] = "Dive",
		["move.set"] = "Set",
		["move.block"] = "Block",
		["move.bump"] = "Bump",
		["move.serve"] = "Serve",
		["theme.red"] = "Red",
		["theme.orange"] = "Orange",
		["theme.yellow"] = "Yellow",
		["theme.green"] = "Green",
		["theme.cyan"] = "Cyan",
		["theme.blue"] = "Blue",
		["theme.purple"] = "Purple",
		["theme.white"] = "White",
		["theme.custom"] = "Custom",
		["lang.en"] = "EN",
		["lang.id"] = "ID",
	},
	id = {
		["app.name"] = "POTENT",
		["app.subtitle"] = "VOLLEYBALL LEGENDS",
		["tab.combat"] = "Tempur",
		["tab.visuals"] = "Visual",
		["tab.utility"] = "Utilitas",
		["ui.search"] = "Cari fitur...",
		["ui.noResults"] = "Tidak ada fitur yang cocok.",
		["ui.activity"] = "Aktivitas",
		["ui.activityEmpty"] = "Belum ada aktivitas.",
		["ui.messagePlaceholder"] = "Pesan...",
		["ui.send"] = "Kirim",
		["ui.themes"] = "Tema",
		["ui.saveCurrent"] = "Simpan warna",
		["ui.randomize"] = "Acak",
		["ui.accent"] = "Warna aksen",
		["ui.glass"] = "Transparansi kaca",
		["ui.bind"] = "Tombol",
		["ui.listening"] = "Menunggu tombol...",
		["ui.bindHint"] = "Tekan Esc atau Backspace untuk menghapus.",
		["ui.mode"] = "Mode",
		["ui.toggle"] = "Toggle",
		["ui.hold"] = "Tahan",
		["ui.keybindTitle"] = "Tombol",
		["ui.player"] = "Pemain",
		["ui.version"] = "Versi",
		["ui.menuKey"] = "Tombol menu",
		["ui.minimize"] = "Minimalkan",
		["ui.minimizeKey"] = "Tombol minimize",
		["log.minimizeKey"] = "Tombol minimize diatur.",
		["ui.language"] = "Bahasa",
		["ui.pressKey"] = "Tekan tombol...",
		["ui.saveConfig"] = "Simpan",
		["ui.loadConfig"] = "Muat",
		["ui.unload"] = "Keluar",
		["ui.on"] = "Aktif",
		["ui.off"] = "Mati",
		["ui.close"] = "×",
		["log.enabled"] = "%s diaktifkan.",
		["log.disabled"] = "%s dimatikan.",
		["log.configSaved"] = "Config disimpan.",
		["log.configLoaded"] = "Config dimuat.",
		["log.configFailed"] = "Config gagal dimuat.",
		["log.language"] = "Bahasa diperbarui.",
		["log.theme"] = "Tema diperbarui.",
		["log.themeSaved"] = "Tema kustom disimpan.",
		["log.maxServe"] = "Servis maksimal ditembak.",
		["log.maxServeFail"] = "Remote servis tidak ditemukan.",
		["log.loaded"] = "Potent dimuat. Tekan %s untuk membuka.",
		["log.kickBlocked"] = "Perisai kick memblokir kick dari sisi klien.",
		["log.banGuardServe"] = "Servis maksimal diblokir: mode aman aktif.",
		["log.savedMemory"] = "Config disimpan di memori (tanpa file API).",
		["log.loadedMemory"] = "Config dimuat dari memori.",
		["log.copyUnsupported"] = "Clipboard tidak tersedia.",
		["log.noDrawing"] = "Library Drawing tidak tersedia; visual dinonaktifkan.",
		["log.kickUnsupported"] = "Perisai kick tidak didukung executor ini.",
		["log.powerFail"] = "Hook power gagal: %s",
		["log.powerOn"] = "Hook power aktif (%s).",
		["log.autoHitFail"] = "Pukul otomatis %s gagal: %s",
		["log.safeOff"] = "Mode aman mati. Nilai tinggi sekarang aktif.",
		["log.keybinds"] = "Keybind VBL: set %s / dive %s.",
		["ui.panic"] = "Unload darurat",
		["feature.fastSpike.name"] = "Spike Cepat",
		["feature.fastSpike.desc"] = "Mematikan charge spike dan membidik datar agar bola melewati net.",
		["feature.fastDive.name"] = "Dive Cepat",
		["feature.fastDive.desc"] = "Menaikkan kecepatan dive lewat Multiplier_DiveSpeed.",
		["feature.jumpPower.name"] = "Kekuatan Lompat",
		["feature.jumpPower.desc"] = "Mengalikan tinggi lompatan.",
		["feature.moveSpeed.name"] = "Kecepatan Gerak",
		["feature.moveSpeed.desc"] = "Mengalikan kecepatan gerak.",
		["feature.servePower.name"] = "Kekuatan Servis",
		["feature.servePower.desc"] = "Menulis ulang kekuatan servis sebelum dikirim.",
		["feature.setPower.name"] = "Kekuatan Set",
		["feature.setPower.desc"] = "Charge set penuh dan arah set lurus ke kamera.",
		["feature.bumpPower.name"] = "Kekuatan Bump",
		["feature.bumpPower.desc"] = "Bump bersih: charge 0, arah lurus.",
		["feature.blockPower.name"] = "Kekuatan Block",
		["feature.blockPower.desc"] = "Memaksa charge dan special block penuh.",
		["feature.tiltPower.name"] = "Kekuatan Tilt",
		["feature.tiltPower.desc"] = "Tahan A atau D untuk memberi putaran pada spike.",
		["feature.powerDiag.name"] = "Tes Hook Power",
		["feature.powerDiag.desc"] = "Memasang hook bola dan mencatat penyebab gagalnya.",
		["setting.powerReport"] = "Laporan",
		["feature.autoHit.name"] = "Pukul Otomatis",
		["feature.autoHit.desc"] = "Menjalankan move resmi game saat bola dalam jangkauan.",
		["feature.autoBlock.name"] = "Block Otomatis",
		["feature.autoBlock.desc"] = "Block saat spike musuh mau melewati net dan kamu melayang dekat net.",
		["feature.playerEsp.name"] = "ESP Pemain",
		["feature.playerEsp.desc"] = "Kotak, nama, dan garis untuk pemain.",
		["feature.ballEsp.name"] = "ESP Bola",
		["feature.ballEsp.desc"] = "Melacak bola dengan penanda dan garis.",
		["feature.ballPredict.name"] = "Prediksi Bola",
		["feature.ballPredict.desc"] = "Menggambar perkiraan jalur dan titik jatuh.",
		["feature.hitboxView.name"] = "Penampil Hitbox",
		["feature.hitboxView.desc"] = "Menggambar hitbox gerakan terpilih dengan skala asli.",
		["feature.hitboxExtender.name"] = "Pelebar Hitbox",
		["feature.hitboxExtender.desc"] = "Memperbesar hitbox agar lebih mudah menyentuh bola.",
		["feature.airRotate.name"] = "Rotasi Udara",
		["feature.airRotate.desc"] = "Menjaga rotasi tetap aktif saat melayang.",
		["feature.protection.name"] = "Perlindungan",
		["feature.protection.desc"] = "Mode aman, perisai kick, dan unload darurat lewat tombol End.",
		["feature.maxServe.name"] = "Servis Maksimal",
		["feature.maxServe.desc"] = "Memaksa servis 0.95. Z menembak satu.",
		["setting.multiplier"] = "Pengali",
		["setting.multiplierDesc"] = "1.0 memakai kecepatan bawaan.",
		["setting.charge"] = "Charge",
		["setting.chargeDesc"] = "1.0 adalah charge maksimum game.",
		["setting.dropAngle"] = "Sudut turun",
		["setting.dropAngleDesc"] = "Kemiringan ke bawah dalam derajat; 0 membidik datar ke lapangan.",
		["setting.powerPercent"] = "Kekuatan servis %",
		["setting.powerPercentDesc"] = "Dikirim 0.01-0.98. Di atas 0.98 servis batal.",
		["setting.scale"] = "Skala hitbox",
		["setting.scaleDesc"] = "0.10 sama dengan ukuran hitbox saat bermain.",
		["setting.preview"] = "Pratinjau",
		["setting.previewDesc"] = "Otomatis mengikuti gerakan terakhir.",
		["setting.tiltStrength"] = "Kekuatan putaran",
		["setting.tiltStrengthDesc"] = "Besar putaran A/D pada spike.",
		["setting.size"] = "Pengali ukuran",
		["setting.sizeDesc"] = "Menskalakan tiap hitbox dari ukuran aslinya.",
		["setting.move"] = "Gerakan",
		["setting.moveDesc"] = "Hitbox mana yang diperbesar.",
		["setting.radius"] = "Radius",
		["setting.radiusDesc"] = "Jarak dalam stud dari karakter.",
		["setting.autoHitAction"] = "Aksi",
		["setting.autoHitActionDesc"] = "Aksi yang dilakukan Auto Hit saat bola dalam jangkauan.",
		["action.auto"] = "Otomatis",
		["action.set"] = "Set",
		["action.spike"] = "Spike",
		["action.bump"] = "Bump",
		["action.block"] = "Block",
		["action.dive"] = "Dive",
		["setting.zoneDepth"] = "Kedalaman zona",
		["setting.zoneDepthDesc"] = "Seberapa dekat kamu harus ke net. Stud.",
		["setting.blockReach"] = "Jangkauan block",
		["setting.blockReachDesc"] = "Seberapa jauh ke samping bola datang masih terdeteksi. Stud.",
		["setting.blockWindow"] = "Jendela pemicu",
		["setting.blockWindowDesc"] = "Detik sebelum bola mencapai net untuk menekan block.",
		["setting.safeMode"] = "Mode aman",
		["setting.safeModeDesc"] = "Membatasi pengali tenaga, kecepatan, dan lompat ke batas aman.",
		["setting.kickShield"] = "Perisai kick",
		["setting.kickShieldDesc"] = "Menelan panggilan Kick dari sisi klien. Kick dari server tidak bisa dicegah. Default mati demi stabilitas.",
		["setting.showNames"] = "Tampilkan nama",
		["setting.showDistance"] = "Tampilkan jarak",
		["setting.showTracer"] = "Tampilkan garis",
		["setting.tracerDesc"] = "Garis dari tepi layar ke target.",
		["setting.showFacing"] = "Arah hadap",
		["setting.facingDesc"] = "Menarik garis ke arah pandang tiap pemain.",
		["setting.predict"] = "Prediksi jatuh",
		["setting.predictDesc"] = "Memakai kecepatan dan gravitasi; tabrakan bisa mengubahnya.",
		["setting.zHotkey"] = "Hotkey Z",
		["setting.zHotkeyDesc"] = "Tekan Z untuk melakukan servis.",
		["setting.serveNow"] = "Servis sekarang",
		["move.all"] = "Semua",
		["move.spike"] = "Spike",
		["move.dive"] = "Dive",
		["move.set"] = "Set",
		["move.block"] = "Block",
		["move.bump"] = "Bump",
		["move.serve"] = "Servis",
		["theme.red"] = "Merah",
		["theme.orange"] = "Oranye",
		["theme.yellow"] = "Kuning",
		["theme.green"] = "Hijau",
		["theme.cyan"] = "Sian",
		["theme.blue"] = "Biru",
		["theme.purple"] = "Ungu",
		["theme.white"] = "Putih",
		["theme.custom"] = "Kustom",
		["lang.en"] = "EN",
		["lang.id"] = "ID",
	},
}

local function tr(key)
	local pack = STRINGS[App.language] or STRINGS.en
	return pack[key] or STRINGS.en[key] or key
end

-- Helpers.
local function create(className, properties, parent)
	local object = Instance.new(className)
	for property, value in pairs(properties or {}) do
		object[property] = value
	end
	if parent then
		object.Parent = parent
	end
	return object
end

local function connect(signal, callback)
	local connection = signal:Connect(callback)
	App.connections[#App.connections + 1] = connection
	return connection
end

local function corner(object, radius)
	local cornerObject = create("UICorner", {}, object)
	cornerObject.CornerRadius = UDim.new(0, radius)
	return cornerObject
end

local function stroke(object, transparency)
	local strokeObject = create("UIStroke", {}, object)
	strokeObject.Color = COLORS.white
	strokeObject.Thickness = 1
	strokeObject.Transparency = transparency or 0.86
	return strokeObject
end

local function padding(object, left, top, right, bottom)
	local paddingObject = create("UIPadding", {}, object)
	paddingObject.PaddingLeft = UDim.new(0, left or 0)
	paddingObject.PaddingTop = UDim.new(0, top or 0)
	paddingObject.PaddingRight = UDim.new(0, right or 0)
	paddingObject.PaddingBottom = UDim.new(0, bottom or 0)
	return paddingObject
end

local function formatNumber(value)
	local text = string.format("%.2f", value)
	text = text:gsub("0+$", ""):gsub("%.$", "")
	return text
end

local function shortKeyName(keyCode)
	if not keyCode then
		return "—"
	end
	local map = {
		RightShift = "RShift",
		LeftShift = "LShift",
		RightControl = "RCtrl",
		LeftControl = "LCtrl",
		RightAlt = "RAlt",
		LeftAlt = "LAlt",
		MouseButton1 = "LMB",
		MouseButton2 = "RMB",
		MouseButton3 = "MMB",
		Backspace = "Bksp",
		Escape = "Esc",
		Return = "Enter",
	}
	return map[keyCode.Name] or keyCode.Name
end

local function bindText(object, key, prefix)
	App.textBindings[#App.textBindings + 1] = {
		object = object,
		key = key,
		prefix = prefix or "",
	}
	object.Text = (prefix or "") .. tr(key)
	return object
end

local function onAccent(callback)
	App.accentListeners[#App.accentListeners + 1] = callback
	callback(theme.accent)
end

local function applyAccent()
	for _, callback in ipairs(App.accentListeners) do
		pcall(callback, theme.accent)
	end
end

local function applyGlass()
	for _, callback in ipairs(App.glassListeners) do
		pcall(callback, theme.glass)
	end
end

local function setAccent(color, announce, keepHsv)
	theme.accent = color
	if not keepHsv then
		theme.hue, theme.saturation, theme.value = colorToHsv(color)
	end
	applyAccent()
	for _, callback in ipairs(App.themeListeners) do
		pcall(callback, color)
	end
	if announce then
		App:Log(tr("log.theme"))
	end
end

local function tween(object, info, goals)
	local animation = TweenService:Create(object, info, goals)
	animation:Play()
	return animation
end

local function inputPosition(input)
	local position = input.Position
	return Vector2.new(position.X, position.Y)
end

-- Screen and responsive root.
local function resolveGuiParent()
	local ok, hiddenUi = pcall(function()
		if env.getHui then
			return env.getHui()
		end
	end)
	if ok and hiddenUi then
		return hiddenUi
	end
	local coreOk, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if coreOk and coreGui then
		return coreGui
	end
	return playerGui
end

local screenGui = create("ScreenGui", {
	Name = "HUD_" .. tostring(math.random(100000, 999999)),
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 999999,
}, resolveGuiParent())

local root = create("Frame", {
	Name = "Root",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Active = false,
}, screenGui)
local rootScale = create("UIScale", {}, root)

local responsiveScale = 1
local viewportConnection
local function updateScale()
	local currentCamera = Workspace.CurrentCamera
	if not currentCamera then
		return
	end
	local viewport = currentCamera.ViewportSize
	responsiveScale = math.clamp(math.min(viewport.X / 760, viewport.Y / 720), 0.62, 1.15)
	if App.open then
		rootScale.Scale = responsiveScale
	end
end

local function watchCamera()
	updateScale()
	if viewportConnection then
		viewportConnection:Disconnect()
	end
	local currentCamera = Workspace.CurrentCamera
	if currentCamera then
		viewportConnection = currentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
end

watchCamera()
connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), watchCamera)
App.unloadHooks[#App.unloadHooks + 1] = function()
	if viewportConnection then
		viewportConnection:Disconnect()
	end
end

-- Blur used by the menu open and close transitions.
local blur = create("BlurEffect", {
	Name = "PotentGlassBlur",
	Size = 0,
	Enabled = true,
}, Lighting)

-- App messages are queued until the activity panel exists.
App.pendingLogs = App.pendingLogs or {}
function App:Log(text, selfMessage)
	if self.dead then
		return
	end
	if self.chatAppend then
		self.chatAppend(text, selfMessage)
	else
		self.pendingLogs[#self.pendingLogs + 1] = {
			text = text,
			selfMessage = selfMessage,
		}
	end
end

-- Position, focus and surface helpers.
local function bringToFront(frame)
	local parent = frame.Parent
	if parent then
		frame.Parent = parent
	end
end

local function savePosition(key, frame)
	if not key then
		return
	end
	App.positions[key] = {
		xScale = frame.Position.X.Scale,
		xOffset = frame.Position.X.Offset,
		yScale = frame.Position.Y.Scale,
		yOffset = frame.Position.Y.Offset,
	}
end

local function registerGlass(object, base, hoverBase)
	local function listener(glass)
		local hovered = object:GetAttribute("PotentHover") == true
		local target = base
		if hovered and hoverBase then
			target = hoverBase
		end
		object.BackgroundTransparency = math.clamp(target + (1 - glass) * 0.45, 0, 0.94)
	end
	App.glassListeners[#App.glassListeners + 1] = listener
	listener(theme.glass)
end

local function registerHover(object, strokeObject)
	connect(object.MouseEnter, function()
		object:SetAttribute("PotentHover", true)
		applyGlass()
		if strokeObject then
			tween(strokeObject, TweenInfo.new(0.14), { Transparency = 0.70 })
		end
	end)
	connect(object.MouseLeave, function()
		object:SetAttribute("PotentHover", false)
		applyGlass()
		if strokeObject then
			tween(strokeObject, TweenInfo.new(0.14), { Transparency = 0.86 })
		end
	end)
end

local activeDrag
local function makeDraggable(frame, handle, positionKey)
	handle.Active = true
	connect(handle.InputBegan, function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		activeDrag = {
			frame = frame,
			start = inputPosition(input),
			origin = frame.Position,
			positionKey = positionKey,
		}
		bringToFront(frame)
	end)
end

connect(UserInputService.InputChanged, function(input)
	if not activeDrag then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local delta = inputPosition(input) - activeDrag.start
	local scale = math.max(rootScale.Scale, 0.05)
	local target = UDim2.new(
		activeDrag.origin.X.Scale,
		activeDrag.origin.X.Offset + delta.X / scale,
		activeDrag.origin.Y.Scale,
		activeDrag.origin.Y.Offset + delta.Y / scale
	)
	tween(activeDrag.frame, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = target,
	})
end)

connect(UserInputService.InputEnded, function(input)
	if not activeDrag then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	savePosition(activeDrag.positionKey, activeDrag.frame)
	activeDrag = nil
end)

-- Window shell.
local widgets = {}

local function createWindow(config)
	local frame = create("CanvasGroup", {
		Name = config.name,
		Size = UDim2.fromOffset(config.width, config.height),
		Position = config.position or UDim2.fromOffset(0, 0),
		BackgroundColor3 = COLORS.window,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
	}, root)
	corner(frame, 12)
	local frameStroke = stroke(frame, 0.86)
	registerGlass(frame, 0.18, 0.14)

	local header = create("Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, 42),
		BackgroundTransparency = 1,
	}, frame)

	local accentMark = create("Frame", {
		Name = "AccentMark",
		Size = UDim2.fromOffset(4, 18),
		Position = UDim2.new(0, 14, 0.5, -9),
		BackgroundColor3 = theme.accent,
		BorderSizePixel = 0,
	}, header)
	corner(accentMark, 2)
	onAccent(function(color)
		accentMark.BackgroundColor3 = color
	end)

	local titleLabel
	if config.titleKey then
		titleLabel = create("TextLabel", {
			Name = "Title",
			Size = UDim2.new(1, -60, 0, 18),
			Position = UDim2.new(0, 24, 0.5, -10),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = 14,
			TextColor3 = COLORS.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, header)
		bindText(titleLabel, config.titleKey)
		if config.subtitleKey then
			local subtitle = create("TextLabel", {
				Name = "Subtitle",
				Size = UDim2.new(1, -60, 0, 12),
				Position = UDim2.new(0, 24, 0.5, 6),
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				TextSize = 9,
				TextColor3 = COLORS.subtext,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, header)
			bindText(subtitle, config.subtitleKey)
		else
			titleLabel.Position = UDim2.new(0, 24, 0, 0)
			titleLabel.Size = UDim2.new(1, -60, 1, 0)
		end
	else
		titleLabel = create("TextLabel", {
			Name = "Title",
			Size = UDim2.new(1, -60, 0, 18),
			Position = UDim2.new(0, 24, 0, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = 14,
			TextColor3 = COLORS.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, header)
		titleLabel.Text = config.title or ""
		titleLabel.Size = UDim2.new(1, -60, 1, 0)
	end

	local minimizeButton
	if config.onMinimize then
		minimizeButton = create("TextButton", {
			Name = "Minimize",
			Size = UDim2.fromOffset(26, 26),
			Position = UDim2.new(1, config.onClose and -66 or -36, 0.5, -13),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 18,
			TextColor3 = COLORS.subtext,
			Text = "–",
			AutoButtonColor = false,
		}, header)
		connect(minimizeButton.MouseEnter, function()
			minimizeButton.TextColor3 = COLORS.text
		end)
		connect(minimizeButton.MouseLeave, function()
			minimizeButton.TextColor3 = COLORS.subtext
		end)
		connect(minimizeButton.MouseButton1Click, config.onMinimize)
	end

	local closeButton
	if config.onClose then
		closeButton = create("TextButton", {
			Name = "Close",
			Size = UDim2.fromOffset(26, 26),
			Position = UDim2.new(1, -36, 0.5, -13),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 18,
			TextColor3 = COLORS.subtext,
			Text = "×",
			AutoButtonColor = false,
		}, header)
		connect(closeButton.MouseEnter, function()
			closeButton.TextColor3 = COLORS.text
		end)
		connect(closeButton.MouseLeave, function()
			closeButton.TextColor3 = COLORS.subtext
		end)
		connect(closeButton.MouseButton1Click, config.onClose)
	end

	local body = create("Frame", {
		Name = "Body",
		Size = UDim2.new(1, 0, 1, -42),
		Position = UDim2.new(0, 0, 0, 42),
		BackgroundTransparency = 1,
	}, frame)

	makeDraggable(frame, header, config.positionKey)

	local widget = {
		Name = config.name,
		Frame = frame,
		Header = header,
		Body = body,
		Title = titleLabel,
		Close = closeButton,
		Minimize = minimizeButton,
		Scale = frame,
	}
	widgets[#widgets + 1] = widget
	return widget
end

-- Floating logo shown while the menu is minimized.
local floatingLogo = create("TextButton", {
	Name = "Logo",
	Size = UDim2.fromOffset(52, 52),
	Position = UDim2.new(1, -22, 1, -22),
	AnchorPoint = Vector2.new(1, 1),
	BackgroundColor3 = COLORS.window,
	BackgroundTransparency = 0.06,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "P",
	Font = Enum.Font.GothamBold,
	TextSize = 22,
	TextColor3 = theme.accent,
	Visible = false,
	ZIndex = 40,
}, root)
corner(floatingLogo, 26)
local logoStroke = stroke(floatingLogo, 0.45)
registerGlass(floatingLogo, 0.10, 0.12)
onAccent(function(color)
	floatingLogo.TextColor3 = color
	logoStroke.Color = color
end)
connect(floatingLogo.MouseEnter, function()
	tween(floatingLogo, TweenInfo.new(0.12), { BackgroundTransparency = 0.0 })
end)
connect(floatingLogo.MouseLeave, function()
	tween(floatingLogo, TweenInfo.new(0.12), { BackgroundTransparency = 0.06 })
end)
connect(floatingLogo.MouseButton1Click, function()
	if App.SetMinimized then
		App:SetMinimized(false)
	end
end)

local function makePressButton(parent, config)
	local button = create("TextButton", {
		Name = config.name or "Button",
		Size = config.size or UDim2.fromOffset(70, 26),
		Position = config.position,
		AnchorPoint = config.anchorPoint or Vector2.zero,
		BackgroundColor3 = config.background or COLORS.control,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = config.font or Enum.Font.GothamMedium,
		TextSize = config.textSize or 12,
		TextColor3 = config.textColor or COLORS.text,
		Text = config.text or "",
	}, parent)
	corner(button, config.radius or 8)
	local buttonStroke = stroke(button, 0.86)
	registerGlass(button, 0.20, 0.14)
	registerHover(button, buttonStroke)
	local buttonScale = create("UIScale", {}, button)
	connect(button.MouseButton1Down, function()
		tween(buttonScale, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 0.96 })
	end)
	connect(button.MouseButton1Up, function()
		tween(buttonScale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 })
	end)
	connect(button.MouseLeave, function()
		tween(buttonScale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 })
	end)
	if config.onClick then
		connect(button.MouseButton1Click, config.onClick)
	end
	return button
end

local function makeSegmented(parent, config)
	local track = create("Frame", {
		Name = config.name or "Segmented",
		Size = config.size or UDim2.new(1, 0, 0, 28),
		Position = config.position,
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
	}, parent)
	corner(track, config.radius or 8)
	registerGlass(track, 0.20, 0.20)

	local highlight = create("Frame", {
		Name = "Highlight",
		Size = UDim2.new(0.5, -4, 1, -4),
		Position = UDim2.new(0, 2, 0, 2),
		BackgroundColor3 = theme.accent,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
	}, track)
	corner(highlight, (config.radius or 8) - 1)
	local highlightStroke = stroke(highlight, 0.55)
	onAccent(function(color)
		highlight.BackgroundColor3 = color
		highlightStroke.Color = color
	end)

	local segments = {}
	local currentIndex = config.default or 1
	local callback = config.callback

	local function setActive(index)
		currentIndex = index
		local targetPosition = UDim2.new(index == 1 and 0 or 0.5, index == 1 and 2 or 2, 0, 2)
		tween(highlight, TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Position = targetPosition,
		})
		for segmentIndex, segment in ipairs(segments) do
			segment.TextColor3 = segmentIndex == index and COLORS.text or COLORS.subtext
		end
	end

	for index, option in ipairs(config.options) do
		local segment = create("TextButton", {
			Name = "Segment" .. index,
			Size = UDim2.new(0.5, 0, 1, 0),
			Position = UDim2.new(index == 1 and 0 or 0.5, 0, 0, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = config.textSize or 12,
			TextColor3 = COLORS.subtext,
			Text = "",
			AutoButtonColor = false,
		}, track)
		bindText(segment, option.key)
		segments[index] = segment
		connect(segment.MouseButton1Click, function()
			if currentIndex == index then
				return
			end
			setActive(index)
			if callback then
				callback(option.value or index)
			end
		end)
	end

	setActive(currentIndex)

	return {
		Frame = track,
		SetIndex = setActive,
		GetIndex = function()
			return currentIndex
		end,
	}
end

-- Main window and tabs.
local mainWindow = createWindow({
	name = "Main",
	width = 580,
	height = 540,
	titleKey = "app.name",
	subtitleKey = "app.subtitle",
	position = UDim2.new(0.5, -290, 0.5, -270),
	positionKey = "main",
	onClose = function()
		App.SetOpen(false)
	end,
	onMinimize = function()
		if App.SetMinimized then
			App:SetMinimized(true)
		end
	end,
})

-- Language chip in the header so the toggle is always one click away.
local languageChip = create("TextButton", {
	Name = "LanguageChip",
	Size = UDim2.fromOffset(30, 22),
	Position = UDim2.new(1, -98, 0.5, -11),
	BackgroundColor3 = COLORS.control,
	BackgroundTransparency = 0.25,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Font = Enum.Font.GothamBold,
	TextSize = 10,
	TextColor3 = theme.accent,
	Text = App.language == "en" and "EN" or "ID",
}, mainWindow.Header)
corner(languageChip, 6)
local languageChipStroke = stroke(languageChip, 0.7)
onAccent(function(color)
	languageChip.TextColor3 = color
	languageChipStroke.Color = color
end)
connect(languageChip.MouseButton1Click, function()
	if App.SetLanguage then
		App:SetLanguage(App.language == "en" and "id" or "en")
	end
end)
App.languageListeners[#App.languageListeners + 1] = function(code)
	languageChip.Text = code == "en" and "EN" or "ID"
end

local tabBar = create("Frame", {
	Name = "Tabs",
	Size = UDim2.new(0, 0, 0, 28),
	Position = UDim2.new(0.5, 0, 0, 7),
	AnchorPoint = Vector2.new(0.5, 0),
	BackgroundTransparency = 1,
	AutomaticSize = Enum.AutomaticSize.X,
}, mainWindow.Header)
create("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
	VerticalAlignment = Enum.VerticalAlignment.Center,
}, tabBar)

local scrolling = create("ScrollingFrame", {
	Name = "Content",
	Position = UDim2.new(0, 14, 0, 10),
	Size = UDim2.new(1, -28, 1, -14),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = COLORS.subtext,
	ScrollBarImageTransparency = 0.45,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
}, mainWindow.Body)

local activeTab
local noResults = create("TextLabel", {
	Name = "NoResults",
	Size = UDim2.new(1, -40, 0, 30),
	Position = UDim2.new(0, 20, 0, 62),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 12,
	TextColor3 = COLORS.subtext,
	TextXAlignment = Enum.TextXAlignment.Center,
	Visible = false,
}, mainWindow.Body)
bindText(noResults, "ui.noResults")

local function setActiveTab(tab, instant)
	if not tab or activeTab == tab then
		return
	end
	local previous = activeTab
	activeTab = tab

	for _, otherTab in ipairs(App.tabs) do
		otherTab:RenderActive(otherTab == tab)
	end

	if previous then
		if instant then
			previous.container.Visible = false
			previous.container.GroupTransparency = 1
		else
			tween(previous.container, TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				GroupTransparency = 1,
			})
			task.delay(0.10, function()
				if activeTab ~= previous then
					previous.container.Visible = false
				end
			end)
		end
	end

	tab.container.Visible = true
	tab.container.Position = UDim2.new(0, 0, 0, instant and 0 or 8)
	tab.container.GroupTransparency = instant and 0 or 1
	if not instant then
		tween(tab.container, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			GroupTransparency = 0,
			Position = UDim2.new(0, 0, 0, 0),
		})
	end

	scrolling.CanvasSize = UDim2.new(0, 0, 0, tab.height + 8)
	scrolling.CanvasPosition = Vector2.new(0, 0)
end

local function makeTab(definition)
	local tab = {
		key = definition.key,
		labelKey = definition.labelKey,
		icon = definition.icon,
		leftCount = 0,
		rightCount = 0,
		height = 0,
		buttons = {},
		cards = {},
	}
	tab.container = create("CanvasGroup", {
		Name = definition.key,
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		GroupTransparency = 0,
		Visible = false,
	}, scrolling)

	tab.left = create("Frame", {
		Name = "LeftColumn",
		Size = UDim2.new(0.5, -6, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, tab.container)
	tab.leftLayout = create("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tab.left)

	tab.right = create("Frame", {
		Name = "RightColumn",
		Size = UDim2.new(0.5, -6, 0, 0),
		Position = UDim2.new(0.5, 6, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, tab.container)
	tab.rightLayout = create("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tab.right)

	function tab:UpdateHeight()
		local height = math.max(self.left.AbsoluteSize.Y, self.right.AbsoluteSize.Y)
		self.height = height
		self.container.Size = UDim2.new(1, 0, 0, height)
		if activeTab == self then
			scrolling.CanvasSize = UDim2.new(0, 0, 0, height + 8)
		end
	end

	function tab:RenderActive(isActive)
		if self.Render then
			self.Render(isActive)
		end
	end

	function tab:NextColumn()
		local column
		if self.leftCount <= self.rightCount then
			column = self.left
			self.leftCount = self.leftCount + 1
		else
			column = self.right
			self.rightCount = self.rightCount + 1
		end
		return column
	end

	App.tabs[#App.tabs + 1] = tab

	connect(tab.left:GetPropertyChangedSignal("AbsoluteSize"), function()
		tab:UpdateHeight()
	end)
	connect(tab.right:GetPropertyChangedSignal("AbsoluteSize"), function()
		tab:UpdateHeight()
	end)

	return tab
end

local function makeTabButton(tab, order)
	local button = create("TextButton", {
		Name = tab.key,
		Size = UDim2.fromOffset(78, 28),
		LayoutOrder = order,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = COLORS.subtext,
		Text = "",
		AutoButtonColor = false,
	}, tabBar)
	bindText(button, tab.labelKey, tab.icon .. "  ")

	local indicator = create("Frame", {
		Name = "Indicator",
		Size = UDim2.new(1, -24, 0, 2),
		Position = UDim2.new(0.5, 0, 1, -2),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = theme.accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, button)
	corner(indicator, 1)
	onAccent(function(color)
		indicator.BackgroundColor3 = color
	end)

	function tab.Render(isActive)
		button.TextColor3 = isActive and COLORS.text or COLORS.subtext
		indicator.BackgroundTransparency = isActive and 0 or 1
	end

	connect(button.MouseEnter, function()
		if activeTab ~= tab then
			button.TextColor3 = COLORS.text
		end
	end)
	connect(button.MouseLeave, function()
		if activeTab ~= tab then
			button.TextColor3 = COLORS.subtext
		end
	end)
	connect(button.MouseButton1Click, function()
		setActiveTab(tab)
		applySearch()
	end)

	tab.button = button
	tab.buttons[#tab.buttons + 1] = button
	return button
end

for index, definition in ipairs(TABS) do
	local tab = makeTab(definition)
	makeTabButton(tab, index)
end

-- Floating search bar.
local searchWindow = create("CanvasGroup", {
	Name = "Search",
	Size = UDim2.fromOffset(400, 38),
	Position = UDim2.new(0.5, -200, 0.5, 290),
	BackgroundColor3 = COLORS.window,
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
}, root)
corner(searchWindow, 8)
local searchStroke = stroke(searchWindow, 0.86)
registerGlass(searchWindow, 0.18, 0.14)
registerHover(searchWindow, searchStroke)
makeDraggable(searchWindow, searchWindow, "search")
widgets[#widgets + 1] = {
	Name = "Search",
	Frame = searchWindow,
}

create("TextLabel", {
	Name = "Icon",
	Size = UDim2.fromOffset(30, 38),
	Position = UDim2.fromOffset(8, 0),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamMedium,
	TextSize = 16,
	TextColor3 = COLORS.subtext,
	Text = "⌕",
	TextXAlignment = Enum.TextXAlignment.Center,
}, searchWindow)

local searchInput = create("TextBox", {
	Name = "Input",
	Size = UDim2.new(1, -50, 1, 0),
	Position = UDim2.fromOffset(40, 0),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 12,
	TextColor3 = COLORS.text,
	PlaceholderColor3 = COLORS.subtext,
	Text = "",
	PlaceholderText = tr("ui.search"),
	TextXAlignment = Enum.TextXAlignment.Left,
	ClearTextOnFocus = false,
}, searchWindow)

connect(searchInput:GetPropertyChangedSignal("Text"), function()
	App.searchQuery = searchInput.Text
	applySearch()
end)

-- Feature card and control primitives.
local Feature = {}
Feature.__index = Feature

local function updateSubHeight(feature, animated)
	if not feature.expanded then
		return
	end
	local target = feature.subLayout.AbsoluteContentSize.Y + 12
	feature.sub.AutomaticSize = Enum.AutomaticSize.None
	local info = TweenInfo.new(animated and 0.24 or 0, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
	tween(feature.sub, info, {
		Size = UDim2.new(1, 0, 0, target),
	})
	if feature.subResizeToken then
		feature.subResizeToken = nil
	end
	feature.subResizeToken = task.delay(0.26, function()
		if feature.expanded then
			feature.sub.AutomaticSize = Enum.AutomaticSize.Y
		end
	end)
end

function Feature:SetExpanded(expanded)
	if self.expanded == expanded then
		return
	end
	self.expanded = expanded
	if self.chevron then
		self.chevron.Text = expanded and "▾" or "▸"
	end

	if self.subTween then
		self.subTween:Cancel()
		self.subTween = nil
	end

	if expanded then
		self.divider.Visible = true
		self.sub.Visible = true
		self.sub.AutomaticSize = Enum.AutomaticSize.None
		self.sub.Size = UDim2.new(1, 0, 0, 0)
		local target = math.max(self.subLayout.AbsoluteContentSize.Y + 12, 1)
		self.subTween = tween(self.sub, TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = UDim2.new(1, 0, 0, target),
		})
		task.delay(0.26, function()
			if self.expanded and not App.dead then
				self.sub.AutomaticSize = Enum.AutomaticSize.Y
			end
		end)
	else
		self.sub.AutomaticSize = Enum.AutomaticSize.None
		local current = self.sub.AbsoluteSize.Y
		if current <= 0 then
			current = self.subLayout.AbsoluteContentSize.Y + 12
		end
		self.sub.Size = UDim2.new(1, 0, 0, current)
		self.subTween = tween(self.sub, TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = UDim2.new(1, 0, 0, 0),
		})
		task.delay(0.26, function()
			if not self.expanded and not App.dead then
				self.sub.Visible = false
				self.divider.Visible = false
			end
		end)
	end
end

function Feature:RenderToggle()
	local enabled = self.enabled
	tween(self.toggleTrack, TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
		BackgroundColor3 = enabled and theme.accent or COLORS.control,
	})
	tween(self.toggleKnob, TweenInfo.new(0.20, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
		Position = enabled and UDim2.new(1, -15, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
	})
end

function Feature:SetEnabled(value, silent)
	if self.enabled == value then
		self:RenderToggle()
		return
	end
	self.enabled = value and true or false
	self:RenderToggle()
	if not silent then
		App:Log(string.format(tr(self.enabled and "log.enabled" or "log.disabled"), tr(self.nameKey)))
	end
	if self.callback then
		local ok, errorMessage = pcall(self.callback, self.enabled)
		if not ok then
			warn("[Potent] " .. self.id .. ": " .. tostring(errorMessage))
		end
	end
end

function Feature:RefreshKeybind()
	if not self.keybind then
		self.keybindBadge.Visible = false
		return
	end
	self.keybindBadge.Visible = true
	self.keybindBadge.Text = shortKeyName(self.keybind)
end

function Feature:SetKeybind(keyCode, silent)
	self.keybind = keyCode
	self:RefreshKeybind()
	if not silent and self.bindPopupRefresh then
		self.bindPopupRefresh()
	end
end

function Feature:Matches(query)
	local haystack = string.lower(tr(self.nameKey) .. " " .. tr(self.descKey))
	return string.find(haystack, query, 1, true) ~= nil
end

function Feature:RefreshText()
	for _, control in pairs(self.controls) do
		if control.RefreshText then
			control:RefreshText()
		end
	end
end

-- Card construction.
local featureOrder = 0

function Feature:AddSlider(config)
	local feature = self
	local row = create("Frame", {
		Name = "Slider_" .. config.id,
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, self.sub)
	local layout = create("UIListLayout", {
		Padding = UDim.new(0, 5),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)

	local top = create("Frame", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
	}, row)
	local title = create("TextLabel", {
		Size = UDim2.new(1, -50, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, top)
	bindText(title, config.nameKey)

	local valueLabel = create("TextLabel", {
		Size = UDim2.fromOffset(50, 16),
		Position = UDim2.new(1, -50, 0, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = theme.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, top)
	onAccent(function(color)
		valueLabel.TextColor3 = color
	end)

	local description
	if config.descriptionKey then
		description = create("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextColor3 = COLORS.subtext,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
		}, row)
		bindText(description, config.descriptionKey)
	end

	local trackContainer = create("Frame", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Active = true,
	}, row)
	local track = create("Frame", {
		Size = UDim2.new(1, 0, 0, 4),
		Position = UDim2.new(0, 0, 0.5, -2),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		Active = true,
	}, trackContainer)
	corner(track, 2)
	registerGlass(track, 0.20, 0.20)
	local fill = create("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = theme.accent,
		BorderSizePixel = 0,
		Active = true,
	}, track)
	corner(fill, 2)
	local thumb = create("Frame", {
		Size = UDim2.fromOffset(10, 10),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = theme.accent,
		BorderSizePixel = 0,
		Active = true,
	}, trackContainer)
	corner(thumb, 5)
	local thumbStroke = stroke(thumb, 0.3)
	thumbStroke.Thickness = 2
	onAccent(function(color)
		fill.BackgroundColor3 = color
		thumb.BackgroundColor3 = color
	end)

	local minimum = config.min or 0
	local maximum = config.max or 1
	local step = config.step or 0.1
	local value = config.default or minimum

	local function render(nextValue)
		value = math.clamp(nextValue, minimum, maximum)
		local alpha = (maximum > minimum) and (value - minimum) / (maximum - minimum) or 0
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		thumb.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = formatNumber(value)
	end

	local function updateFromInput(input)
		local position = inputPosition(input)
		local relative = (position.X - trackContainer.AbsolutePosition.X) / math.max(trackContainer.AbsoluteSize.X, 1)
		local raw = minimum + math.clamp(relative, 0, 1) * (maximum - minimum)
		local stepped = math.floor((raw - minimum) / step + 0.5) * step + minimum
		stepped = math.clamp(tonumber(string.format("%.4f", stepped)) or stepped, minimum, maximum)
		if stepped == value then
			return
		end
		render(stepped)
		feature.values[config.id] = stepped
		if config.callback then
			pcall(config.callback, stepped)
		end
	end

	local control = {
		id = config.id,
		kind = "slider",
		Value = value,
		min = minimum,
		max = maximum,
	}
	function control:SetValue(nextValue)
		render(nextValue)
		feature.values[config.id] = value
		if config.callback then
			local ok, errorMessage = pcall(config.callback, value)
			if not ok then
				warn("[Potent] " .. config.id .. ": " .. tostring(errorMessage))
			end
		end
	end
	control.UpdateFromInput = updateFromInput

	local function beginSlider(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			self.activeSlider = control
			updateFromInput(input)
		end
	end

	connect(trackContainer.InputBegan, beginSlider)
	connect(track.InputBegan, beginSlider)
	connect(fill.InputBegan, beginSlider)
	connect(thumb.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			self.activeSlider = control
		end
	end)

	render(value)
	self.values[config.id] = value
	self.controls[config.id] = control
	if config.callback then
		pcall(config.callback, value)
	end
	return control
end

function Feature:AddCheckbox(config)
	local feature = self
	local row = create("Frame", {
		Name = "Checkbox_" .. config.id,
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		Active = true,
	}, self.sub)

	local textZone = create("Frame", {
		Size = UDim2.new(1, -32, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Active = true,
	}, row)
	local textLayout = create("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, textZone)

	local title = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 15),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, textZone)
	bindText(title, config.nameKey)

	if config.descriptionKey then
		local description = create("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextColor3 = COLORS.subtext,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
		}, textZone)
		bindText(description, config.descriptionKey)
	end

	connect(textZone:GetPropertyChangedSignal("AbsoluteSize"), function()
		row.Size = UDim2.new(1, 0, 0, textZone.AbsoluteSize.Y)
	end)

	local box = create("Frame", {
		Size = UDim2.fromOffset(16, 16),
		Position = UDim2.new(1, -16, 0.5, -8),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		Active = true,
	}, row)
	corner(box, 4)
	local boxStroke = stroke(box, 0.7)
	local check = create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = COLORS.white,
		Text = "✓",
		Visible = false,
	}, box)

	local value = config.default and true or false
	local function render()
		box.BackgroundColor3 = value and theme.accent or COLORS.control
		boxStroke.Color = value and theme.accent or COLORS.white
		check.Visible = value
	end
	onAccent(function(color)
		if value then
			box.BackgroundColor3 = color
			boxStroke.Color = color
		end
	end)

	local control = {
		id = config.id,
		kind = "checkbox",
	}
	function control:SetValue(nextValue)
		value = nextValue and true or false
		render()
		feature.values[config.id] = value
		if config.callback then
			local ok, errorMessage = pcall(config.callback, value)
			if not ok then
				warn("[Potent] " .. config.id .. ": " .. tostring(errorMessage))
			end
		end
	end
	local lastToggle = 0
	local function toggleFromRow(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local now = os.clock()
		if now - lastToggle < 0.12 then
			return
		end
		lastToggle = now
		control:SetValue(not value)
	end
	connect(row.InputBegan, toggleFromRow)
	connect(textZone.InputBegan, toggleFromRow)
	connect(box.InputBegan, toggleFromRow)
	connect(check.InputBegan, toggleFromRow)

	render()
	self.values[config.id] = value
	self.controls[config.id] = control
	if config.callback then
		pcall(config.callback, value)
	end
	return control
end

function Feature:AddDropdown(config)
	local feature = self
	local row = create("Frame", {
		Name = "Dropdown_" .. config.id,
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, self.sub)
	local layout = create("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)

	local top = create("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
	}, row)
	local title = create("TextLabel", {
		Size = UDim2.new(1, -100, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, top)
	bindText(title, config.nameKey)

	local pill = create("TextButton", {
		Size = UDim2.fromOffset(92, 24),
		Position = UDim2.new(1, -92, 0, 0),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		TextColor3 = theme.accent,
		Text = "",
		AutoButtonColor = false,
	}, top)
	corner(pill, 6)
	stroke(pill, 0.8)
	onAccent(function(color)
		pill.TextColor3 = color
	end)

	if config.descriptionKey then
		local description = create("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextColor3 = COLORS.subtext,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
		}, row)
		bindText(description, config.descriptionKey)
	end

	local list = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Visible = false,
		AutomaticSize = Enum.AutomaticSize.Y,
	}, self.sub)
	corner(list, 6)
	padding(list, 4, 4, 4, 4)
	local listLayout = create("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	local selected = config.default or (config.options[1] and config.options[1].value)
	local optionButtons = {}
	local control

	local function findOption(value)
		for _, option in ipairs(config.options) do
			if option.value == value then
				return option
			end
		end
		return config.options[1]
	end

	local function render()
		local option = findOption(selected)
		if option then
			pill.Text = tr(option.key) .. "  ▾"
		end
		for optionValue, button in pairs(optionButtons) do
			button.TextColor3 = optionValue == selected and theme.accent or COLORS.text
		end
	end

	for index, option in ipairs(config.options) do
		local optionButton = create("TextButton", {
			Name = option.value,
			Size = UDim2.new(1, 0, 0, 24),
			LayoutOrder = index,
			BackgroundColor3 = COLORS.hover,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 12,
			TextColor3 = COLORS.text,
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = false,
		}, list)
		bindText(optionButton, option.key, "  ")
		optionButtons[option.value] = optionButton
		connect(optionButton.MouseEnter, function()
			optionButton.BackgroundTransparency = 0.65
		end)
		connect(optionButton.MouseLeave, function()
			optionButton.BackgroundTransparency = 1
		end)
		connect(optionButton.MouseButton1Click, function()
			control:SetValue(option.value)
			list.Visible = false
			updateSubHeight(self, true)
		end)
	end

	connect(pill.MouseButton1Click, function()
		list.Visible = not list.Visible
		updateSubHeight(self, true)
	end)

	control = {
		id = config.id,
		kind = "dropdown",
	}
	function control:SetValue(nextValue)
		local option = findOption(nextValue)
		if not option then
			return
		end
		selected = option.value
		render()
		feature.values[config.id] = selected
		if config.callback then
			local ok, errorMessage = pcall(config.callback, selected)
			if not ok then
				warn("[Potent] " .. config.id .. ": " .. tostring(errorMessage))
			end
		end
	end
	function control:RefreshText()
		render()
	end

	render()
	self.values[config.id] = selected
	self.controls[config.id] = control
	if config.callback then
		pcall(config.callback, selected)
	end
	return control
end

function Feature:AddButton(config)
	local row = create("Frame", {
		Name = "Button_" .. config.id,
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
	}, self.sub)

	local title = create("TextLabel", {
		Size = UDim2.new(1, -104, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	bindText(title, config.nameKey)

	local button = makePressButton(row, {
		Name = config.id,
		Size = UDim2.fromOffset(92, 26),
		Position = UDim2.new(1, -92, 0.5, -13),
		Text = tr(config.nameKey),
		textSize = 11,
		onClick = config.callback,
	})
	onAccent(function(color)
		button.TextColor3 = color
	end)

	self.controls[config.id] = {
		id = config.id,
		kind = "button",
		SetValue = function()
			-- Buttons hold no state.
		end,
		RefreshText = function()
			button.Text = tr(config.nameKey)
		end,
	}
	return button
end

function Feature:AddFeature(config)
	local feature = setmetatable({
		id = config.id,
		nameKey = config.nameKey,
		descKey = config.descKey,
		enabled = false,
		keybind = config.keybind,
		bindMode = config.bindMode or "Toggle",
		callback = config.callback,
		controls = {},
		values = {},
	}, Feature)

	featureOrder = featureOrder + 1
	feature.order = featureOrder
	local column = self:NextColumn()
	feature.tab = self

	local card = create("Frame", {
		Name = config.id,
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundColor3 = COLORS.card,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.Y,
		ClipsDescendants = true,
		LayoutOrder = feature.order,
	}, column)
	local headerIgnoreUntil = 0
	corner(card, 8)
	feature.card = card
	feature.cardStroke = stroke(card, 0.86)
	registerGlass(card, 0.24, 0.14)
	registerHover(card, feature.cardStroke)
	connect(card.MouseEnter, function()
		tween(card, TweenInfo.new(0.14), { BackgroundColor3 = COLORS.hover })
	end)
	connect(card.MouseLeave, function()
		tween(card, TweenInfo.new(0.14), { BackgroundColor3 = COLORS.card })
	end)
	self.cards[#self.cards + 1] = card

	local cardLayout = create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, card)

	local header = create("Frame", {
		Name = "HeaderRow",
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Active = true,
	}, card)
	padding(header, 12, 12, 12, 12)

	local textZone = create("Frame", {
		Size = UDim2.new(1, -44, 0, 0),
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Active = true,
	}, header)
	local textLayout = create("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, textZone)

	local titleRow = create("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
	}, textZone)
	local titleRowLayout = create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, titleRow)

	local chevron = create("TextButton", {
		Name = "Chevron",
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = COLORS.subtext,
		Text = "▸",
		AutoButtonColor = false,
		LayoutOrder = 0,
	}, titleRow)
	feature.chevron = chevron

	local title = create("TextLabel", {
		Size = UDim2.fromOffset(0, 18),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutomaticSize = Enum.AutomaticSize.X,
		Active = false,
		LayoutOrder = 1,
	}, titleRow)
	bindText(title, feature.nameKey)

	local keybindBadge = create("TextButton", {
		Size = UDim2.fromOffset(0, 16),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = theme.accent,
		Text = "",
		Visible = false,
		AutoButtonColor = false,
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
	}, titleRow)
	corner(keybindBadge, 4)
	padding(keybindBadge, 5, 0, 5, 0)
	local badgeStroke = stroke(keybindBadge, 0.82)
	onAccent(function(color)
		keybindBadge.TextColor3 = color
		badgeStroke.Color = color
	end)
	feature.keybindBadge = keybindBadge
	connect(keybindBadge.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			headerIgnoreUntil = os.clock() + 0.30
		end
	end)
	connect(keybindBadge.MouseButton1Click, function()
		headerIgnoreUntil = os.clock() + 0.30
		if App.OpenKeybind then
			App.OpenKeybind(feature)
		end
	end)

	local description = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextColor3 = COLORS.subtext,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Active = false,
	}, textZone)
	bindText(description, feature.descKey)

	connect(textZone:GetPropertyChangedSignal("AbsoluteSize"), function()
		header.Size = UDim2.new(1, 0, 0, textZone.AbsoluteSize.Y + 24)
	end)

	local toggleTrack = create("Frame", {
		Name = "Toggle",
		Size = UDim2.fromOffset(34, 18),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		Active = true,
	}, header)
	corner(toggleTrack, 9)
	local toggleStroke = stroke(toggleTrack, 0.75)
	registerGlass(toggleTrack, 0.20, 0.20)
	registerHover(toggleTrack, toggleStroke)
	local toggleKnob = create("Frame", {
		Name = "Knob",
		Size = UDim2.fromOffset(12, 12),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		BackgroundColor3 = COLORS.white,
		BorderSizePixel = 0,
		Active = false,
	}, toggleTrack)
	corner(toggleKnob, 6)
	feature.toggleTrack = toggleTrack
	feature.toggleKnob = toggleKnob
	onAccent(function(color)
		if feature.enabled then
			toggleTrack.BackgroundColor3 = color
		end
	end)

	local lastToggleAt = 0
	local function clickToggle(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			local now = os.clock()
			if now - lastToggleAt < 0.12 then
				return
			end
			lastToggleAt = now
			headerIgnoreUntil = now + 0.20
			feature:SetEnabled(not feature.enabled)
		end
	end
	connect(toggleTrack.InputBegan, clickToggle)

	local lastChevronAt = 0
	connect(chevron.InputBegan, function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local now = os.clock()
		if now - lastChevronAt < 0.12 then
			return
		end
		lastChevronAt = now
		headerIgnoreUntil = now + 0.20
		feature:SetExpanded(not feature.expanded)
	end)

	local lastHeaderAt = 0
	local function headerInput(input)
		local now = os.clock()
		if now < headerIgnoreUntil or now - lastHeaderAt < 0.12 then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			lastHeaderAt = now
			feature:SetEnabled(not feature.enabled)
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			lastHeaderAt = now
			feature:SetExpanded(not feature.expanded)
		elseif input.UserInputType == Enum.UserInputType.MouseButton3 then
			if App.OpenKeybind then
				App.OpenKeybind(feature)
			end
		end
	end
	connect(textZone.InputBegan, headerInput)

	local divider = create("Frame", {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = COLORS.white,
		BackgroundTransparency = 0.90,
		BorderSizePixel = 0,
		LayoutOrder = 2,
		Visible = false,
	}, card)

	local sub = create("Frame", {
		Name = "SubSettings",
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
		Visible = false,
	}, card)
	padding(sub, 12, 0, 12, 12)
	local subLayout = create("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, sub)
	feature.sub = sub
	feature.subLayout = subLayout
	feature.divider = divider
	feature.header = header
	feature.activeSlider = nil

	feature:RenderToggle()
	feature:RefreshKeybind()
	feature:SetEnabled(config.default or false, true)

	App.features[#App.features + 1] = feature
	App.featureById[feature.id] = feature
	return feature
end

-- A card is created through Tab:AddFeature.
function makeFeature(tab, config)
	return Feature.AddFeature(tab, config)
end

-- Search filtering.
function applySearch()
	local query = string.lower(App.searchQuery or "")
	local visibleByTab = {}
	for _, feature in ipairs(App.features) do
		local matches = query == "" or feature:Matches(query)
		feature.card.Visible = matches
		if matches then
			visibleByTab[feature.tab.key] = (visibleByTab[feature.tab.key] or 0) + 1
		end
	end
	for _, tab in ipairs(App.tabs) do
		tab:UpdateHeight()
	end
	if activeTab then
		noResults.Visible = query ~= "" and (visibleByTab[activeTab.key] or 0) == 0
	end
end

-- Strings used by the floating panels.
local EXTRA_STRINGS = {
	en = {
		["ui.you"] = "You",
		["ui.config"] = "Config",
		["ui.configHint"] = "Export the current setup, or paste a config below and import it.",
		["ui.export"] = "Export",
		["ui.copy"] = "Copy",
		["ui.import"] = "Import",
		["ui.clear"] = "Clear",
		["ui.done"] = "Done",
		["log.copied"] = "Copied to clipboard.",
		["log.imported"] = "Config imported.",
		["log.importFailed"] = "Import failed.",
		["log.savedFile"] = "Config written to file.",
		["log.loadedFile"] = "Config loaded from file.",
		["log.fileMissing"] = "No saved config found.",
		["log.themeFull"] = "Theme list is full.",
		["log.menuKey"] = "Menu key set.",
	},
	id = {
		["ui.you"] = "Kamu",
		["ui.config"] = "Config",
		["ui.configHint"] = "Ekspor pengaturan sekarang, atau tempel config di bawah lalu impor.",
		["ui.export"] = "Ekspor",
		["ui.copy"] = "Salin",
		["ui.import"] = "Impor",
		["ui.clear"] = "Hapus",
		["ui.done"] = "Selesai",
		["log.copied"] = "Disalin ke clipboard.",
		["log.imported"] = "Config diimpor.",
		["log.importFailed"] = "Impor gagal.",
		["log.savedFile"] = "Config ditulis ke file.",
		["log.loadedFile"] = "Config dimuat dari file.",
		["log.fileMissing"] = "Config tersimpan tidak ditemukan.",
		["log.themeFull"] = "Daftar tema penuh.",
		["log.menuKey"] = "Tombol menu diatur.",
	},
}

for language, pack in pairs(EXTRA_STRINGS) do
	for key, value in pairs(pack) do
		STRINGS[language][key] = value
	end
end

-- A compact slider for panel settings.
local function makeCompactSlider(parent, config)
	local holder = create("Frame", {
		Name = config.name or "CompactSlider",
		Size = UDim2.new(1, 0, 0, 32),
		Position = config.position,
		BackgroundTransparency = 1,
	}, parent)

	local label = create("TextLabel", {
		Size = UDim2.new(1, -46, 0, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, holder)
	bindText(label, config.nameKey)

	local valueLabel = create("TextLabel", {
		Size = UDim2.fromOffset(46, 14),
		Position = UDim2.new(1, -46, 0, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = theme.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, holder)
	onAccent(function(color)
		valueLabel.TextColor3 = color
	end)

	local track = create("Frame", {
		Size = UDim2.new(1, 0, 0, 4),
		Position = UDim2.new(0, 0, 0, 22),
		BackgroundColor3 = COLORS.control,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Active = true,
	}, holder)
	corner(track, 2)
	registerGlass(track, 0.2, 0.2)

	local fill = create("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = theme.accent,
		BorderSizePixel = 0,
		Active = true,
	}, track)
	corner(fill, 2)

	local thumb = create("Frame", {
		Size = UDim2.fromOffset(10, 10),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = theme.accent,
		BorderSizePixel = 0,
		Active = true,
	}, track)
	corner(thumb, 5)
	stroke(thumb, 0.3).Thickness = 2
	onAccent(function(color)
		fill.BackgroundColor3 = color
		thumb.BackgroundColor3 = color
	end)

	local minimum = config.min or 0
	local maximum = config.max or 1
	local step = config.step or 0.05
	local value = config.default or minimum

	local function render(nextValue)
		value = math.clamp(nextValue, minimum, maximum)
		local alpha = (maximum > minimum) and (value - minimum) / (maximum - minimum) or 0
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		thumb.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = formatNumber(value)
	end

	local function applyInput(input)
		local relative = (inputPosition(input).X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
		local raw = minimum + math.clamp(relative, 0, 1) * (maximum - minimum)
		local stepped = math.floor((raw - minimum) / step + 0.5) * step + minimum
		stepped = math.clamp(tonumber(string.format("%.4f", stepped)) or stepped, minimum, maximum)
		if stepped == value then
			return
		end
		render(stepped)
		if config.callback then
			pcall(config.callback, stepped)
		end
	end

	connect(track.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			App.compactSlider = { Apply = applyInput }
			applyInput(input)
		end
	end)
	connect(fill.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			App.compactSlider = { Apply = applyInput }
			applyInput(input)
		end
	end)
	connect(thumb.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			App.compactSlider = { Apply = applyInput }
		end
	end)

	render(value)
	local slider = {}
	function slider:SetValue(nextValue)
		render(nextValue)
		if config.callback then
			pcall(config.callback, value)
		end
	end
	return slider
end

-- Shared drag handling for the compact sliders and the HSV picker.
connect(UserInputService.InputChanged, function(input)
	if App.dead then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	if App.compactSlider then
		App.compactSlider.Apply(input)
	end
	if App.activePicker then
		App.activePicker.Apply(input)
	end
	for _, feature in ipairs(App.features) do
		local active = feature.activeSlider
		if active and active.UpdateFromInput then
			active.UpdateFromInput(input)
		end
	end
end)

connect(UserInputService.InputEnded, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		App.compactSlider = nil
		App.activePicker = nil
		for _, feature in ipairs(App.features) do
			feature.activeSlider = nil
		end
	end
end)

-- Info widget.
local infoWindow = create("CanvasGroup", {
	Name = "Info",
	Size = UDim2.fromOffset(250, 128),
	Position = UDim2.new(0, 14, 1, -146),
	BackgroundColor3 = COLORS.window,
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
}, root)
corner(infoWindow, 10)
stroke(infoWindow, 0.86)
registerGlass(infoWindow, 0.16, 0.12)
makeDraggable(infoWindow, infoWindow, "info")

local avatarFrame = create("Frame", {
	Name = "Avatar",
	Size = UDim2.fromOffset(38, 38),
	Position = UDim2.fromOffset(12, 12),
	BackgroundColor3 = COLORS.control,
	BorderSizePixel = 0,
}, infoWindow)
corner(avatarFrame, 9)
stroke(avatarFrame, 0.7)
local avatarImage = create("ImageLabel", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Image = "",
}, avatarFrame)
corner(avatarImage, 9)

task.spawn(function()
	local ok, content = pcall(function()
		return Players:GetUserThumbnailAsync(localPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
	end)
	if ok and content and not App.dead then
		avatarImage.Image = content
	end
end)

create("TextLabel", {
	Size = UDim2.new(1, -64, 0, 16),
	Position = UDim2.fromOffset(58, 10),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	TextColor3 = COLORS.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Text = localPlayer.DisplayName,
}, infoWindow)

local versionLabel = create("TextLabel", {
	Size = UDim2.new(1, -64, 0, 12),
	Position = UDim2.fromOffset(58, 26),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 10,
	TextColor3 = COLORS.subtext,
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = tr("ui.version") .. " " .. VERSION,
}, infoWindow)
App.languageListeners[#App.languageListeners + 1] = function()
	versionLabel.Text = tr("ui.version") .. " " .. VERSION
end

local menuBadge = create("TextButton", {
	Name = "MenuKey",
	Size = UDim2.fromOffset(132, 18),
	Position = UDim2.fromOffset(58, 42),
	BackgroundColor3 = COLORS.control,
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	Font = Enum.Font.GothamMedium,
	TextSize = 10,
	TextColor3 = theme.accent,
	Text = "",
	AutoButtonColor = false,
}, infoWindow)
corner(menuBadge, 4)
padding(menuBadge, 6, 0, 6, 0)
onAccent(function(color)
	menuBadge.TextColor3 = color
end)

local minimizeBadge = create("TextButton", {
	Name = "MinimizeKey",
	Size = UDim2.fromOffset(132, 18),
	Position = UDim2.fromOffset(58, 62),
	BackgroundColor3 = COLORS.control,
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
	Font = Enum.Font.GothamMedium,
	TextSize = 10,
	TextColor3 = theme.accent,
	Text = "",
	AutoButtonColor = false,
}, infoWindow)
corner(minimizeBadge, 4)
padding(minimizeBadge, 6, 0, 6, 0)
onAccent(function(color)
	minimizeBadge.TextColor3 = color
end)

function App.RefreshMenuBadge()
	menuBadge.Text = tr("ui.menuKey") .. "  " .. shortKeyName(App.menuKey)
	minimizeBadge.Text = tr("ui.minimizeKey") .. "  " .. shortKeyName(App.minimizeKey)
end
App.RefreshMenuBadge()
App.languageListeners[#App.languageListeners + 1] = App.RefreshMenuBadge
connect(menuBadge.MouseButton1Click, function()
	if App.OpenKeybind then
		App.OpenKeybind(nil)
	end
end)
connect(minimizeBadge.MouseButton1Click, function()
	if App.OpenKeybind then
		App.OpenKeybind(nil, "minimize")
	end
end)

local languageSwitch = makeSegmented(infoWindow, {
	name = "Language",
	size = UDim2.fromOffset(112, 24),
	position = UDim2.fromOffset(12, 94),
	options = {
		{ key = "lang.en", value = "en" },
		{ key = "lang.id", value = "id" },
	},
	default = App.language == "en" and 1 or 2,
	textSize = 11,
	callback = function(value)
		if App.SetLanguage then
			App.SetLanguage(value)
		end
	end,
})

local iconButtons = {
	{ id = "activity", text = "≡", callback = function()
		if App.TogglePanel then
			App.TogglePanel("activity")
		end
	end },
	{ id = "theme", text = "◐", callback = function()
		if App.TogglePanel then
			App.TogglePanel("theme")
		end
	end },
	{ id = "config", text = "⌘", callback = function()
		if App.OpenConfig then
			App.OpenConfig()
		end
	end },
	{ id = "unload", text = "⏻", danger = true, callback = function()
		if App.Destroy then
			App:Destroy()
		end
	end },
}

for index, icon in ipairs(iconButtons) do
	local button = makePressButton(infoWindow, {
		Name = icon.id,
		Size = UDim2.fromOffset(20, 24),
		Position = UDim2.fromOffset(132 + (index - 1) * 26, 94),
		Text = icon.text,
		textSize = 12,
		textColor = icon.danger and COLORS.danger or COLORS.subtext,
		background = COLORS.control,
		radius = 6,
		onClick = icon.callback,
	})
	connect(button.MouseEnter, function()
		button.TextColor3 = icon.danger and COLORS.danger or COLORS.text
	end)
	connect(button.MouseLeave, function()
		button.TextColor3 = icon.danger and COLORS.danger or COLORS.subtext
	end)
end

-- Theme manager.
local PRESETS = {
	{ key = "theme.red", color = Color3.fromRGB(255, 92, 92) },
	{ key = "theme.orange", color = Color3.fromRGB(255, 159, 67) },
	{ key = "theme.yellow", color = Color3.fromRGB(255, 209, 102) },
	{ key = "theme.green", color = Color3.fromRGB(110, 231, 168) },
	{ key = "theme.cyan", color = Color3.fromRGB(95, 225, 230) },
	{ key = "theme.blue", color = Color3.fromRGB(115, 145, 255) },
	{ key = "theme.purple", color = Color3.fromRGB(176, 124, 255) },
	{ key = "theme.white", color = Color3.fromRGB(255, 255, 255) },
}

local themeWindow = createWindow({
	name = "ThemePanel",
	width = 280,
	height = 352,
	titleKey = "ui.themes",
	position = UDim2.new(1, -302, 0.5, -176),
	positionKey = "theme",
	onClose = function()
		App.panels.theme = false
		App:SyncPanels()
	end,
})

local swatches = {}
local presetRow = create("Frame", {
	Size = UDim2.new(1, -24, 0, 26),
	Position = UDim2.fromOffset(12, 8),
	BackgroundTransparency = 1,
}, themeWindow.Body)

local function refreshSwatches()
	for _, entry in ipairs(swatches) do
		local active = entry.color == theme.accent
		entry.stroke.Transparency = active and 0 or 0.82
		entry.stroke.Thickness = active and 2 or 1
	end
end

for index, preset in ipairs(PRESETS) do
	local swatch = create("TextButton", {
		Name = preset.key,
		Size = UDim2.fromOffset(26, 26),
		Position = UDim2.fromOffset((index - 1) * 32, 0),
		BackgroundColor3 = preset.color,
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
	}, presetRow)
	corner(swatch, 6)
	local swatchStroke = stroke(swatch, 0.82)
	swatchStroke.Color = COLORS.white
	swatches[#swatches + 1] = {
		color = preset.color,
		stroke = swatchStroke,
	}
	connect(swatch.MouseButton1Click, function()
		setAccent(preset.color, true)
	end)
end
onAccent(refreshSwatches)

local customRow = create("Frame", {
	Name = "CustomThemes",
	Size = UDim2.new(1, -24, 0, 26),
	Position = UDim2.fromOffset(12, 40),
	BackgroundTransparency = 1,
}, themeWindow.Body)

local function rebuildCustomSwatches()
	for _, child in ipairs(customRow:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	for index, hex in ipairs(App.customThemes) do
		local ok, color = pcall(Color3.fromHex, hex)
		if ok and color then
			local swatch = create("TextButton", {
				Name = "Custom" .. index,
				Size = UDim2.fromOffset(26, 26),
				Position = UDim2.fromOffset((index - 1) * 32, 0),
				BackgroundColor3 = color,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				Visible = index <= 7,
			}, customRow)
			corner(swatch, 6)
			local swatchStroke = stroke(swatch, 0.82)
			swatchStroke.Color = COLORS.white
			connect(swatch.MouseButton1Click, function()
				setAccent(color, true)
			end)
		end
	end
end

-- Saturation/value square.
local svFrame = create("Frame", {
	Name = "SaturationValue",
	Size = UDim2.new(1, -24, 0, 104),
	Position = UDim2.fromOffset(12, 76),
	BackgroundColor3 = Color3.fromHSV(theme.hue, 1, 1),
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true,
}, themeWindow.Body)
corner(svFrame, 6)

local whiteOverlay = create("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = COLORS.white,
	BorderSizePixel = 0,
}, svFrame)
create("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, whiteOverlay)

for index = 1, 12 do
	local shade = create("Frame", {
		Size = UDim2.new(1, 0, 1 / 12, 1),
		Position = UDim2.fromScale(0, (index - 1) / 12),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.92 - (index - 1) * 0.072,
		BorderSizePixel = 0,
	}, svFrame)
	shade.ZIndex = 2
end

local svDot = create("Frame", {
	Size = UDim2.fromOffset(8, 8),
	AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundColor3 = COLORS.white,
	BorderSizePixel = 0,
	ZIndex = 5,
}, svFrame)
corner(svDot, 4)
local svDotStroke = stroke(svDot, 0.1)
svDotStroke.Thickness = 1.5

-- Hue strip.
local hueFrame = create("Frame", {
	Name = "Hue",
	Size = UDim2.new(1, -24, 0, 12),
	Position = UDim2.fromOffset(12, 188),
	BackgroundColor3 = COLORS.white,
	BorderSizePixel = 0,
	Active = true,
}, themeWindow.Body)
corner(hueFrame, 6)
do
	local stops = {}
	for index = 0, 6 do
		stops[#stops + 1] = ColorSequenceKeypoint.new(index / 6, Color3.fromHSV(index / 6, 1, 1))
	end
	create("UIGradient", {
		Color = ColorSequence.new(stops),
	}, hueFrame)
end
local hueDot = create("Frame", {
	Size = UDim2.fromOffset(6, 16),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(theme.hue, 0, 0.5, 0),
	BackgroundColor3 = COLORS.white,
	BorderSizePixel = 0,
	ZIndex = 5,
}, hueFrame)
corner(hueDot, 3)
local hueDotStroke = stroke(hueDot, 0.1)
hueDotStroke.Thickness = 1.5

local function syncPicker()
	local hue = math.clamp(theme.hue, 0, 1)
	svFrame.BackgroundColor3 = Color3.fromHSV(hue, 1, 1)
	svDot.Position = UDim2.fromScale(theme.saturation, 1 - theme.value)
	hueDot.Position = UDim2.new(hue, 0, 0.5, 0)
end

local function updateSv(input)
	local position = inputPosition(input)
	local relativeX = math.clamp((position.X - svFrame.AbsolutePosition.X) / math.max(svFrame.AbsoluteSize.X, 1), 0, 1)
	local relativeY = math.clamp((position.Y - svFrame.AbsolutePosition.Y) / math.max(svFrame.AbsoluteSize.Y, 1), 0, 1)
	theme.saturation = relativeX
	theme.value = 1 - relativeY
	setAccent(Color3.fromHSV(theme.hue, theme.saturation, theme.value), false, true)
end

local function updateHue(input)
	local relative = math.clamp((inputPosition(input).X - hueFrame.AbsolutePosition.X) / math.max(hueFrame.AbsoluteSize.X, 1), 0, 1)
	theme.hue = relative
	setAccent(Color3.fromHSV(theme.hue, theme.saturation, theme.value), false, true)
end

connect(svFrame.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		App.activePicker = { Apply = updateSv }
		updateSv(input)
	end
end)
connect(svDot.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		App.activePicker = { Apply = updateSv }
		updateSv(input)
	end
end)
connect(hueFrame.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		App.activePicker = { Apply = updateHue }
		updateHue(input)
	end
end)
connect(hueDot.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		App.activePicker = { Apply = updateHue }
		updateHue(input)
	end
end)

onAccent(syncPicker)
syncPicker()

local glassSlider = makeCompactSlider(themeWindow.Body, {
	name = "Glass",
	nameKey = "ui.glass",
	position = UDim2.fromOffset(12, 208),
	min = 0.3,
	max = 1,
	step = 0.05,
	default = theme.glass,
	callback = function(value)
		theme.glass = value
		applyGlass()
	end,
})

local saveThemeButton = makePressButton(themeWindow.Body, {
	Name = "SaveTheme",
	Size = UDim2.fromOffset(122, 26),
	Position = UDim2.fromOffset(12, 252),
	Text = "",
	textSize = 11,
	onClick = function()
		local hex = theme.accent:ToHex()
		for _, existing in ipairs(App.customThemes) do
			if existing == hex then
				return
			end
		end
		if #App.customThemes >= 7 then
			App:Log(tr("log.themeFull"))
			return
		end
		App.customThemes[#App.customThemes + 1] = hex
		rebuildCustomSwatches()
		App:Log(tr("log.themeSaved"))
	end,
})
bindText(saveThemeButton, "ui.saveCurrent")

local openConfigButton = makePressButton(themeWindow.Body, {
	Name = "Config",
	Size = UDim2.fromOffset(122, 26),
	Position = UDim2.fromOffset(142, 252),
	Text = "",
	textSize = 11,
	onClick = function()
		if App.OpenConfig then
			App.OpenConfig()
		end
	end,
})
bindText(openConfigButton, "ui.config")

rebuildCustomSwatches()

-- Config panel.
local configWindow = createWindow({
	name = "ConfigPanel",
	width = 380,
	height = 250,
	titleKey = "ui.config",
	position = UDim2.new(0.5, -190, 0.5, -125),
	positionKey = "config",
	onClose = function()
		App.panels.config = false
		App:SyncPanels()
	end,
})

local configHint = create("TextLabel", {
	Size = UDim2.new(1, -32, 0, 0),
	Position = UDim2.fromOffset(16, 8),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 10,
	TextColor3 = COLORS.subtext,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextWrapped = true,
	AutomaticSize = Enum.AutomaticSize.Y,
}, configWindow.Body)
bindText(configHint, "ui.configHint")

local configBox = create("TextBox", {
	Name = "Payload",
	Size = UDim2.new(1, -32, 0, 92),
	Position = UDim2.fromOffset(16, 42),
	BackgroundColor3 = COLORS.control,
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
	Font = Enum.Font.Code,
	TextSize = 10,
	TextColor3 = COLORS.text,
	PlaceholderColor3 = COLORS.subtext,
	PlaceholderText = "{}",
	Text = "",
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextWrapped = true,
	MultiLine = true,
	ClearTextOnFocus = false,
}, configWindow.Body)
corner(configBox, 6)
stroke(configBox, 0.8)

local function requireConfigText()
	if configBox.Text ~= "" then
		return configBox.Text
	end
	local encoded = HttpService:JSONEncode(App:Serialize())
	configBox.Text = encoded
	return encoded
end

-- Clipboard and config storage, with fallbacks for executors without file APIs.
local memoryConfig

local function copyToClipboard(text)
	if env.clipboard then
		local ok = pcall(env.clipboard, text)
		if ok then
			App:Log(tr("log.copied"))
			return
		end
	end
	App:Log(tr("log.copyUnsupported"))
end

local configActions = {
	{ key = "ui.export", callback = function()
		local encoded = HttpService:JSONEncode(App:Serialize())
		configBox.Text = encoded
		copyToClipboard(encoded)
	end },
	{ key = "ui.copy", callback = function()
		copyToClipboard(requireConfigText())
	end },
	{ key = "ui.import", callback = function()
		if configBox.Text == "" then
			App:Log(tr("log.importFailed"))
			return
		end
		local ok, errorMessage = pcall(function()
			local decoded = HttpService:JSONDecode(configBox.Text)
			App:ApplyConfig(decoded)
		end)
		if ok then
			App:Log(tr("log.imported"))
		else
			App:Log(tr("log.importFailed") .. " " .. tostring(errorMessage))
		end
	end },
	{ key = "ui.saveConfig", callback = function()
		local encoded = HttpService:JSONEncode(App:Serialize())
		if env.writeFile then
			local ok = pcall(env.writeFile, CONFIG_FILE, encoded)
			if ok then
				App:Log(tr("log.savedFile"))
			else
				App:Log(tr("log.importFailed"))
			end
		else
			memoryConfig = encoded
			App:Log(tr("log.savedMemory"))
		end
	end },
	{ key = "ui.loadConfig", callback = function()
		if not (env.fileExists and env.readFile) then
			if not memoryConfig then
				App:Log(tr("log.fileMissing"))
				return
			end
			local ok = pcall(function()
				App:ApplyConfig(HttpService:JSONDecode(memoryConfig))
			end)
			App:Log(ok and tr("log.loadedMemory") or tr("log.importFailed"))
			return
		end
		local exists = false
		pcall(function()
			exists = env.fileExists(CONFIG_FILE)
		end)
		if not exists then
			App:Log(tr("log.fileMissing"))
			return
		end
		local ok, errorMessage = pcall(function()
			local decoded = HttpService:JSONDecode(env.readFile(CONFIG_FILE))
			App:ApplyConfig(decoded)
		end)
		if ok then
			App:Log(tr("log.loadedFile"))
		else
			App:Log(tr("log.importFailed") .. " " .. tostring(errorMessage))
		end
	end },
}

for index, action in ipairs(configActions) do
	local button = makePressButton(configWindow.Body, {
		Name = action.key,
		Size = UDim2.fromOffset(64, 26),
		Position = UDim2.fromOffset(16 + (index - 1) * 70, 146),
		Text = "",
		textSize = 10,
		onClick = action.callback,
	})
	bindText(button, action.key)
end

-- Activity and chat panel.
local textChatService
pcall(function()
	textChatService = game:GetService("TextChatService")
end)

local activityWindow = createWindow({
	name = "ActivityPanel",
	width = 330,
	height = 214,
	titleKey = "ui.activity",
	position = UDim2.new(1, -346, 1, -236),
	positionKey = "activity",
	onClose = function()
		App.panels.activity = false
		App:SyncPanels()
	end,
})

local chatList = create("ScrollingFrame", {
	Name = "Messages",
	Size = UDim2.new(1, -24, 0, 114),
	Position = UDim2.fromOffset(12, 6),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 2,
	ScrollBarImageColor3 = COLORS.subtext,
	ScrollBarImageTransparency = 0.5,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, activityWindow.Body)
create("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, chatList)
padding(chatList, 0, 0, 6, 0)

local chatRows = {}

local function trimChat()
	while #chatRows > 60 do
		local oldest = table.remove(chatRows, 1)
		if oldest then
			oldest:Destroy()
		end
	end
end

App.chatAppend = function(text, selfMessage)
	local row = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextColor3 = selfMessage and COLORS.text or COLORS.subtext,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = "[" .. os.date("%H:%M") .. "]  " .. tostring(text),
	}, chatList)
	chatRows[#chatRows + 1] = row
	trimChat()
	task.defer(function()
		if chatList and chatList.Parent then
			chatList.CanvasPosition = Vector2.new(0, math.max(0, chatList.AbsoluteCanvasSize.Y - chatList.AbsoluteSize.Y))
		end
	end)
end

for _, entry in ipairs(App.pendingLogs) do
	App.chatAppend(entry.text, entry.selfMessage)
end
App.pendingLogs = {}

local chatInput = create("TextBox", {
	Name = "Message",
	Size = UDim2.new(1, -82, 0, 26),
	Position = UDim2.fromOffset(12, 136),
	BackgroundColor3 = COLORS.control,
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextColor3 = COLORS.text,
	PlaceholderColor3 = COLORS.subtext,
	PlaceholderText = tr("ui.messagePlaceholder"),
	Text = "",
	TextXAlignment = Enum.TextXAlignment.Left,
	ClearTextOnFocus = false,
}, activityWindow.Body)
corner(chatInput, 6)
padding(chatInput, 8, 0, 8, 0)
stroke(chatInput, 0.8)

local sendChatButton = makePressButton(activityWindow.Body, {
	Name = "Send",
	Size = UDim2.fromOffset(58, 26),
	Position = UDim2.new(1, -70, 0, 136),
	Text = "",
	textSize = 11,
})

local function sendChat()
	local message = chatInput.Text
	if message == "" then
		return
	end
	chatInput.Text = ""
	App:Log(tr("ui.you") .. ": " .. message, true)
	task.spawn(function()
		if not textChatService then
			return
		end
		pcall(function()
			local channels = textChatService:FindFirstChild("TextChannels")
			local channel = channels and channels:FindFirstChild("RBXGeneral")
			if channel and channel:IsA("TextChannel") then
				channel:SendAsync(message)
			end
		end)
	end)
end

connect(sendChatButton.MouseButton1Click, sendChat)
connect(chatInput.FocusLost, function(enterPressed)
	if enterPressed then
		sendChat()
	end
end)
bindText(sendChatButton, "ui.send")
App.languageListeners[#App.languageListeners + 1] = function()
	chatInput.PlaceholderText = tr("ui.messagePlaceholder")
end

-- Keybind editor.
local keybindWindow = createWindow({
	name = "KeybindPanel",
	width = 300,
	height = 210,
	titleKey = "ui.keybindTitle",
	position = UDim2.new(0.5, -150, 0.5, -105),
	positionKey = "keybind",
	onClose = function()
		App.panels.keybind = false
		App.listening = false
		App.bindingKind = nil
		App.bindingFeature = nil
		App:SyncPanels()
	end,
})

local keybindFeatureLabel = create("TextLabel", {
	Size = UDim2.new(1, -28, 0, 18),
	Position = UDim2.fromOffset(14, 10),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamMedium,
	TextSize = 14,
	TextColor3 = COLORS.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Text = "",
}, keybindWindow.Body)

local keybindHint = create("TextLabel", {
	Size = UDim2.new(1, -28, 0, 14),
	Position = UDim2.fromOffset(14, 30),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 10,
	TextColor3 = COLORS.subtext,
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "",
}, keybindWindow.Body)
bindText(keybindHint, "ui.bindHint")

local modeRow = create("Frame", {
	Name = "ModeRow",
	Size = UDim2.new(1, -28, 0, 24),
	Position = UDim2.fromOffset(14, 52),
	BackgroundTransparency = 1,
}, keybindWindow.Body)
local modeLabel = create("TextLabel", {
	Size = UDim2.fromOffset(60, 24),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextColor3 = COLORS.subtext,
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "",
}, modeRow)
bindText(modeLabel, "ui.mode")

local modeSegmented = makeSegmented(modeRow, {
	name = "BindMode",
	size = UDim2.fromOffset(140, 24),
	position = UDim2.fromOffset(70, 0),
	options = {
		{ key = "ui.toggle", value = "Toggle" },
		{ key = "ui.hold", value = "Hold" },
	},
	default = 1,
	textSize = 10,
	callback = function(value)
		local feature = App.bindingFeature
		if feature then
			feature.bindMode = value
		end
	end,
})

local bindKeyButton = makePressButton(keybindWindow.Body, {
	Name = "BindKey",
	Size = UDim2.new(1, -28, 0, 30),
	Position = UDim2.fromOffset(14, 90),
	Text = "",
	textSize = 12,
	onClick = function()
		if App.StartListening then
			App.StartListening()
		end
	end,
})

local clearBindButton = makePressButton(keybindWindow.Body, {
	Name = "ClearKey",
	Size = UDim2.fromOffset(100, 26),
	Position = UDim2.fromOffset(14, 128),
	Text = "",
	textSize = 10,
	background = COLORS.control,
	onClick = function()
		if App.FinishBind then
			App.FinishBind(nil, true)
		end
	end,
})
bindText(clearBindButton, "ui.clear")

local closeBindButton = makePressButton(keybindWindow.Body, {
	Name = "Done",
	Size = UDim2.fromOffset(100, 26),
	Position = UDim2.new(1, -114, 0, 128),
	Text = "",
	textSize = 10,
	onClick = function()
		App.panels.keybind = false
		App.listening = false
		App.bindingKind = nil
		App:SyncPanels()
	end,
})
bindText(closeBindButton, "ui.done")

-- Panel state and shared overlay syncing.
App.panels = {
	activity = true,
	theme = false,
	config = false,
	keybind = false,
}

App.overlays = {
	{ name = "main", frame = mainWindow.Frame, always = true },
	{ name = "search", frame = searchWindow, always = true },
	{ name = "info", frame = infoWindow, always = true },
	{ name = "activity", frame = activityWindow.Frame, panel = "activity" },
	{ name = "theme", frame = themeWindow.Frame, panel = "theme" },
	{ name = "config", frame = configWindow.Frame, panel = "config" },
	{ name = "keybind", frame = keybindWindow.Frame, panel = "keybind" },
}

function App:SyncPanels()
	if not self.open or self.minimized then
		return
	end
	for _, overlay in ipairs(self.overlays) do
		local frame = overlay.frame
		local shouldShow = overlay.always or (overlay.panel and self.panels[overlay.panel])
		if shouldShow then
			if not frame.Visible then
				frame.Visible = true
				frame.GroupTransparency = 1
				tween(frame, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					GroupTransparency = 0,
				})
			end
		elseif frame.Visible then
			frame.Visible = false
		end
	end
end

function App.TogglePanel(name)
	App.panels[name] = not App.panels[name]
	App:SyncPanels()
end

-- Minimize collapses every panel down to the floating logo.
function App:SetMinimized(value)
	value = value and true or false
	if self.dead or not self.open or self.minimized == value then
		return
	end
	self.minimized = value
	if value then
		self.listening = false
		self.activePicker = nil
		self.compactSlider = nil
		for _, overlay in ipairs(self.overlays) do
			overlay.frame.Visible = false
		end
		floatingLogo.Visible = true
		tween(blur, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = 0,
		})
	else
		floatingLogo.Visible = false
		self:SyncPanels()
		tween(blur, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = 16,
		})
	end
end

function App.OpenConfig()
	App.panels.config = true
	App:SyncPanels()
end

function App.RefreshKeybindPanel()
	if not App.bindingKind then
		return
	end
	local feature = App.bindingFeature
	if App.bindingKind == "menu" then
		keybindFeatureLabel.Text = tr("ui.menuKey")
		modeRow.Visible = false
		clearBindButton.Visible = false
		bindKeyButton.Text = App.listening and tr("ui.listening") or shortKeyName(App.menuKey)
	elseif App.bindingKind == "minimize" then
		keybindFeatureLabel.Text = tr("ui.minimizeKey")
		modeRow.Visible = false
		clearBindButton.Visible = false
		bindKeyButton.Text = App.listening and tr("ui.listening") or shortKeyName(App.minimizeKey)
	else
		if not feature then
			return
		end
		keybindFeatureLabel.Text = tr(feature.nameKey)
		modeRow.Visible = true
		modeSegmented.SetIndex(feature.bindMode == "Hold" and 2 or 1)
		clearBindButton.Visible = true
		bindKeyButton.Text = App.listening and tr("ui.listening")
			or (feature.keybind and shortKeyName(feature.keybind) or tr("ui.pressKey"))
	end
end

function App.StartListening()
	if not App.bindingKind then
		return
	end
	App.listening = true
	App:RefreshKeybindPanel()
end

function App.FinishBind(keyCode, clear)
	App.listening = false
	if App.bindingKind == "menu" then
		if keyCode then
			App.menuKey = keyCode
			App:RefreshMenuBadge()
			App:Log(tr("log.menuKey"))
		end
	elseif App.bindingKind == "minimize" then
		if keyCode then
			App.minimizeKey = keyCode
			App:RefreshMenuBadge()
			App:Log(tr("log.minimizeKey"))
		end
	elseif App.bindingFeature then
		App.bindingFeature:SetKeybind(clear and nil or keyCode, true)
	end
	App:RefreshKeybindPanel()
end

function App.OpenKeybind(feature, kind)
	App.bindingFeature = feature
	App.bindingKind = kind or (feature and "feature" or "menu")
	App.panels.keybind = true
	App:SyncPanels()
	App:StartListening()
	App:RefreshKeybindPanel()
end

-- Language switching updates every bound label at once.
function App.SetLanguage(code)
	if code ~= "en" and code ~= "id" then
		return
	end
	if App.language == code then
		return
	end
	App.language = code
	for _, binding in ipairs(App.textBindings) do
		binding.object.Text = binding.prefix .. tr(binding.key)
	end
	for _, feature in ipairs(App.features) do
		feature:RefreshText()
	end
	for _, listener in ipairs(App.languageListeners) do
		pcall(listener, code)
	end
	searchInput.PlaceholderText = tr("ui.search")
	chatInput.PlaceholderText = tr("ui.messagePlaceholder")
	languageSwitch.SetIndex(code == "en" and 1 or 2)
	App:RefreshKeybindPanel()
	App:Log(tr("log.language"))
end

-- Open and close transitions.
function App.SetOpen(open)
	if App.dead or App.open == open then
		return
	end
	App.open = open
	if open then
		root.Visible = true
		rootScale.Scale = responsiveScale
		if App.minimized then
			floatingLogo.Visible = true
		else
			App:SyncPanels()
		end
		tween(blur, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = App.minimized and 0 or 16,
		})
	else
		App.listening = false
		App.activePicker = nil
		App.compactSlider = nil
		App.minimized = false
		floatingLogo.Visible = false
		tween(blur, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = 0,
		})
		for _, overlay in ipairs(App.overlays) do
			tween(overlay.frame, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				GroupTransparency = 1,
			})
		end
		task.delay(0.18, function()
			if App.open or App.dead then
				return
			end
			root.Visible = false
			for _, overlay in ipairs(App.overlays) do
				overlay.frame.Visible = false
			end
		end)
	end
end

-- Config serialization and application.
function App:Serialize()
	local data = {
		version = VERSION,
		language = App.language,
		accent = theme.accent:ToHex(),
		glass = theme.glass,
		menuKey = App.menuKey.Name,
		minimizeKey = App.minimizeKey.Name,
		customThemes = App.customThemes,
		features = {},
	}
	for _, feature in ipairs(App.features) do
		local values = {}
		for key, value in pairs(feature.values) do
			local valueType = type(value)
			if valueType == "number" or valueType == "boolean" or valueType == "string" then
				values[key] = value
			end
		end
		data.features[feature.id] = {
			enabled = feature.enabled,
			keybind = feature.keybind and feature.keybind.Name or nil,
			bindMode = feature.bindMode,
			values = values,
		}
	end
	return data
end

function App:ApplyConfig(data)
	if type(data) ~= "table" then
		error("invalid config")
	end
	if type(data.accent) == "string" then
		local ok, color = pcall(Color3.fromHex, data.accent)
		if ok and color then
			setAccent(color, false)
		end
	end
	if type(data.glass) == "number" then
		glassSlider:SetValue(math.clamp(data.glass, 0.3, 1))
	end
	if type(data.menuKey) == "string" then
		local ok, keyCode = pcall(function()
			return Enum.KeyCode[data.menuKey]
		end)
		if ok and keyCode then
			App.menuKey = keyCode
			App:RefreshMenuBadge()
		end
	end
	if type(data.minimizeKey) == "string" then
		local ok, keyCode = pcall(function()
			return Enum.KeyCode[data.minimizeKey]
		end)
		if ok and keyCode then
			App.minimizeKey = keyCode
			App:RefreshMenuBadge()
		end
	end
	if type(data.customThemes) == "table" then
		local stored = {}
		for _, hex in ipairs(data.customThemes) do
			if type(hex) == "string" and #stored < 7 then
				stored[#stored + 1] = hex
			end
		end
		App.customThemes = stored
		rebuildCustomSwatches()
	end
	if type(data.language) == "string" and data.language ~= App.language then
		App.SetLanguage(data.language)
	end
	if type(data.features) == "table" then
		for id, saved in pairs(data.features) do
			local feature = App.featureById[id]
			if feature and type(saved) == "table" then
				if type(saved.values) == "table" then
					for controlId, value in pairs(saved.values) do
						local control = feature.controls[controlId]
						if control and control.SetValue then
							pcall(control.SetValue, control, value)
						end
					end
				end
				if type(saved.keybind) == "string" then
					local ok, keyCode = pcall(function()
						return Enum.KeyCode[saved.keybind]
					end)
					if ok and keyCode then
						feature:SetKeybind(keyCode, true)
					end
				else
					feature:SetKeybind(nil, true)
				end
				if saved.bindMode == "Hold" or saved.bindMode == "Toggle" then
					feature.bindMode = saved.bindMode
				end
				feature:SetEnabled(saved.enabled == true, true)
			end
		end
	end
	App:RefreshKeybindPanel()
end

-- Menu, keybind and hotkey input.
App.heldFeatures = {}

connect(UserInputService.InputBegan, function(input, gameProcessed)
	if App.dead then
		return
	end
	local isKeyboard = input.UserInputType == Enum.UserInputType.Keyboard
	local keyCode = input.KeyCode

	if App.listening then
		if isKeyboard then
			if keyCode == Enum.KeyCode.Escape or keyCode == Enum.KeyCode.Backspace then
				App.FinishBind(nil, true)
			elseif keyCode ~= Enum.KeyCode.Unknown then
				App.FinishBind(keyCode, false)
			end
		end
		return
	end

	if UserInputService:GetFocusedTextBox() then
		return
	end

	if isKeyboard and keyCode == App.menuKey then
		App.SetOpen(not App.open)
		return
	end

	if isKeyboard and keyCode == App.minimizeKey then
		if App.open then
			App:SetMinimized(not App.minimized)
		end
		return
	end

	if isKeyboard and keyCode == Enum.KeyCode.Slash and App.open then
		searchInput:CaptureFocus()
		return
	end

	if gameProcessed then
		return
	end

	if isKeyboard and keyCode == Enum.KeyCode.Escape then
		if App.open then
			App.SetOpen(false)
		end
		return
	end

	for _, feature in ipairs(App.features) do
		if feature.keybind and keyCode == feature.keybind then
			if feature.bindMode == "Hold" then
				if not App.heldFeatures[feature] then
					App.heldFeatures[feature] = true
					feature:SetEnabled(true)
				end
			else
				feature:SetEnabled(not feature.enabled)
			end
		end
	end
end)

connect(UserInputService.InputEnded, function(input)
	if App.dead then
		return
	end
	for feature in pairs(App.heldFeatures) do
		if feature.keybind == input.KeyCode then
			App.heldFeatures[feature] = nil
			feature:SetEnabled(false)
		end
	end
end)

-- Tabs and shared helpers live in a factory: Roblox caps a function at 200
-- registers and the main chunk is already close to that. Everything the
-- feature stage needs is returned in one table.
local core = (function()
	-- Tabs and shared game helpers.
	local function getTab(key)
		for _, tab in ipairs(App.tabs) do
			if tab.key == key then
				return tab
			end
		end
	end

	local combatTab = getTab("combat")
	local visualsTab = getTab("visuals")
	local utilityTab = getTab("utility")

	-- Live attributes read by the game's controller package. Power moves are not
	-- attribute driven; they are rewritten on the ball remote instead.
	local ATTRIBUTE_BY_FEATURE = {
		fastDive = "Multiplier_DiveSpeed",
		jumpPower = "Multiplier_JumpPower",
		moveSpeed = "Multiplier_Speed",
	}

	-- Old names from earlier builds; reset so they cannot stack with the live ones.
	local LEGACY_ATTRIBUTES = {
		"GameSpikePowerMultiplier",
		"GameDiveSpeedMultiplier",
		"GameJumpPowerMultiplier",
		"GameSpeedMultiplier",
		"GameServePowerMultiplier",
		"GameSetPowerMultiplier",
		"GameBumpPowerMultiplier",
		"GameBlockPowerMultiplier",
		"GameTiltPowerMultiplier",
	}

	-- Safety caps applied while safe mode is enabled.
	local SAFE_MULTIPLIER_CAP = 3
	local SAFE_CAP_BY_ATTRIBUTE = {
		Multiplier_Speed = 1.75,
		Multiplier_JumpPower = 2,
		Multiplier_DiveSpeed = 2.5,
	}

	-- The game reads these from the player; mirror them onto the character too so
	-- a character-scoped read still sees the boost.
	local function setBoost(attribute, value)
		if App.safeMode and type(value) == "number" then
			value = math.min(value, SAFE_CAP_BY_ATTRIBUTE[attribute] or SAFE_MULTIPLIER_CAP)
		end
		pcall(function()
			localPlayer:SetAttribute(attribute, value)
		end)
		local character = localPlayer.Character
		if character then
			pcall(function()
				character:SetAttribute(attribute, value)
			end)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				pcall(function()
					humanoid:SetAttribute(attribute, value)
				end)
			end
		end
	end

	local function resetBoosts()
		for _, attribute in pairs(ATTRIBUTE_BY_FEATURE) do
			setBoost(attribute, 1)
		end
		for _, attribute in ipairs(LEGACY_ATTRIBUTES) do
			setBoost(attribute, 1)
		end
	end

	-- Direct humanoid writes are the fallback when the game ignores attributes.
	local movementState = {
		humanoid = nil,
		baseWalk = 16,
		baseJumpPower = 50,
		baseJumpHeight = 7.2,
		appliedWalk = nil,
		appliedJumpPower = nil,
		appliedJumpHeight = nil,
	}

	local function resetMovementBase()
		movementState.humanoid = nil
		movementState.appliedWalk = nil
		movementState.appliedJumpPower = nil
		movementState.appliedJumpHeight = nil
	end

	local function applyMovement()
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return
		end
		if movementState.humanoid ~= humanoid then
			movementState.humanoid = humanoid
			movementState.baseWalk = humanoid.WalkSpeed > 0 and humanoid.WalkSpeed or 16
			movementState.baseJumpPower = humanoid.JumpPower > 0 and humanoid.JumpPower or 50
			movementState.baseJumpHeight = humanoid.JumpHeight > 0 and humanoid.JumpHeight or 7.2
			movementState.appliedWalk = nil
			movementState.appliedJumpPower = nil
			movementState.appliedJumpHeight = nil
		end

		local speedFeature = App.featureById.moveSpeed
		if speedFeature and speedFeature.enabled and humanoid.WalkSpeed > 0.01 then
			local multiplier = speedFeature.values.multiplier or 1.5
			if App.safeMode then
				multiplier = math.min(multiplier, 1.75)
			end
			local target = movementState.baseWalk * multiplier
			if math.abs(humanoid.WalkSpeed - target) > 0.05 then
				pcall(function()
					humanoid.WalkSpeed = target
				end)
			end
			movementState.appliedWalk = target
		elseif movementState.appliedWalk then
			if math.abs(humanoid.WalkSpeed - movementState.appliedWalk) < 0.1 then
				pcall(function()
					humanoid.WalkSpeed = movementState.baseWalk
				end)
			end
			movementState.appliedWalk = nil
		end

		local jumpFeature = App.featureById.jumpPower
		if jumpFeature and jumpFeature.enabled then
			local multiplier = jumpFeature.values.multiplier or 1.4
			if App.safeMode then
				multiplier = math.min(multiplier, 2)
			end
			if humanoid.UseJumpPower then
				local target = movementState.baseJumpPower * multiplier
				if math.abs(humanoid.JumpPower - target) > 0.05 then
					pcall(function()
						humanoid.JumpPower = target
					end)
				end
				movementState.appliedJumpPower = target
			else
				local target = movementState.baseJumpHeight * multiplier
				if math.abs(humanoid.JumpHeight - target) > 0.05 then
					pcall(function()
						humanoid.JumpHeight = target
					end)
				end
				movementState.appliedJumpHeight = target
			end
		else
			if movementState.appliedJumpPower then
				if math.abs(humanoid.JumpPower - movementState.appliedJumpPower) < 0.1 then
					pcall(function()
						humanoid.JumpPower = movementState.baseJumpPower
					end)
				end
				movementState.appliedJumpPower = nil
			end
			if movementState.appliedJumpHeight then
				if math.abs(humanoid.JumpHeight - movementState.appliedJumpHeight) < 0.1 then
					pcall(function()
						humanoid.JumpHeight = movementState.baseJumpHeight
					end)
				end
				movementState.appliedJumpHeight = nil
			end
		end
	end

	local function restoreMovement()
		if movementState.humanoid and movementState.humanoid.Parent then
			pcall(function()
				movementState.humanoid.WalkSpeed = movementState.baseWalk
				movementState.humanoid.JumpPower = movementState.baseJumpPower
				movementState.humanoid.JumpHeight = movementState.baseJumpHeight
			end)
		end
		movementState.appliedWalk = nil
		movementState.appliedJumpPower = nil
		movementState.appliedJumpHeight = nil
	end

	-- The hitboxes the game actually reads are Assets.HitboxesNew:
	-- Default.Assemblies.<Move> and BySpecial.<Special>.Assemblies.<Move>.
	-- Assets.Hitboxes is an unused flat copy, which is why scaling it changed
	-- nothing. Tools.Hitbox caches {Offset, Size} per assembly the first time a
	-- move runs and ClientHitbox builds its Part from that cached Size, so the
	-- cache entry is the only thing worth changing.
	local hitboxCacheSizes = {}
	local reachState = { installed = false, shared = nil }
	App.hitboxDiag = {}

	-- Tools.Hitbox and Common.Physics are game modules; identity drops so they
	-- cannot reach executor globals. require is tried first, but an executor
	-- that runs scripts in its own VM hands back a fresh copy - callers fall
	-- back to findTable, which scans the live GC for the game's real table.
	local function requireModuleScript(container, name)
		local moduleScript = container and container:FindFirstChild(name)
		if not moduleScript or not moduleScript:IsA("ModuleScript") then
			return nil
		end
		return env.requireSecure(moduleScript)
	end

	-- Shape match instead of an identity match: any table whose named fields
	-- have the expected types qualifies.
	local function tableHasShape(candidate, shape)
		if type(candidate) ~= "table" then
			return false
		end
		for key, expected in pairs(shape) do
			local ok, value = pcall(rawget, candidate, key)
			if not ok or type(value) ~= expected then
				return false
			end
		end
		return true
	end

	local function findTable(shape)
		if env.filterGc then
			local keys = {}
			for key in pairs(shape) do
				keys[#keys + 1] = key
			end
			local ok, found = pcall(env.filterGc, "table", { Keys = keys }, true)
			if ok and tableHasShape(found, shape) then
				return found
			end
		end
		if env.getGc then
			local ok, objects = pcall(env.getGc, true)
			if ok and type(objects) == "table" then
				for index = #objects, 1, -1 do
					local candidate = objects[index]
					if tableHasShape(candidate, shape) then
						return candidate
					end
				end
			end
		end
		return nil
	end

	local HITBOX_SHAPE = { all = "function", get = "function", register = "function", Hitboxes = "table" }
	local PHYSICS_SHAPE = {
		canInteract = "function",
		isPointOnTeamSide = "function",
		calculateVelocityToLandAtPosition = "function",
	}
	local hitboxModule

	local function getHitboxModule()
		if hitboxModule then
			return hitboxModule
		end
		local module = requireModuleScript(ReplicatedStorage:FindFirstChild("Tools"), "Hitbox")
		if type(module) ~= "table" or type(module.get) ~= "function" then
			module = findTable(HITBOX_SHAPE)
		end
		if type(module) == "table" and type(module.get) == "function" then
			hitboxModule = module
			return module
		end
		return nil
	end

	-- Walks Default first, then every special override.
	local function collectAssemblies()
		local entries = {}
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local newRoot = assets and assets:FindFirstChild("HitboxesNew")
		local seen = {}

		local function addAssemblies(container, specialId)
			if not container then
				return
			end
			for _, folder in ipairs(container:GetChildren()) do
				if seen[folder] then
					continue
				end
				local part = folder:FindFirstChild("Part")
				if part and part:IsA("BasePart") then
					seen[folder] = true
					entries[#entries + 1] = {
						name = string.lower(folder.Name),
						label = folder.Name,
						special = specialId,
						folder = folder,
						part = part,
					}
				end
			end
		end

		if newRoot then
			local default = newRoot:FindFirstChild("Default")
			addAssemblies(default and default:FindFirstChild("Assemblies"), nil)
			local bySpecial = newRoot:FindFirstChild("BySpecial")
			if bySpecial then
				for _, special in ipairs(bySpecial:GetChildren()) do
					addAssemblies(special:FindFirstChild("Assemblies"), special.Name)
				end
			end
		end

		if #entries == 0 then
			local legacy = assets and assets:FindFirstChild("Hitboxes")
			addAssemblies(legacy, nil)
		end

		table.sort(entries, function(a, b)
			return a.label < b.label
		end)
		return entries
	end

	local function scaledSize(base, multiplier)
		return Vector3.new(
			math.min(base.X * multiplier, 512),
			math.min(base.Y * multiplier, 512),
			math.min(base.Z * multiplier, 512)
		)
	end

	-- The cached table is a single shared instance per assembly, so rebuilding
	-- it here also changes every hitbox the game creates afterwards.
	local function patchCachedHitboxes(multiplier, move)
		local diag = App.hitboxDiag
		local module = getHitboxModule()
		if type(module) ~= "table" or type(module.get) ~= "function" then
			if diag then
				diag.module = tostring(module)
			end
			return 0
		end
		local ok, all = pcall(module.all)
		if not ok or type(all) ~= "table" then
			if diag then
				diag.allError = tostring(all)
			end
			return 0
		end

		local patched = 0
		local attempts = 0
		local function patchMap(map, specialId)
			if type(map) ~= "table" then
				return
			end
			for moveId in pairs(map) do
				attempts = attempts + 1
				local args = {
					Special = specialId and { Id = specialId } or nil,
					MoveId = moveId,
				}
				local okGet, hitbox = pcall(module.get, args)
				if okGet and type(hitbox) == "table" and typeof(hitbox.Size) == "Vector3" then
					-- The cache is the size ClientHitbox actually builds from, so
					-- the first value seen here is the unscaled base. Template
					-- Parts are left alone: get() reads them once, and touching
					-- both made the box scale twice.
					local base = hitboxCacheSizes[hitbox]
					if base == nil then
						base = hitbox.Size
						hitboxCacheSizes[hitbox] = base
					end
					if move == "all" or string.lower(moveId) == string.lower(move) then
						hitbox.Size = scaledSize(base, multiplier)
					else
						hitbox.Size = base
					end
					patched = patched + 1
				end
			end
		end

		for specialId, map in pairs(all) do
			if type(map) == "table" then
				patchMap(map, specialId ~= "Default" and specialId or nil)
			end
		end
		if diag then
			diag.attempts = attempts
			diag.patched = patched
			diag.bumpCache = tostring(pcall(function()
				return module.get({ MoveId = "Bump" }).Size
			end))
		end
		return patched
	end

	-- Physics.canInteract caps reach at 20 studs (30 for Dive) no matter how big
	-- the hitbox is, so the extender has to lift that ceiling too. The wrapper
	-- lives in shared so a script reload adopts it instead of stacking a second
	-- hook on top (which recursed and blew the stack).
	local function installReachHook()
		local diag = App.hitboxDiag
		local physics = requireModuleScript(ReplicatedStorage:FindFirstChild("Common"), "Physics")
		if type(physics) ~= "table" or type(physics.canInteract) ~= "function" then
			physics = findTable(PHYSICS_SHAPE)
		end
		if type(physics) ~= "table" or type(physics.canInteract) ~= "function" then
			if diag then
				diag.physics = tostring(physics)
			end
			return false
		end

		-- Every wrapper we write is linked to the function it replaced, so the
		-- true original can be recovered after any number of reloads instead of
		-- nesting wrappers until the stack dies.
		local links = shared.PotentHitboxReachLinks
		if type(links) ~= "table" then
			links = setmetatable({}, { __mode = "k" })
			shared.PotentHitboxReachLinks = links
		end
		local function trueOriginal(candidate)
			local guard = {}
			while type(candidate) == "function" and links[candidate] and not guard[candidate] do
				guard[candidate] = true
				candidate = links[candidate]
			end
			return candidate
		end

		local state = shared.PotentHitboxReach
		if type(state) ~= "table" or type(state.wrapper) ~= "function" then
			state = { enabled = false }
			state.original = trueOriginal(physics.canInteract)
			state.wrapper = function(player, moveName, position)
				if state.enabled then
					return true
				end
				return state.original(player, moveName, position)
			end
			links[state.wrapper] = state.original
			shared.PotentHitboxReach = state
		end

		local okWrite = pcall(function()
			physics.canInteract = state.wrapper
		end)
		if not okWrite then
			if diag then
				diag.writeFailed = true
			end
			return false
		end
		reachState.installed = true
		reachState.shared = state
		return true
	end

	local function setReach(enabled)
		-- The wrapper outlives the script in shared, so a reload that never
		-- installed anything still has to be able to switch it off.
		local state = reachState.shared or shared.PotentHitboxReach
		if type(state) == "table" then
			state.enabled = enabled and true or false
		end
	end

	-- get() memoises {Size} per assembly from the template Part, so a table that
	-- was scaled by a previous run would be read back as if that were the base
	-- and every reload would grow the box again. Dropping the map makes the next
	-- get() rebuild straight from the untouched Parts.
	local function resetHitboxCache()
		local module = getHitboxModule()
		if type(module) == "table" and type(module.Hitboxes) == "table" then
			pcall(function()
				module.Hitboxes = {}
			end)
		end
	end

	local function applyHitboxes()
		local feature = App.featureById.hitboxExtender
		if not feature or not feature.enabled then
			return
		end
		local multiplier = math.max(feature.values.size or 1.6, 0.1)
		local move = feature.values.move or "all"
		if next(hitboxCacheSizes) == nil then
			resetHitboxCache()
		end
		patchCachedHitboxes(multiplier, move)
		if installReachHook() then
			setReach(true)
		end
	end

	local function restoreHitboxes()
		setReach(false)
		for hitbox, size in pairs(hitboxCacheSizes) do
			pcall(function()
				hitbox.Size = size
			end)
		end
		hitboxCacheSizes = {}
		resetHitboxCache()
	end

	-- Template hitboxes live outside Workspace, so adornments never render. The
	-- viewer draws projected wireframes instead, updated every frame.
	local updateHitboxViewer

	-- Ball lookup and serve remote. The game tags every live ball, so the tag
	-- scan runs first; the CLIENT_BALL_ name scan is the fallback for the
	-- training court, where the tag list can lag a respawn by a frame.
	local collectionService = game:GetService("CollectionService")

	local function getBall()
		local okTag, tagged = pcall(function()
			return collectionService:GetTagged("Ball")
		end)
		local bestObject, bestPart, bestDistance
		local root
		local character = localPlayer.Character
		if character then
			root = character:FindFirstChild("HumanoidRootPart")
		end
		local function consider(object)
			if not object.Parent then
				return
			end
			local primary
			if object:IsA("BasePart") then
				primary = object
			else
				primary = object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart")
			end
			if not primary then
				return
			end
			-- The tag list can hold a ball from the previous point for a frame.
			-- Picking the nearest one keeps auto hit from swinging at the corpse.
			local distance = root and (primary.Position - root.Position).Magnitude or 0
			if not bestPart or distance < bestDistance then
				bestObject, bestPart, bestDistance = object, primary, distance
			end
		end
		if okTag and type(tagged) == "table" then
			for _, object in ipairs(tagged) do
				consider(object)
			end
		end
		if bestPart then
			return bestObject, bestPart
		end
		for _, object in ipairs(Workspace:GetChildren()) do
			if string.find(object.Name, "CLIENT_BALL_", 1, true) == 1 then
				if object:IsA("BasePart") then
					return object, object
				end
				local primary = object.PrimaryPart
					or object:FindFirstChild("Sphere.001")
					or object:FindFirstChild("Cube.001")
					or object:FindFirstChildWhichIsA("BasePart")
				if primary then
					return object, primary
				end
			end
		end
		return nil, nil
	end

	-- Net plane used by auto block.
	local netCache = { nextScan = 0 }

	local function findNetPart()
		if netCache.part and netCache.part.Parent then
			return netCache.part
		end
		local now = os.clock()
		if now < netCache.nextScan then
			return nil
		end
		netCache.nextScan = now + 3

		local found
		for _, name in ipairs({ "Net", "VolleyballNet", "NetPart", "NetMesh", "NetCollision" }) do
			found = Workspace:FindFirstChild(name, true)
			if found then
				break
			end
		end
		if not found then
			local court = Workspace:FindFirstChild("Court", true)
			if court then
				for _, descendant in ipairs(court:GetDescendants()) do
					if descendant:IsA("BasePart") and string.find(string.lower(descendant.Name), "net", 1, true) then
						found = descendant
						break
					end
				end
			end
		end
		if not found then
			for _, descendant in ipairs(Workspace:GetDescendants()) do
				if descendant:IsA("BasePart") and string.find(string.lower(descendant.Name), "net", 1, true) then
					found = descendant
					break
				end
			end
		end
		if not found then
			return nil
		end

		local parts = {}
		if found:IsA("BasePart") then
			parts[1] = found
		else
			for _, descendant in ipairs(found:GetDescendants()) do
				if descendant:IsA("BasePart") then
					parts[#parts + 1] = descendant
				end
			end
		end
		local best
		local bestScore = -math.huge
		for _, part in ipairs(parts) do
			local horizontal = math.max(part.Size.X, part.Size.Z)
			local score = horizontal - math.abs(part.Size.Y)
			if score > bestScore then
				best = part
				bestScore = score
			end
		end
		if not best then
			return nil
		end

		local normal
		if best.Size.X <= best.Size.Z then
			normal = best.CFrame.RightVector
		else
			normal = best.CFrame.LookVector
		end
		normal = Vector3.new(normal.X, 0, normal.Z)
		if normal.Magnitude < 0.01 then
			normal = Vector3.new(0, 0, 1)
		else
			normal = normal.Unit
		end

		netCache.part = best
		netCache.position = best.Position
		netCache.normal = normal
		netCache.right = Vector3.new(-normal.Z, 0, normal.X)
		return best
	end

	local function getNetFrame()
		local part = findNetPart()
		if not part then
			return nil
		end
		return netCache
	end

	local serveScanCooldown = 0

	local function findServeRemote()
		local cached = App.serveRemote
		if cached and cached.Parent then
			return cached
		end
		local now = os.clock()
		if now < serveScanCooldown then
			return nil
		end
		serveScanCooldown = now + 1.5

		-- Known Knit path first, then fall back to any Serve remote under GameService.
		local direct
		pcall(function()
			direct = ReplicatedStorage.Packages._Index["sleitnick_knit@1.7.0"].knit.Services.GameService.RF.Serve
		end)
		if direct and (direct:IsA("RemoteFunction") or direct:IsA("RemoteEvent")) then
			App.serveRemote = direct
			return direct
		end

		local packages = ReplicatedStorage:FindFirstChild("Packages")
		if packages then
			for _, descendant in ipairs(packages:GetDescendants()) do
				if descendant.Name == "Serve"
					and (descendant:IsA("RemoteFunction") or descendant:IsA("RemoteEvent"))
				then
					local folder = descendant.Parent
					local service = folder and folder.Parent
					if folder and service
						and folder.Name == "RF"
						and string.find(service.Name, "GameService", 1, true)
					then
						App.serveRemote = descendant
						return descendant
					end
				end
			end
		end
		for _, descendant in ipairs(ReplicatedStorage:GetDescendants()) do
			if descendant.Name == "Serve"
				and (descendant:IsA("RemoteFunction") or descendant:IsA("RemoteEvent"))
				and descendant.Parent
				and descendant.Parent.Name == "RF"
			then
				App.serveRemote = descendant
				return descendant
			end
		end
		return nil
	end

	local servePowerValue
	local ballHookState = { installed = false, original = nil, internal = false, count = 0, replies = 0, lastMove = nil, lastReply = nil }

	local function fireServe()
		task.spawn(function()
			local remote = findServeRemote()
			if not remote then
				App:Log(tr("log.maxServeFail"))
				return
			end
			-- Valid serve charge for the button when no feature is on.
			local power = servePowerValue() or 1
			local aim = Vector3.new(0, 0, 0)
			local ok = pcall(function()
				ballHookState.internal = true
				if remote:IsA("RemoteFunction") then
					remote:InvokeServer(aim, power)
				else
					remote:FireServer(aim, power)
				end
				ballHookState.internal = false
			end)
			ballHookState.internal = false
			App:Log(ok and tr("log.maxServe") or tr("log.maxServeFail"))
		end)
	end

	App.maxServeZ = true

	-- The client only ever starts a move through GameController:DoMove. Calling
	-- it directly is what a real key press ends up doing, so the hitbox, the
	-- Interact payload, the aim and the charge all match a genuine hit. Doing
	-- it by tapping a key cannot work when the window is not focused, and that
	-- is what broke auto hit.
	-- Names come straight from ReplicatedStorage.Configuration.Actions; Serve is
	-- not a move, it has its own remote (fireServe below).
	local MOVE_ACTION = {
		set = "Set",
		jumpset = "JumpSet",
		spike = "Spike",
		bump = "Bump",
		block = "Block",
		dive = "Dive",
	}

	local gameController

	local function getGameController()
		if gameController then
			return gameController
		end
		local packages = ReplicatedStorage:FindFirstChild("Packages")
		local knit = packages and packages:FindFirstChild("Knit")
		if not knit then
			return nil
		end
		local okKnit, loaded = pcall(env.requireSecure, knit)
		if not okKnit or type(loaded) ~= "table" or type(loaded.GetController) ~= "function" then
			return nil
		end
		local okController, controller = pcall(function()
			return loaded.GetController("GameController")
		end)
		if not okController or not controller then
			return nil
		end
		gameController = controller
		return controller
	end

	local function doMove(action, force)
		local controller = getGameController()
		if not controller then
			return false, "no controller"
		end
		local request = {
			ActionName = MOVE_ACTION[action] or action,
			InputState = Enum.UserInputState.Begin,
		}
		-- IsForce skips Orchestrator.prepare's busy flag and move cooldown,
		-- which is what stopped the second touch of a rally from firing.
		if force ~= false then
			request.IsForce = true
		end
		local okCall, promise = pcall(function()
			return controller:DoMove(request)
		end)
		if not okCall then
			return false, tostring(promise)
		end
		if not promise then
			return false, "no promise"
		end
		local okAwait, value = pcall(function()
			return promise:await()
		end)
		if not okAwait then
			return false, tostring(value)
		end
		return true, nil
	end

	-- Ball remotes. Every power feature funnels through one namecall hook so the
	-- payload is rewritten right before it leaves the client.
	local lastMoveState = { name = nil, at = 0 }
	local ballRemoteCache = { interact = nil, hitbox = nil }

	-- Knit keeps every remote under ReplicatedStorage.Packages. The package
	-- version in _Index changes between game updates, so fall back to a shape
	-- scan instead of trusting the pinned name.
	local function scanRemotes(serviceName, remoteName)
		local root = ReplicatedStorage:FindFirstChild("Packages")
		if not root then
			return nil
		end
		for _, descendant in ipairs(root:GetDescendants()) do
			if descendant.Name == remoteName
				and (descendant:IsA("RemoteFunction") or descendant:IsA("RemoteEvent"))
			then
				local folder = descendant.Parent
				local service = folder and folder.Parent
				if folder and folder.Name == "RF"
					and (not serviceName or (service and service.Name == serviceName))
				then
					return descendant
				end
			end
		end
	end

	local function getBallRemote(serviceName, remoteName)
		local field = remoteName == "Interact" and "interact" or "hitbox"
		local cached = ballRemoteCache[field]
		if cached and cached.Parent then
			return cached
		end
		local direct
		pcall(function()
			direct = ReplicatedStorage.Packages._Index["sleitnick_knit@1.7.0"].knit.Services[serviceName].RF[remoteName]
		end)
		if direct and (direct:IsA("RemoteFunction") or direct:IsA("RemoteEvent")) then
			ballRemoteCache[field] = direct
			return direct
		end
		local found = scanRemotes(serviceName, remoteName) or scanRemotes(nil, remoteName)
		if found then
			ballRemoteCache[field] = found
		end
		return found
	end

	-- The game reads the spike direction straight from the camera, so keep the
	-- raw look vector and only bend it downwards by the drop slider.
	local function getAimVector(dropDegrees)
		local camera = Workspace.CurrentCamera
		local look = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
		local drop = math.tan(math.rad(math.clamp(dropDegrees or 0, 0, 70)))
		local aimed = Vector3.new(look.X, look.Y - drop, look.Z)
		if aimed.Magnitude < 0.01 then
			return Vector3.new(0, -1, 0)
		end
		return aimed.Unit
	end

	local function copyPayload(payload)
		local copy = {}
		for key, value in pairs(payload) do
			copy[key] = value
		end
		return copy
	end

	-- The game reads TiltDirection as (±1, 1, 0); A/D picks the curve direction.
	local function tiltFromInput(strength)
		local left = UserInputService:IsKeyDown(Enum.KeyCode.A)
		local right = UserInputService:IsKeyDown(Enum.KeyCode.D)
		if left == right then
			return nil
		end
		return Vector3.new((left and 1 or -1) * strength, 1, 0)
	end

	local function rewriteInteract(payload)
		if type(payload) ~= "table" or type(payload.Move) ~= "string" then
			return nil
		end
		local move = payload.Move
		lastMoveState.name = string.lower(move)
		lastMoveState.at = os.clock()
		local camera = Workspace.CurrentCamera
		local look = camera and camera.CFrame.LookVector
		local up = Vector3.new(0, 1, 0)
		local zero = Vector3.new(0, 0, 0)

		-- Spike keeps the original payload keys (BallId, Key, Timestamp) and only
		-- swaps the charge/direction fields the server validates. Charge is a
		-- NumberRange lerp argument, not a 0..1 ratio, so it is passed through
		-- above 1 on purpose - clamping it was capping every hit at min speed.
		if move == "Spike" or move == "ServeSpike" then
			local copy
			local spike = App.featureById.fastSpike
			if spike and spike.enabled then
				copy = copyPayload(payload)
				copy.Charge = math.max(spike.values.charge or 1, 0.05)
				-- SpecialCharge and ClientCanRunSpecial stay exactly as the game
				-- computed them. The server re-checks the special spend, so faking
				-- those two made it drop the whole hit instead of speeding it up.
				local drop = spike.values.drop or 0
				if drop > 0 then
					copy.LookVector = getAimVector(drop)
				end
			end
			local tilt = App.featureById.tiltPower
			if tilt and tilt.enabled then
				local direction = tiltFromInput(tilt.values.strength or 1)
				if direction then
					copy = copy or copyPayload(payload)
					copy.TiltDirection = direction
				end
			end
			return copy
		end

		-- Sets: charge straight from the slider, straight up, no drift. Charge is
		-- fed into Set.VerticalVelocity (NumberRange 5..22.05), so values above 1
		-- extrapolate the range instead of being ignored.
		if move == "JumpSet" or move == "Set" then
			local setFeature = App.featureById.setPower
			if not (setFeature and setFeature.enabled) then
				return nil
			end
			local copy = copyPayload(payload)
			copy.Charge = math.max(setFeature.values.charge or 1, 0.05)
			copy.SpecialCharge = 0
			copy.ClientCanRunSpecial = false
			copy.TiltDirection = up
			copy.MoveDirection = zero
			if look then
				copy.LookVector = look
			end
			return copy
		end

		-- Bumps use their own slider now. It defaulted to a hardcoded 0, which
		-- made the feature indistinguishable from a normal bump.
		if move == "Bump" then
			local bump = App.featureById.bumpPower
			if not (bump and bump.enabled) then
				return nil
			end
			local copy = copyPayload(payload)
			copy.Charge = math.max(bump.values.charge or 1, 0)
			copy.SpecialCharge = 0
			copy.ClientCanRunSpecial = false
			copy.TiltDirection = up
			copy.MoveDirection = zero
			if look then
				copy.LookVector = look
			end
			return copy
		end

		if move == "Block" then
			local block = App.featureById.blockPower
			if not (block and block.enabled) then
				return nil
			end
			local copy = copyPayload(payload)
			copy.Charge = math.max(block.values.charge or 1, 0)
			copy.SpecialCharge = 0
			copy.ClientCanRunSpecial = false
			return copy
		end

		return nil
	end

	local function rewriteHitbox(payload)
		if type(payload) ~= "table" or type(payload.Move) ~= "string" then
			return nil
		end
		local copy
		if payload.Move == "Bump" then
			local bump = App.featureById.bumpPower
			if bump and bump.enabled then
				copy = copyPayload(payload)
				copy.Charge = math.max(bump.values.charge or 1, 0)
			end
		elseif payload.Move == "Set" or payload.Move == "JumpSet" then
			local setFeature = App.featureById.setPower
			if setFeature and setFeature.enabled then
				copy = copyPayload(payload)
				copy.Charge = math.max(setFeature.values.charge or 1, 0.05)
			end
		elseif payload.Move == "Block" then
			-- Block is a CreateServerHitbox move, so the charge recorded with the
			-- key has to match the charge sent with Interact exactly.
			local block = App.featureById.blockPower
			if block and block.enabled then
				copy = copyPayload(payload)
				copy.Charge = math.max(block.values.charge or 1, 0)
			end
		end
		return copy
	end

	-- Serve power is the second argument to GameService:Serve. The game itself
	-- passes a 0..1 charge from the power bar, but the value is used as a
	-- multiplier on the serve velocity, so values above 1 are left alone
	-- instead of being clamped - clamping was what made the feature invisible.
	servePowerValue = function()
		local percent = App.featureById.servePower
		if percent and percent.enabled then
			return math.max((percent.values.percent or 100) / 100, 0.05)
		end
		local maxServe = App.featureById.maxServe
		if maxServe and maxServe.enabled then
			return 2
		end
		return nil
	end

	local function payloadKeys(tbl)
		local list = {}
		for key, value in pairs(tbl) do
			list[#list + 1] = tostring(key) .. "=" .. typeof(value)
		end
		table.sort(list)
		return table.concat(list, ", ")
	end

	-- hookmetamethod first. Executors that refuse it still hand out the raw
	-- metatable, and writing __namecall there intercepts the same calls.
	local function installNamecall(wrapper)
		if env.hookMeta then
			local ok, original = pcall(env.hookMeta, game, "__namecall", wrapper)
			if ok and type(original) == "function" and original ~= wrapper then
				return original, "hookmetamethod"
			end
		end
		if env.rawMeta then
			local okMeta, meta = pcall(env.rawMeta, game)
			if okMeta and type(meta) == "table" and type(rawget(meta, "__namecall")) == "function" then
				local previous = rawget(meta, "__namecall")
				env.setWritable(meta, true)
				local okWrite = pcall(rawset, meta, "__namecall", wrapper)
				env.setWritable(meta, false)
				if okWrite then
					return previous, "rawmetatable"
				end
			end
		end
		return nil
	end

	local function installBallHook(force)
		if ballHookState.installed then
			return true
		end
		if not force and os.clock() < (ballHookState.retryAt or 0) then
			return false
		end
		local namecall = env.namecall
		if not namecall then
			ballHookState.reason = "getnamecallmethod missing"
			ballHookState.retryAt = os.clock() + 15
			App:Log(string.format(tr("log.powerFail"), ballHookState.reason))
			return false
		end
		local interact = getBallRemote("BallService", "Interact")
		local createHitbox = getBallRemote("BallService", "CreateHitbox")
		local serve = findServeRemote()
		if not (interact or createHitbox or serve) then
			ballHookState.reason = "ball remotes not replicated"
			ballHookState.retryAt = os.clock() + 2
			if force then
				App:Log(string.format(tr("log.powerFail"), ballHookState.reason))
			end
			return false
		end
		local handler = function(self, ...)
			local original = ballHookState.original
			if not original or App.dead or ballHookState.internal then
				return original and original(self, ...)
			end
			local method = namecall()
			if method == "InvokeServer" or method == "FireServer" then
				-- Remotes can finish replicating after the feature was enabled.
				if not interact then
					interact = getBallRemote("BallService", "Interact")
				end
				if not createHitbox then
					createHitbox = getBallRemote("BallService", "CreateHitbox")
				end
				if not serve then
					serve = findServeRemote()
				end
				if interact and self == interact then
					local payload = select(1, ...)
					if type(payload) == "table" then
						ballHookState.count = ballHookState.count + 1
						if not ballHookState.sampled then
							ballHookState.sampled = true
							App:Log("Interact: " .. payloadKeys(payload))
						end
					end
					local copy = rewriteInteract(payload)
					if copy then
						-- The server answers the RF with a boolean. A false there is
						-- the difference between "hook is dead" and "server said no",
						-- so it gets recorded rather than thrown away.
						local reply = original(self, copy, select(2, ...))
						ballHookState.lastMove = copy.Move
						ballHookState.lastReply = reply
						if ballHookState.replies < 4 then
							ballHookState.replies = ballHookState.replies + 1
							App:Log(string.format("Hit %s -> %s", tostring(copy.Move), tostring(reply)))
						end
						return reply
					end
				elseif createHitbox and self == createHitbox then
					local copy = rewriteHitbox(select(1, ...))
					if copy then
						return original(self, copy, select(2, ...))
					end
				elseif serve and self == serve then
					local power = servePowerValue()
					if power then
						local args = table.pack(...)
						args[2] = power
						if args.n < 2 then
							args.n = 2
						end
						return original(self, table.unpack(args, 1, args.n))
					end
				end
			end
			return original(self, ...)
		end

		-- Plain Luau closure first: the refs install exactly that, and a C
		-- closure adds a yield hazard on InvokeServer. newcclosure is the
		-- fallback for executors that insist on one.
		local variants = { handler }
		if env.cclosure then
			local okWrap, wrapped = pcall(env.cclosure, handler)
			if okWrap and type(wrapped) == "function" then
				variants[#variants + 1] = wrapped
			end
		end
		local original, strategy
		for index, variant in ipairs(variants) do
			original, strategy = installNamecall(variant)
			if original then
				strategy = strategy .. (index == 1 and " plain" or " cclosure")
				break
			end
		end
		if not original then
			ballHookState.reason = "namecall hook refused"
			ballHookState.retryAt = os.clock() + 15
			App:Log(string.format(tr("log.powerFail"), ballHookState.reason))
			return false
		end
		ballHookState.original = original
		ballHookState.strategy = strategy
		ballHookState.installed = true
		ballHookState.reason = nil
		App.ballHook = ballHookState
		App:Log(string.format(tr("log.powerOn"), strategy))
		return true
	end

	local POWER_FEATURE_IDS = {
		"fastSpike", "setPower", "bumpPower", "blockPower", "tiltPower", "servePower", "maxServe",
	}

	local function powerFeatureActive()
		for _, id in ipairs(POWER_FEATURE_IDS) do
			local feature = App.featureById[id]
			if feature and feature.enabled then
				return true
			end
		end
		return false
	end

	-- One line report for the Utility tab button; it is the fastest way to see
	-- why the ball hook refused to install on a given executor.
	local function powerDiag()
		local interact = getBallRemote("BallService", "Interact")
		local hitbox = getBallRemote("BallService", "CreateHitbox")
		local serve = findServeRemote()
		local api = table.concat({
			"hookmetamethod=" .. tostring(env.hookMeta ~= nil),
			"getnamecallmethod=" .. tostring(env.namecall ~= nil),
			"newcclosure=" .. tostring(env.cclosure ~= nil),
			"rawmetatable=" .. tostring(env.rawMeta ~= nil),
		}, " ")
		local remotes = table.concat({
			"interact=" .. (interact and interact:GetFullName() or "nil"),
			"hitbox=" .. (hitbox and hitbox:GetFullName() or "nil"),
			"serve=" .. (serve and serve:GetFullName() or "nil"),
		}, " ")
		local hook = table.concat({
			"installed=" .. tostring(ballHookState.installed),
			"strategy=" .. tostring(ballHookState.strategy),
			"reason=" .. tostring(ballHookState.reason),
			"hits=" .. tostring(ballHookState.count),
			"last=" .. tostring(ballHookState.lastMove) .. ":" .. tostring(ballHookState.lastReply),
		}, " ")
		return api .. " | " .. remotes .. " | " .. hook
	end

	-- Drawings used by the visuals tab; degrade when the executor has no Drawing library.
	local drawingLib = type(Drawing) == "table" and Drawing or nil
	local drawingReady = drawingLib ~= nil and type(drawingLib.new) == "function"
	local drawingFonts = drawingReady and drawingLib.Fonts or { UI = 0, System = 1, Plex = 2, Monospace = 3 }
	local drawingWarned = false
	local accentDrawings = {}

	local function newDrawing(kind, properties)
		local object
		if drawingReady then
			object = drawingLib.new(kind)
		else
			if not drawingWarned then
				drawingWarned = true
				App:Log(tr("log.noDrawing"))
			end
			object = setmetatable({ Visible = false }, { __index = function() end })
		end
		for property, value in pairs(properties or {}) do
			object[property] = value
		end
		App.drawings[#App.drawings + 1] = object
		return object
	end

	local function newAccentDrawing(kind, properties)
		properties = properties or {}
		properties.Color = theme.accent
		local object = newDrawing(kind, properties)
		accentDrawings[#accentDrawings + 1] = object
		return object
	end

	onAccent(function(color)
		for _, drawing in ipairs(accentDrawings) do
			pcall(function()
				drawing.Color = color
			end)
		end
	end)

	-- Hitbox viewer. Template parts are never in Workspace, so a projected
	-- wireframe grid is used instead of adornments.
	local HITBOX_WIRE_EDGES = {
		{ 1, 2 }, { 1, 3 }, { 1, 5 }, { 2, 4 }, { 2, 6 }, { 3, 4 },
		{ 3, 7 }, { 4, 8 }, { 5, 6 }, { 5, 7 }, { 6, 8 }, { 7, 8 },
	}
	local HITBOX_VIEW_DEFAULT_SCALE = 0.1
	local hitboxViewPool = nil
	local hitboxEntryCache = { at = 0, map = {} }

	local function wireCorners(center, size)
		local half = size * 0.5
		local corners = {}
		local index = 1
		for _, x in ipairs({ -1, 1 }) do
			for _, y in ipairs({ -1, 1 }) do
				for _, z in ipairs({ -1, 1 }) do
					corners[index] = center + Vector3.new(half.X * x, half.Y * y, half.Z * z)
					index = index + 1
				end
			end
		end
		return corners
	end

	local function getHitboxViewPool()
		if hitboxViewPool then
			return hitboxViewPool
		end
		local pool = { lines = {} }
		for index = 1, 12 do
			pool.lines[index] = newAccentDrawing("Line", {
				Thickness = 1,
				Transparency = 0.35,
				Visible = false,
			})
		end
		pool.label = newDrawing("Text", {
			Size = 13,
			Center = true,
			Outline = true,
			OutlineColor = Color3.new(0, 0, 0),
			Color = Color3.fromRGB(235, 240, 250),
			Font = drawingFonts.Plex,
			Visible = false,
		})
		hitboxViewPool = pool
		return pool
	end

	local function hideHitboxViewer()
		if not hitboxViewPool then
			return
		end
		for _, line in ipairs(hitboxViewPool.lines) do
			line.Visible = false
		end
		hitboxViewPool.label.Visible = false
	end

	-- Template folders are rescanned at most once a second; the viewer only needs
	-- the selected move's size.
	local function findHitboxEntry(moveName)
		if not moveName then
			return nil
		end
		local now = os.clock()
		if now >= hitboxEntryCache.at then
			hitboxEntryCache.at = now + 1
			hitboxEntryCache.map = {}
			for _, entry in ipairs(collectAssemblies()) do
				hitboxEntryCache.map[entry.name] = entry
			end
		end
		return hitboxEntryCache.map[string.lower(moveName)]
			or (string.lower(moveName) == "jumpset" and hitboxEntryCache.map.set)
			or nil
	end

	local function previewMoveName(feature)
		local choice = feature.values.preview or "auto"
		if choice ~= "auto" then
			return choice
		end
		if os.clock() - lastMoveState.at <= 2.5 and lastMoveState.name then
			return lastMoveState.name
		end
		return "spike"
	end

	updateHitboxViewer = function(camera)
		local feature = App.featureById.hitboxView
		if not camera or not feature or not feature.enabled or App.dead then
			hideHitboxViewer()
			return
		end
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root then
			hideHitboxViewer()
			return
		end
		local entry = findHitboxEntry(previewMoveName(feature))
		if not entry then
			hideHitboxViewer()
			return
		end
		local pool = getHitboxViewPool()
		local scale = math.clamp(feature.values.scale or HITBOX_VIEW_DEFAULT_SCALE, 0.03, 0.5)
		local size = entry.part.Size * scale
		local center = root.Position
		local corners = wireCorners(center, size)
		local screen = {}
		for index, corner in ipairs(corners) do
			local point = camera:WorldToViewportPoint(corner)
			if point.Z > 0 then
				screen[index] = Vector2.new(point.X, point.Y)
			end
		end
		for edgeIndex, edge in ipairs(HITBOX_WIRE_EDGES) do
			local line = pool.lines[edgeIndex]
			local from = screen[edge[1]]
			local to = screen[edge[2]]
			if from and to then
				line.From = from
				line.To = to
				line.Visible = true
			else
				line.Visible = false
			end
		end
		local labelPoint = camera:WorldToViewportPoint(center + Vector3.new(0, size.Y * 0.5 + 0.6, 0))
		if labelPoint.Z > 0 then
			pool.label.Text = string.format("%s  %.1f x %.1f x %.1f", entry.label, size.X, size.Y, size.Z)
			pool.label.Position = Vector2.new(labelPoint.X, labelPoint.Y - 6)
			pool.label.Visible = true
		else
			pool.label.Visible = false
		end
	end

	local playerEspPool = {}
	local espDrawings = {}

	local function trackEspDrawing(object)
		espDrawings[#espDrawings + 1] = object
		return object
	end

	local function untrackEspDrawing(object)
		for index = #espDrawings, 1, -1 do
			if espDrawings[index] == object then
				table.remove(espDrawings, index)
			end
		end
	end

	-- Hides every ESP drawing, including ones whose pool registration failed.
	local function hideAllEspDrawings()
		for _, object in ipairs(espDrawings) do
			pcall(function()
				object.Visible = false
			end)
		end
	end

	local function getPlayerPool(player)
		local pool = playerEspPool[player]
		if pool then
			return pool
		end
		local created = {}
		local ok, built = pcall(function()
			local lines = {}
			for index = 1, 4 do
				local line = newAccentDrawing("Line", {
					Thickness = 1,
					Transparency = 0.15,
					Visible = false,
				})
				created[#created + 1] = line
				lines[index] = line
			end
			local name = newDrawing("Text", {
				Size = 12,
				Center = true,
				Outline = true,
				OutlineColor = Color3.new(0, 0, 0),
				Color = Color3.new(1, 1, 1),
				Font = drawingFonts.Plex,
				Visible = false,
			})
			created[#created + 1] = name
			local distance = newDrawing("Text", {
				Size = 11,
				Center = true,
				Outline = true,
				OutlineColor = Color3.new(0, 0, 0),
				Color = Color3.fromRGB(200, 205, 220),
				Font = drawingFonts.Plex,
				Visible = false,
			})
			created[#created + 1] = distance
			local tracer = newAccentDrawing("Line", {
				Thickness = 1,
				Transparency = 0.35,
				Visible = false,
			})
			created[#created + 1] = tracer
			local facing = newAccentDrawing("Line", {
				Thickness = 2,
				Transparency = 0.2,
				Visible = false,
			})
			created[#created + 1] = facing
			return {
				lines = lines,
				name = name,
				distance = distance,
				tracer = tracer,
				facing = facing,
			}
		end)
		if not ok or not built then
			for _, object in ipairs(created) do
				pcall(function()
					object.Visible = false
				end)
				pcall(function()
					object:Destroy()
				end)
			end
			return nil
		end
		for _, object in ipairs(created) do
			trackEspDrawing(object)
		end
		playerEspPool[player] = built
		return built
	end

	local function hidePlayerPool(pool)
		if not pool then
			return
		end
		for _, line in ipairs(pool.lines) do
			line.Visible = false
		end
		pool.name.Visible = false
		pool.distance.Visible = false
		pool.tracer.Visible = false
		pool.facing.Visible = false
	end

	-- Free the drawings of players who left so the pool cannot grow forever.
	connect(Players.PlayerRemoving, function(player)
		local pool = playerEspPool[player]
		if not pool then
			return
		end
		for _, line in ipairs(pool.lines) do
			pcall(function()
				line:Destroy()
			end)
			untrackEspDrawing(line)
		end
		for _, object in ipairs({ pool.name, pool.distance, pool.tracer, pool.facing }) do
			pcall(function()
				object:Destroy()
			end)
			untrackEspDrawing(object)
		end
		playerEspPool[player] = nil
	end)

	local ballMarker = newAccentDrawing("Circle", {
		Thickness = 1.5,
		Filled = false,
		Radius = 10,
		Transparency = 0.2,
		Visible = false,
	})
	local ballTracer = newAccentDrawing("Line", {
		Thickness = 1,
		Transparency = 0.35,
		Visible = false,
	})
	local ballLabel = newDrawing("Text", {
		Size = 12,
		Center = true,
		Outline = true,
		OutlineColor = Color3.new(0, 0, 0),
		Color = Color3.new(1, 1, 1),
		Font = drawingFonts.Plex,
		Visible = false,
	})
	local landingMarker = newAccentDrawing("Circle", {
		Thickness = 1.5,
		Filled = false,
		Radius = 7,
		Transparency = 0.3,
		Visible = false,
	})
	local predictLines = {}

	local function hideBallDrawings()
		ballMarker.Visible = false
		ballTracer.Visible = false
		ballLabel.Visible = false
	end

	local function updatePlayerEsp(camera)
		local feature = App.featureById.playerEsp
		if not feature or not feature.enabled or not camera then
			for _, pool in pairs(playerEspPool) do
				hidePlayerPool(pool)
			end
			hideAllEspDrawings()
			return
		end
		local showNames = feature.values.showNames ~= false
		local showDistance = feature.values.showDistance ~= false
		local showTracer = feature.values.showTracer ~= false
		local showFacing = feature.values.showFacing ~= false
		local viewport = camera.ViewportSize
		local used = {}

		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= localPlayer then
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if character and humanoid and humanoid.Health > 0 then
					local ok, boxCFrame, boxSize = pcall(function()
						return character:GetBoundingBox()
					end)
					if ok and boxCFrame then
						local centerPoint = camera:WorldToViewportPoint(boxCFrame.Position)
						local minX, minY = math.huge, math.huge
						local maxX, maxY = -math.huge, -math.huge
						local half = boxSize * 0.5
						local projectedCount = 0
						if centerPoint.Z > 0 then
							for _, signX in ipairs({ -1, 1 }) do
								for _, signY in ipairs({ -1, 1 }) do
									for _, signZ in ipairs({ -1, 1 }) do
										local corner = boxCFrame
											* Vector3.new(half.X * signX, half.Y * signY, half.Z * signZ)
										local projected = camera:WorldToViewportPoint(corner)
										if projected.Z > 0 then
											projectedCount = projectedCount + 1
											minX = math.min(minX, projected.X)
											minY = math.min(minY, projected.Y)
											maxX = math.max(maxX, projected.X)
											maxY = math.max(maxY, projected.Y)
										end
									end
								end
							end
						end
						local valid = projectedCount >= 2
							and maxX > 0
							and maxY > 0
							and minX < viewport.X
							and minY < viewport.Y
						if valid then
							local pool = getPlayerPool(player)
							if not pool then
								continue
							end
							used[player] = true
							local topLeft = Vector2.new(minX, minY)
							local topRight = Vector2.new(maxX, minY)
							local bottomRight = Vector2.new(maxX, maxY)
							local bottomLeft = Vector2.new(minX, maxY)
							pool.lines[1].From = topLeft
							pool.lines[1].To = topRight
							pool.lines[2].From = topRight
							pool.lines[2].To = bottomRight
							pool.lines[3].From = bottomRight
							pool.lines[3].To = bottomLeft
							pool.lines[4].From = bottomLeft
							pool.lines[4].To = topLeft
							for _, line in ipairs(pool.lines) do
								line.Visible = true
							end
							local centerX = (minX + maxX) * 0.5
							pool.name.Text = player.Name
							pool.name.Position = Vector2.new(centerX, minY - 16)
							pool.name.Visible = showNames
							pool.distance.Text = string.format("%d studs", math.floor((boxCFrame.Position - camera.CFrame.Position).Magnitude))
							pool.distance.Position = Vector2.new(centerX, maxY + 2)
							pool.distance.Visible = showDistance
							pool.tracer.From = Vector2.new(viewport.X * 0.5, viewport.Y)
							pool.tracer.To = Vector2.new(centerX, maxY)
							pool.tracer.Visible = showTracer
							local rootPart = character:FindFirstChild("HumanoidRootPart")
							local facingVisible = false
							if showFacing and rootPart then
								local origin = camera:WorldToViewportPoint(rootPart.Position)
								local tip = camera:WorldToViewportPoint(rootPart.Position + rootPart.CFrame.LookVector * 4)
								if origin.Z > 0 and tip.Z > 0 then
									pool.facing.From = Vector2.new(origin.X, origin.Y)
									pool.facing.To = Vector2.new(tip.X, tip.Y)
									facingVisible = true
								end
							end
							pool.facing.Visible = facingVisible
						else
							local pool = playerEspPool[player]
							if pool then
								hidePlayerPool(pool)
							end
						end
					end
				end
			end
		end

		for player, pool in pairs(playerEspPool) do
			if not used[player] then
				hidePlayerPool(pool)
			end
		end
	end

	local function updateBallEsp(camera)
		local espFeature = App.featureById.ballEsp
		local predictFeature = App.featureById.ballPredict
		local showEsp = espFeature and espFeature.enabled
		local showPredict = predictFeature and predictFeature.enabled
		local _, part = getBall()
		if not part or not camera or (not showEsp and not showPredict) then
			hideBallDrawings()
			for _, line in ipairs(predictLines) do
				line.Visible = false
			end
			landingMarker.Visible = false
			return
		end

		local viewport = camera.ViewportSize
		local point = camera:WorldToViewportPoint(part.Position)
		if showEsp and point.Z > 0 then
			ballMarker.Position = Vector2.new(point.X, point.Y)
			ballMarker.Visible = true
			local showDistance = espFeature.values.showDistance ~= false
			local showTracer = espFeature.values.showTracer ~= false
			ballLabel.Text = showDistance
				and string.format("BALL  %d studs", math.floor((part.Position - camera.CFrame.Position).Magnitude))
				or "BALL"
			ballLabel.Position = Vector2.new(point.X, point.Y - 22)
			ballLabel.Visible = true
			ballTracer.From = Vector2.new(viewport.X * 0.5, viewport.Y)
			ballTracer.To = Vector2.new(point.X, point.Y)
			ballTracer.Visible = showTracer
		else
			hideBallDrawings()
		end

		if not showPredict then
			for _, line in ipairs(predictLines) do
				line.Visible = false
			end
			landingMarker.Visible = false
			return
		end

		local points = {}
		local position = part.Position
		local velocity = part.AssemblyLinearVelocity
		local gravity = Workspace.Gravity
		local step = 0.1
		for _ = 1, 22 do
			points[#points + 1] = position
			velocity = velocity + Vector3.new(0, -gravity * step, 0)
			position = position + velocity * step
			if position.Y <= 1 then
				points[#points + 1] = position
				break
			end
		end

		local projected = {}
		for _, pathPoint in ipairs(points) do
			local screenPoint = camera:WorldToViewportPoint(pathPoint)
			projected[#projected + 1] = screenPoint.Z > 0
				and Vector2.new(screenPoint.X, screenPoint.Y)
				or nil
		end

		for index = 1, #projected - 1 do
			local line = predictLines[index]
			if not line then
				line = newAccentDrawing("Line", {
					Thickness = 1,
					Transparency = 0.45,
					Visible = false,
				})
				predictLines[index] = line
			end
			local fromPoint = projected[index]
			local toPoint = projected[index + 1]
			if fromPoint and toPoint then
				line.From = fromPoint
				line.To = toPoint
				line.Visible = true
			else
				line.Visible = false
			end
		end
		for index = #projected, #predictLines do
			predictLines[index].Visible = false
		end
		local landing = projected[#projected]
		if landing then
			landingMarker.Position = landing
			landingMarker.Visible = true
		else
			landingMarker.Visible = false
		end
	end

		return {
			combatTab = combatTab,
			visualsTab = visualsTab,
			utilityTab = utilityTab,
			ATTRIBUTE_BY_FEATURE = ATTRIBUTE_BY_FEATURE,
			setBoost = setBoost,
			resetBoosts = resetBoosts,
			resetMovementBase = resetMovementBase,
			applyMovement = applyMovement,
			restoreMovement = restoreMovement,
			applyHitboxes = applyHitboxes,
			restoreHitboxes = restoreHitboxes,
			updateHitboxViewer = updateHitboxViewer,
			getBall = getBall,
			getNetFrame = getNetFrame,
			fireServe = fireServe,
			doMove = doMove,
			getGameController = getGameController,
			installBallHook = installBallHook,
			powerFeatureActive = powerFeatureActive,
			powerDiag = powerDiag,
			ballHookState = ballHookState,
			updatePlayerEsp = updatePlayerEsp,
			updateBallEsp = updateBallEsp,
			hidePlayerPool = hidePlayerPool,
			hideAllEspDrawings = hideAllEspDrawings,
			hideBallDrawings = hideBallDrawings,
			playerEspPool = playerEspPool,
			predictLines = predictLines,
			landingMarker = landingMarker,
			destroyHitboxViewer = function()
				if not hitboxViewPool then
					return
				end
				for _, line in ipairs(hitboxViewPool.lines) do
					pcall(function()
						line:Destroy()
					end)
				end
				pcall(function()
					hitboxViewPool.label:Destroy()
				end)
				hitboxViewPool = nil
			end,
		}
end)()

-- Exposed for the in-game diagnostic panel and for testing from the console.
App.core = core

local function buildFeatures()
	-- Combat features.
	do
	local fastSpike
	fastSpike = makeFeature(core.combatTab, {
		id = "fastSpike",
		nameKey = "feature.fastSpike.name",
		descKey = "feature.fastSpike.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	fastSpike:AddSlider({
		id = "charge",
		nameKey = "setting.charge",
		descriptionKey = "setting.chargeDesc",
		min = 0.3,
		max = 5,
		step = 0.1,
		default = 1,
	})
	fastSpike:AddSlider({
		id = "drop",
		nameKey = "setting.dropAngle",
		descriptionKey = "setting.dropAngleDesc",
		min = 0,
		max = 45,
		step = 1,
		default = 0,
	})

	end
	do
	local fastDive
	fastDive = makeFeature(core.combatTab, {
		id = "fastDive",
		nameKey = "feature.fastDive.name",
		descKey = "feature.fastDive.desc",
		callback = function(enabled)
			core.setBoost("Multiplier_DiveSpeed", enabled and (fastDive.values.multiplier or 2) or 1)
		end,
	})
	fastDive:AddSlider({
		id = "multiplier",
		nameKey = "setting.multiplier",
		descriptionKey = "setting.multiplierDesc",
		min = 1,
		max = 5,
		step = 0.1,
		default = 2,
		callback = function(value)
			if fastDive.enabled then
				core.setBoost("Multiplier_DiveSpeed", value)
			end
		end,
	})

	end
	do
	local jumpPower
	jumpPower = makeFeature(core.combatTab, {
		id = "jumpPower",
		nameKey = "feature.jumpPower.name",
		descKey = "feature.jumpPower.desc",
		callback = function(enabled)
			if enabled then
				core.resetMovementBase()
			end
			core.setBoost("Multiplier_JumpPower", enabled and (jumpPower.values.multiplier or 1.4) or 1)
		end,
	})
	jumpPower:AddSlider({
		id = "multiplier",
		nameKey = "setting.multiplier",
		descriptionKey = "setting.multiplierDesc",
		min = 1,
		max = 4,
		step = 0.1,
		default = 1.4,
		callback = function(value)
			if jumpPower.enabled then
				core.setBoost("Multiplier_JumpPower", value)
			end
		end,
	})

	end
	do
	local moveSpeed
	moveSpeed = makeFeature(core.combatTab, {
		id = "moveSpeed",
		nameKey = "feature.moveSpeed.name",
		descKey = "feature.moveSpeed.desc",
		callback = function(enabled)
			if enabled then
				core.resetMovementBase()
			end
			core.setBoost("Multiplier_Speed", enabled and (moveSpeed.values.multiplier or 1.5) or 1)
		end,
	})
	moveSpeed:AddSlider({
		id = "multiplier",
		nameKey = "setting.multiplier",
		descriptionKey = "setting.multiplierDesc",
		min = 1,
		max = 3,
		step = 0.1,
		default = 1.5,
		callback = function(value)
			if moveSpeed.enabled then
				core.setBoost("Multiplier_Speed", value)
			end
		end,
	})

	end
	do
	local servePower
	servePower = makeFeature(core.combatTab, {
		id = "servePower",
		nameKey = "feature.servePower.name",
		descKey = "feature.servePower.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	servePower:AddSlider({
		id = "percent",
		nameKey = "setting.powerPercent",
		descriptionKey = "setting.powerPercentDesc",
		min = 50,
		max = 300,
		step = 5,
		default = 100,
	})

	end
	do
	local autoHit = makeFeature(core.combatTab, {
		id = "autoHit",
		nameKey = "feature.autoHit.name",
		descKey = "feature.autoHit.desc",
	})
	autoHit:AddSlider({
		id = "radius",
		nameKey = "setting.radius",
		descriptionKey = "setting.radiusDesc",
		min = 3,
		max = 25,
		step = 1,
		default = 9,
	})
	autoHit:AddDropdown({
		id = "action",
		nameKey = "setting.autoHitAction",
		descriptionKey = "setting.autoHitActionDesc",
		options = {
			{ value = "auto", key = "action.auto" },
			{ value = "set", key = "action.set" },
			{ value = "spike", key = "action.spike" },
			{ value = "bump", key = "action.bump" },
			{ value = "block", key = "action.block" },
			{ value = "dive", key = "action.dive" },
		},
		default = "auto",
	})

	end
	do
	local autoBlock = makeFeature(core.combatTab, {
		id = "autoBlock",
		nameKey = "feature.autoBlock.name",
		descKey = "feature.autoBlock.desc",
	})
	autoBlock:AddSlider({
		id = "zone",
		nameKey = "setting.zoneDepth",
		descriptionKey = "setting.zoneDepthDesc",
		min = 4,
		max = 40,
		step = 1,
		default = 22,
	})
	autoBlock:AddSlider({
		id = "reach",
		nameKey = "setting.blockReach",
		descriptionKey = "setting.blockReachDesc",
		min = 4,
		max = 32,
		step = 1,
		default = 14,
	})
	autoBlock:AddSlider({
		id = "window",
		nameKey = "setting.blockWindow",
		descriptionKey = "setting.blockWindowDesc",
		min = 0.15,
		max = 0.8,
		step = 0.05,
		default = 0.55,
	})

	end
	do
	local maxServe = makeFeature(core.combatTab, {
		id = "maxServe",
		nameKey = "feature.maxServe.name",
		descKey = "feature.maxServe.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	maxServe:AddCheckbox({
		id = "zHotkey",
		nameKey = "setting.zHotkey",
		descriptionKey = "setting.zHotkeyDesc",
		default = true,
		callback = function(value)
			App.maxServeZ = value
		end,
	})
	maxServe:AddButton({
		id = "serveNow",
		nameKey = "setting.serveNow",
		callback = core.fireServe,
	})

	end
	-- Visual features.
	do
	local playerEsp = makeFeature(core.visualsTab, {
		id = "playerEsp",
		nameKey = "feature.playerEsp.name",
		descKey = "feature.playerEsp.desc",
		callback = function(enabled)
			if not enabled then
				for _, pool in pairs(core.playerEspPool) do
					core.hidePlayerPool(pool)
				end
				core.hideAllEspDrawings()
			end
		end,
	})
	playerEsp:AddCheckbox({
		id = "showNames",
		nameKey = "setting.showNames",
		default = true,
	})
	playerEsp:AddCheckbox({
		id = "showDistance",
		nameKey = "setting.showDistance",
		default = true,
	})
	playerEsp:AddCheckbox({
		id = "showTracer",
		nameKey = "setting.showTracer",
		descriptionKey = "setting.tracerDesc",
		default = false,
	})
	playerEsp:AddCheckbox({
		id = "showFacing",
		nameKey = "setting.showFacing",
		descriptionKey = "setting.facingDesc",
		default = true,
	})

	end
	do
	local ballEsp = makeFeature(core.visualsTab, {
		id = "ballEsp",
		nameKey = "feature.ballEsp.name",
		descKey = "feature.ballEsp.desc",
		callback = function(enabled)
			if not enabled then
				core.hideBallDrawings()
			end
		end,
	})
	ballEsp:AddCheckbox({
		id = "showDistance",
		nameKey = "setting.showDistance",
		default = true,
	})
	ballEsp:AddCheckbox({
		id = "showTracer",
		nameKey = "setting.showTracer",
		descriptionKey = "setting.tracerDesc",
		default = false,
	})

	end
	makeFeature(core.visualsTab, {
		id = "ballPredict",
		nameKey = "feature.ballPredict.name",
		descKey = "feature.ballPredict.desc",
		callback = function(enabled)
			if not enabled then
				for _, line in ipairs(core.predictLines) do
					line.Visible = false
				end
				core.landingMarker.Visible = false
			end
		end,
	})

	local hitboxView = makeFeature(core.visualsTab, {
		id = "hitboxView",
		nameKey = "feature.hitboxView.name",
		descKey = "feature.hitboxView.desc",
	})
	hitboxView:AddSlider({
		id = "scale",
		nameKey = "setting.scale",
		descriptionKey = "setting.scaleDesc",
		min = 0.03,
		max = 0.5,
		step = 0.01,
		default = 0.1,
	})
	hitboxView:AddDropdown({
		id = "preview",
		nameKey = "setting.preview",
		descriptionKey = "setting.previewDesc",
		default = "auto",
		options = {
			{ value = "auto", key = "action.auto" },
			{ value = "spike", key = "move.spike" },
			{ value = "bump", key = "move.bump" },
			{ value = "set", key = "move.set" },
			{ value = "block", key = "move.block" },
			{ value = "dive", key = "move.dive" },
			{ value = "serve", key = "move.serve" },
		},
	})

	do
	local hitboxExtender = makeFeature(core.visualsTab, {
		id = "hitboxExtender",
		nameKey = "feature.hitboxExtender.name",
		descKey = "feature.hitboxExtender.desc",
		callback = function(enabled)
			if enabled then
				core.applyHitboxes()
			else
				core.restoreHitboxes()
			end
		end,
	})
	hitboxExtender:AddSlider({
		id = "size",
		nameKey = "setting.size",
		descriptionKey = "setting.sizeDesc",
		min = 1,
		max = 5,
		step = 0.1,
		default = 1.6,
		callback = function()
			if hitboxExtender.enabled then
				core.applyHitboxes()
			end
		end,
	})
	hitboxExtender:AddDropdown({
		id = "move",
		nameKey = "setting.move",
		descriptionKey = "setting.moveDesc",
		default = "all",
		options = {
			{ key = "move.all", value = "all" },
			{ key = "move.spike", value = "spike" },
			{ key = "move.dive", value = "dive" },
			{ key = "move.set", value = "set" },
			{ key = "move.block", value = "block" },
			{ key = "move.bump", value = "bump" },
			{ key = "move.serve", value = "serve" },
		},
		callback = function()
			if hitboxExtender.enabled then
				core.applyHitboxes()
			end
		end,
	})

	end
	-- Utility features.
	do
	local setPower
	setPower = makeFeature(core.utilityTab, {
		id = "setPower",
		nameKey = "feature.setPower.name",
		descKey = "feature.setPower.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	setPower:AddSlider({
		id = "charge",
		nameKey = "setting.charge",
		descriptionKey = "setting.chargeDesc",
		min = 0.2,
		max = 5,
		step = 0.1,
		default = 1,
	})

	end
	do
	local blockPower
	blockPower = makeFeature(core.utilityTab, {
		id = "blockPower",
		nameKey = "feature.blockPower.name",
		descKey = "feature.blockPower.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	blockPower:AddSlider({
		id = "charge",
		nameKey = "setting.charge",
		descriptionKey = "setting.chargeDesc",
		min = 0.5,
		max = 5,
		step = 0.1,
		default = 1,
	})

	end
	do
	local bumpPower
	bumpPower = makeFeature(core.utilityTab, {
		id = "bumpPower",
		nameKey = "feature.bumpPower.name",
		descKey = "feature.bumpPower.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	bumpPower:AddSlider({
		id = "charge",
		nameKey = "setting.charge",
		descriptionKey = "setting.chargeDesc",
		min = 0,
		max = 5,
		step = 0.1,
		default = 1,
	})

	end
	do
	local tiltPower
	tiltPower = makeFeature(core.utilityTab, {
		id = "tiltPower",
		nameKey = "feature.tiltPower.name",
		descKey = "feature.tiltPower.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook()
			end
		end,
	})
	tiltPower:AddSlider({
		id = "strength",
		nameKey = "setting.tiltStrength",
		descriptionKey = "setting.tiltStrengthDesc",
		min = 0.5,
		max = 3,
		step = 0.1,
		default = 1,
	})

	end
	-- Report button: dumps executor support, remote paths and hook state so a
	-- failing install can be diagnosed without touching a debugger.
	do
	local powerFix = makeFeature(core.utilityTab, {
		id = "powerDiag",
		nameKey = "feature.powerDiag.name",
		descKey = "feature.powerDiag.desc",
		callback = function(enabled)
			if enabled then
				core.installBallHook(true)
			end
		end,
	})
	powerFix:AddButton({
		id = "powerReport",
		nameKey = "setting.powerReport",
		callback = function()
			core.installBallHook(true)
			local report = core.powerDiag()
			App:Log(report)
			if env.clipboard then
				pcall(env.clipboard, report)
			end
		end,
	})

	end
	do
	local airRotateConnection
	local function setAirRotate(enabled)
		if airRotateConnection then
			airRotateConnection:Disconnect()
			airRotateConnection = nil
		end
		if not enabled then
			return
		end
		airRotateConnection = RunService.RenderStepped:Connect(function(delta)
			local character = localPlayer.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not (humanoid and root and humanoid.Health > 0) then
				return
			end
			humanoid.AutoRotate = true
			if humanoid.FloorMaterial == Enum.Material.Air then
				local camera = Workspace.CurrentCamera
				if camera then
					local look = camera.CFrame.LookVector
					local flat = Vector3.new(look.X, 0, look.Z)
					if flat.Magnitude > 0.01 then
						local current = root.CFrame
						local target = CFrame.lookAt(current.Position, current.Position + flat.Unit)
						root.CFrame = current:Lerp(target, math.clamp(delta * 6, 0, 1))
					end
				end
			end
		end)
	end
	App.unloadHooks[#App.unloadHooks + 1] = function()
		if airRotateConnection then
			airRotateConnection:Disconnect()
			airRotateConnection = nil
		end
	end

	makeFeature(core.utilityTab, {
		id = "airRotate",
		nameKey = "feature.airRotate.name",
		descKey = "feature.airRotate.desc",
		callback = setAirRotate,
	})

	end
	-- Protection: safe caps, guarded Kick swallow and panic unload.
	do
	local kickShieldState = {}
	App.kickShield = kickShieldState

	-- Kick is swallowed through __namecall, never by hooking Player.Kick. A direct
	-- hookfunction on that C method fires from Roblox's core threads during a
	-- server join, where executor globals are not safe, and it crashed the client.
	local function installKickShield()
		if kickShieldState.installed then
			kickShieldState.kick = true
			return
		end
		if not (env.hookMeta and env.namecall) then
			App:Log(tr("log.kickUnsupported"))
			return
		end
		local wrap = env.cclosure or function(callback)
			return callback
		end
		local okWrap, hookWrapper = pcall(wrap, function(self, ...)
			if kickShieldState.kick and self == localPlayer and env.namecall() == "Kick" then
				App:Log(tr("log.kickBlocked"))
				return
			end
			return kickShieldState.original(self, ...)
		end)
		if not okWrap or type(hookWrapper) ~= "function" then
			App:Log(tr("log.kickUnsupported"))
			return
		end
		local ok, original = pcall(env.hookMeta, game, "__namecall", hookWrapper)
		if not ok or type(original) ~= "function" or original == hookWrapper then
			App:Log(tr("log.kickUnsupported"))
			return
		end
		kickShieldState.original = original
		kickShieldState.installed = true
		kickShieldState.kick = true
	end

	local function setKickShield(enabled)
		if enabled then
			installKickShield()
		else
			kickShieldState.kick = false
		end
	end

	App.unloadHooks[#App.unloadHooks + 1] = function()
		kickShieldState.kick = false
	end

	local protection = makeFeature(core.utilityTab, {
		id = "protection",
		nameKey = "feature.protection.name",
		descKey = "feature.protection.desc",
	})
	protection:AddCheckbox({
		id = "safeMode",
		nameKey = "setting.safeMode",
		descriptionKey = "setting.safeModeDesc",
		default = false,
		callback = function(value)
			App.safeMode = value
			if not value then
				App:Log(tr("log.safeOff"))
			end
			for featureId, attribute in pairs(core.ATTRIBUTE_BY_FEATURE) do
				local feature = App.featureById[featureId]
				if feature and feature.enabled then
					core.setBoost(attribute, feature.values.multiplier or 1)
				end
			end
			if App.featureById.hitboxExtender and App.featureById.hitboxExtender.enabled then
				core.applyHitboxes()
			end
		end,
	})
	protection:AddCheckbox({
		id = "kickShield",
		nameKey = "setting.kickShield",
		descriptionKey = "setting.kickShieldDesc",
		default = false,
		callback = function(value)
			App.kickShieldEnabled = value
			setKickShield(value)
		end,
	})
	protection:AddButton({
		id = "panic",
		nameKey = "ui.panic",
		callback = function()
			App:Destroy()
		end,
	})

	end
	-- Shared input taps for the auto features.
	local virtualInputManager
	pcall(function()
		virtualInputManager = game:GetService("VirtualInputManager")
	end)

	local lastTapAt = {}

	local function tapKey(keyCode, virtualKey)
		local now = os.clock()
		if lastTapAt[keyCode] and now - lastTapAt[keyCode] < 0.25 then
			return
		end
		lastTapAt[keyCode] = now
		local sent = false
		if virtualInputManager then
			sent = pcall(function()
				virtualInputManager:SendKeyEvent(true, keyCode, false, game)
			end)
		end
		if not sent and virtualKey then
			pcall(function()
				keypress(virtualKey)
			end)
		end
		task.delay(0.12, function()
			if virtualInputManager then
				local released = pcall(function()
					virtualInputManager:SendKeyEvent(false, keyCode, false, game)
				end)
				if released then
					return
				end
			end
			if virtualKey then
				pcall(function()
					keyrelease(virtualKey)
				end)
			end
		end)
	end

	local lastClickAt = 0

	local function sendClick()
		local now = os.clock()
		if now - lastClickAt < 0.22 then
			return
		end
		lastClickAt = now
		if virtualInputManager then
			local pressed = pcall(function()
				virtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 1)
			end)
			if pressed then
				task.delay(0.05, function()
					pcall(function()
						virtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 1)
					end)
				end)
				return
			end
		end
		pcall(mouse1click)
	end

	-- VBL binds Set/Block and Dive through ContextActionService and lets the
	-- player remap them, so the live bindings are resolved instead of assuming
	-- Q and Ctrl.
	local BOUND_ACTION_BLOCKLIST = {
		"reset", "settings", "character", "camera", "menu", "chat", "sprint",
		"crouch", "emote", "inventory", "shop", "report", "scoreboard", "serve",
		"score", "sound", "select", "sensitivity", "safe", "assist",
	}
	local resolvedKeys = { at = 0, set = nil, dive = nil, signature = "" }

	local function classifyBoundAction(name)
		local lower = string.lower(name)
		lower = string.gsub(lower, "[%z\1-\31\128-\255]", "")
		lower = string.gsub(lower, "[^%a]", "")
		if lower == "" then
			return nil
		end
		for _, blocked in ipairs(BOUND_ACTION_BLOCKLIST) do
			if string.find(lower, blocked, 1, true) then
				return nil
			end
		end
		if string.find(lower, "dive", 1, true) then
			return "dive"
		end
		if string.find(lower, "block", 1, true) or string.find(lower, "set", 1, true) then
			return "set"
		end
		if string.find(lower, "spike", 1, true) or string.find(lower, "bump", 1, true) then
			return "spike"
		end
		return nil
	end

	local function collectBoundKeys(node, out)
		if type(node) ~= "table" then
			return
		end
		for _, value in pairs(node) do
			if typeof(value) == "EnumItem" then
				local ok, enumName = pcall(function()
					return tostring(value.EnumType)
				end)
				if ok and enumName == "Enum.KeyCode" then
					out[#out + 1] = value
				end
			elseif type(value) == "table" then
				collectBoundKeys(value, out)
			end
		end
	end

	local function refreshKeybinds()
		local now = os.clock()
		if now < resolvedKeys.at then
			return
		end
		resolvedKeys.at = now + 4
		local contextActionService = game:GetService("ContextActionService")
		local ok, info = pcall(function()
			return contextActionService:GetAllBoundActionInfo()
		end)
		if not ok or type(info) ~= "table" then
			return
		end
		local found = {}
		for actionName, actionInfo in pairs(info) do
			local category = classifyBoundAction(tostring(actionName))
			if category and not found[category] then
				local keys = {}
				collectBoundKeys(actionInfo, keys)
				for _, key in ipairs(keys) do
					if key ~= Enum.KeyCode.Unknown then
						found[category] = key
						break
					end
				end
			end
		end
		local changed = false
		if found.set and found.set ~= resolvedKeys.set then
			resolvedKeys.set = found.set
			changed = true
		end
		if found.dive and found.dive ~= resolvedKeys.dive then
			resolvedKeys.dive = found.dive
			changed = true
		end
		local signature = tostring(resolvedKeys.set) .. "|" .. tostring(resolvedKeys.dive)
		if changed and signature ~= resolvedKeys.signature then
			resolvedKeys.signature = signature
			App:Log(string.format(
				tr("log.keybinds"),
				resolvedKeys.set and resolvedKeys.set.Name or "Q",
				resolvedKeys.dive and resolvedKeys.dive.Name or "LeftControl"
			))
		end
	end

	local function tapBoundKey(category, fallback)
		refreshKeybinds()
		tapKey(resolvedKeys[category] or fallback)
	end

	local function sendBlockTap()
		tapBoundKey("set", Enum.KeyCode.Q)
	end

	-- Auto hit runs the game's own move. One move per ball: the latch clears
	-- only when the ball changes or the move had time to resolve, so a single
	-- touch can never fire a second set.
	local function tapForAction(action, airborne)
		if action == "set" or action == "block" then
			if action == "block" and not airborne then
				return false
			end
			sendBlockTap()
			return true
		end
		if action == "dive" then
			tapBoundKey("dive", Enum.KeyCode.LeftControl)
			return true
		end
		if action == "bump" then
			if airborne then
				return false
			end
			sendClick()
			return true
		end
		if action == "spike" then
			if not airborne then
				return false
			end
			sendClick()
			return true
		end
		sendClick()
		return true
	end

	task.spawn(function()
		local state = { ball = nil, at = 0, gap = 1.4, busy = false, logged = 0 }
		while not App.dead do
			local feature = App.featureById.autoHit
			-- The menu being open must not stop hits: gating on App.open is what
			-- made this feature look dead whenever the UI was up.
			if feature and feature.enabled and not state.busy
				and not UserInputService:GetFocusedTextBox() then
				local _, ballPart = core.getBall()
				local character = localPlayer.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if ballPart and humanoid and root and humanoid.Health > 0 then
					local radius = feature.values.radius or 9
					local now = os.clock()
					local action = feature.values.action or "auto"
					local hold = (action == "set" or action == "block" or action == "auto") and 1.4 or 0.9
					local fresh = state.ball ~= ballPart or now - state.at > (state.gap or hold)
					if fresh and (ballPart.Position - root.Position).Magnitude <= radius then
						local airborne = humanoid.FloorMaterial == Enum.Material.Air
						local move = action
						if move == "auto" then
							move = airborne and "spike" or "set"
							-- Standing at the net with the ball already over on the
							-- other side is a block, not an attack.
							local net = core.getNetFrame()
							if net then
								local away = (root.Position - net.position):Dot(net.normal)
								local sideSign = away >= 0 and 1 or -1
								local ballDepth = (ballPart.Position - net.position):Dot(net.normal * sideSign)
								if ballDepth > 0 and math.abs(away) <= 10 then
									move = "block"
								end
							end
						end
						if move == "block" and not airborne then
							move = "set"
						end
						state.busy = true
						-- A rejected hit (server answered false on Interact) has to
						-- be retried fast; latching it for the full hold made the
						-- feature skip the ball entirely on a bad angle.
						if App.ballHook then
							App.ballHook.lastReply = nil
						end
						local ok, err = core.doMove(move)
						if not ok then
							-- Executors without Knit access still get the input path.
							ok = tapForAction(move, airborne)
						end
						local reply = App.ballHook and App.ballHook.lastReply
						state.busy = false
						if ok then
							state.ball = ballPart
							state.at = os.clock()
							state.gap = reply == false and 0.3 or hold
						elseif err and state.logged < 3 then
							state.logged = state.logged + 1
							App:Log(string.format(tr("log.autoHitFail"), move, tostring(err)))
						end
					end
				end
			end
			task.wait(0.04 + math.random() * 0.02)
		end
	end)

	-- Auto block: blocks once when an enemy spike is about to cross the net.

	-- Resolve the incoming spike against the net plane. Returns ETA and crossing point when blockable.
	local ballTrack = { part = nil, position = nil, time = 0 }

	-- Physics velocity is the primary signal; a measured delta covers tweened/anchored balls.
	local function getBallVelocity(ballPart)
		local now = os.clock()
		local measured
		if ballTrack.part == ballPart and ballTrack.position then
			local delta = now - ballTrack.time
			if delta > 0.005 and delta < 0.25 then
				measured = (ballPart.Position - ballTrack.position) / delta
			end
		end
		ballTrack.part = ballPart
		ballTrack.position = ballPart.Position
		ballTrack.time = now

		local physics = ballPart.AssemblyLinearVelocity
		if physics and physics.Magnitude >= 10 then
			return physics
		end
		if measured and measured.Magnitude >= 10 then
			return measured
		end
		return nil
	end

	local function evaluateSpike(net, ballPart, velocity, root, reach, window)
		if not velocity then
			return nil
		end

		local sideSign = (root.Position - net.position):Dot(net.normal) >= 0 and 1 or -1
		local inward = net.normal * sideSign
		local depth = (ballPart.Position - net.position):Dot(inward)
		if depth > -0.5 then
			return nil
		end

		local approach = velocity:Dot(inward)
		if approach < 8 then
			return nil
		end
		local eta = -depth / approach
		if eta <= 0 or eta > window then
			return nil
		end

		local cross = ballPart.Position + velocity * eta
		local flatCross = Vector3.new(cross.X, 0, cross.Z)
		local flatRoot = Vector3.new(root.Position.X, 0, root.Position.Z)
		if (flatCross - flatRoot).Magnitude > reach then
			return nil
		end

		local netBottom = net.position.Y - net.part.Size.Y * 0.5
		local netTop = net.position.Y + net.part.Size.Y * 0.5
		if cross.Y < netBottom - 4 or cross.Y > netTop + 6 then
			return nil
		end

		return eta, cross
	end

	App.debugAutoBlock = evaluateSpike

	local autoBlockCooldown = 0

	task.spawn(function()
		while not App.dead do
			local feature = App.featureById.autoBlock
			if feature and feature.enabled
				and os.clock() >= autoBlockCooldown
				and not UserInputService:GetFocusedTextBox() then
				local character = localPlayer.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local _, ballPart = core.getBall()
				local ballVelocity = ballPart and getBallVelocity(ballPart) or nil
				local net = core.getNetFrame()
				if humanoid and root and ballPart and net and humanoid.Health > 0 then
					-- Only mid-air; the ground state must actually be Air.
					if humanoid.FloorMaterial == Enum.Material.Air then
						local sideSign = (root.Position - net.position):Dot(net.normal) >= 0 and 1 or -1
						local inward = net.normal * sideSign
						local ownDepth = (root.Position - net.position):Dot(inward)
						local zone = feature.values.zone or 22
						if ownDepth >= -4 and ownDepth <= zone then
							local eta = evaluateSpike(
								net,
								ballPart,
								ballVelocity,
								root,
								feature.values.reach or 14,
								feature.values.window or 0.55
							)
							if eta then
								autoBlockCooldown = os.clock() + 0.55 + math.random() * 0.15
								if not core.doMove("block") then
									sendBlockTap()
								end
							end
						end
					end
				end
			end
			task.wait(0.035 + math.random() * 0.015)
		end
	end)

	connect(UserInputService.InputBegan, function(input, gameProcessed)
		if App.dead or gameProcessed then
			return
		end
		if UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Z then
			local feature = App.featureById.maxServe
			if feature and feature.enabled and App.maxServeZ then
				core.fireServe()
			end
		end
	end)

	-- Panic unload: restores everything and removes the UI.
	connect(UserInputService.InputBegan, function(input, gameProcessed)
		if App.dead or gameProcessed then
			return
		end
		if UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.End then
			App:Destroy()
		end
	end)

	-- Re-apply boosts and hitboxes if the game overrides them.
	task.spawn(function()
		local tick = 0
		while not App.dead do
			task.wait(0.45 + math.random() * 0.15)
			if not App.dead then
				for featureId, attribute in pairs(core.ATTRIBUTE_BY_FEATURE) do
					local feature = App.featureById[featureId]
					if feature and feature.enabled then
						core.setBoost(attribute, feature.values.multiplier or 1)
					end
				end
				tick = tick + 1
				if tick % 3 == 0 then
					if App.featureById.hitboxExtender and App.featureById.hitboxExtender.enabled then
						core.applyHitboxes()
					end
				end
				if not core.ballHookState.installed and core.powerFeatureActive() then
					core.installBallHook()
				end
			end
		end
	end)

	local function destroyDrawings()
		for _, drawing in ipairs(App.drawings) do
			pcall(function()
				drawing:Destroy()
			end)
		end
		App.drawings = {}
	end

	function App:Destroy()
		if self.dead then
			return
		end
		self.dead = true
		for _, connection in ipairs(self.connections) do
			pcall(function()
				connection:Disconnect()
			end)
		end
		self.connections = {}
		for _, hook in ipairs(self.unloadHooks) do
			pcall(hook)
		end
		core.restoreHitboxes()
		core.restoreMovement()
		core.destroyHitboxViewer()
		core.resetBoosts()
		destroyDrawings()
		if screenGui then
			screenGui:Destroy()
		end
		if blur then
			blur:Destroy()
		end
		shared.PotentVBL = nil
	end

	-- Render loop for ESP and the projected hitbox viewer.
	connect(RunService.RenderStepped, function()
		if App.dead then
			return
		end
		local camera = Workspace.CurrentCamera
		core.updatePlayerEsp(camera)
		core.updateBallEsp(camera)
		core.updateHitboxViewer(camera)
		core.applyMovement()
	end)

	-- Initial state.
	setActiveTab(App.tabs[1], true)
	for _, tab in ipairs(App.tabs) do
		tab:UpdateHeight()
	end
	searchInput.PlaceholderText = tr("ui.search")
	chatInput.PlaceholderText = tr("ui.messagePlaceholder")
	App.SetOpen(true)
	App:Log(string.format(tr("log.loaded"), shortKeyName(App.menuKey)))
end
buildFeatures()
