-- Potent entry point. Upload this file as Main.lua next to PotentVBL.lua.
-- Set OWNER to your GitHub username, then upload both files to that repo.
local OWNER = "reyskiski"
local REPO = "potent-vbl"
local BRANCH = "main"
local FILE = "PotentVBL.lua"

local MARKER = "POTENT_PAYLOAD"

-- Visible notice so a failed fetch or a payload error is not silent.
local function notify(message)
	pcall(function()
		local players = game:GetService("Players")
		local gui = Instance.new("ScreenGui")
		gui.Name = "PotentNotice"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		local ok = pcall(function()
			gui.Parent = game:GetService("CoreGui")
		end)
		if not ok or not gui.Parent then
			gui.Parent = players.LocalPlayer:WaitForChild("PlayerGui", 5)
		end
		local frame = Instance.new("Frame")
		frame.Size = UDim2.fromOffset(420, 96)
		frame.Position = UDim2.new(0.5, -210, 0, 24)
		frame.BackgroundColor3 = Color3.fromRGB(24, 26, 32)
		frame.BorderSizePixel = 0
		local radius = Instance.new("UICorner")
		radius.CornerRadius = UDim.new(0, 10)
		radius.Parent = frame
		local label = Instance.new("TextLabel")
		label.Size = UDim2.new(1, -24, 1, -20)
		label.Position = UDim2.fromOffset(12, 10)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.Gotham
		label.TextSize = 13
		label.TextColor3 = Color3.fromRGB(255, 120, 120)
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Text = "Potent: " .. tostring(message)
		label.Parent = frame
		frame.Parent = gui
		task.delay(12, function()
			gui:Destroy()
		end)
	end)
end

if OWNER == "GANTI_USERNAME" or OWNER == "" then
	notify("Set OWNER di Main.lua ke username GitHub kamu dulu.")
	return warn("[Potent] Set OWNER di Main.lua ke username GitHub kamu dulu.")
end

-- Raw GitHub first, then three public mirrors. Any one of them working is enough.
local sources = {
	"https://raw.githubusercontent.com/%s/%s/%s/%s",
	"https://cdn.jsdelivr.net/gh/%s/%s@%s/%s",
	"https://raw.githack.com/%s/%s/%s/%s",
	"https://cdn.statically.io/gh/%s/%s/%s/%s",
}

local source
local lastError = "no source tried"
local buster = "?v=" .. tostring(os.time())

for _, template in ipairs(sources) do
	local url = string.format(template, OWNER, REPO, BRANCH, FILE) .. buster
	local ok, body = pcall(function()
		return game:HttpGet(url, true)
	end)
	-- The marker stops a 404 page or an HTML mirror error from reaching loadstring.
	if ok and type(body) == "string" and body:find(MARKER, 1, true) then
		source = body
		break
	end
	lastError = ok and ("marker missing: " .. url) or tostring(body)
end

if not source then
	notify("Gagal ambil payload. Cek koneksi atau pakai mirror lain. " .. tostring(lastError))
	return warn("[Potent] Gagal ambil payload: " .. tostring(lastError))
end

local chunk, compileError = loadstring(source, "PotentVBL")
if not chunk then
	notify("Compile gagal: " .. tostring(compileError))
	return warn("[Potent] Compile gagal: " .. tostring(compileError))
end

local ok, runError = pcall(chunk)
if not ok then
	notify("Runtime error: " .. tostring(runError))
	return warn("[Potent] Runtime error: " .. tostring(runError))
end

local app = shared and shared.PotentVBL
if app then
	print("[Potent] loaded v" .. tostring(app.version) .. " (" .. OWNER .. "/" .. REPO .. ")")
else
	warn("[Potent] payload jalan tapi app tidak terdaftar di shared.")
end
