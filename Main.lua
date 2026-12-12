-- Potent entry point. Upload this file as Main.lua next to PotentVBL.lua.
-- Set OWNER to your GitHub username, then upload both files to that repo.
local OWNER = "reyskiski"
local REPO = "potent-vbl"
local BRANCH = "main"
local FILE = "PotentVBL.lua"

local MARKER = "POTENT_PAYLOAD"
local LOG_FILE = "potent_boot.txt"

-- Breadcrumbs go to disk so a hard client crash still leaves the last stage behind.
local function mark(text)
	pcall(appendfile, LOG_FILE, tostring(text) .. "\n")
end

local executorName = "unknown"
if type(identifyexecutor) == "function" then
	local ok, name = pcall(identifyexecutor)
	if ok and name then
		executorName = tostring(name)
	end
end

mark("boot " .. os.date("%H:%M:%S") .. " " .. executorName)

-- Visible notice so a failed fetch or a payload error is not silent.
local function notify(message)
	pcall(function()
		local players = game:GetService("Players")
		local gui = Instance.new("ScreenGui")
		gui.Name = "PotentNotice"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		local parentOk = pcall(function()
			local hidden = gethui and gethui()
			gui.Parent = hidden or game:GetService("CoreGui")
		end)
		if not parentOk or not gui.Parent then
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

-- request() is the executor's own HTTP path. game:HttpGet goes through the
-- client's HttpService hook, so it is only the fallback.
local function fetchUrl(url)
	if type(request) == "function" then
		local ok, response = pcall(request, {
			Url = url,
			Method = "GET",
		})
		if ok and type(response) == "table" and type(response.Body) == "string" then
			local status = tonumber(response.StatusCode) or 0
			if status == 0 or (status >= 200 and status < 300) then
				return response.Body, status
			end
		end
	end
	local httpOk, body = pcall(function()
		return game:HttpGet(url, true)
	end)
	if httpOk and type(body) == "string" then
		return body, 200
	end
	return nil, tostring(body)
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
	local ok, body, status = pcall(fetchUrl, url)
	if not ok then
		lastError = "fetch error: " .. tostring(body)
	elseif type(body) == "string" and body:find(MARKER, 1, true) then
		source = body
		mark("fetch ok " .. #body .. " " .. url)
		break
	else
		lastError = "bad body (" .. tostring(status) .. "): " .. url
	end
	mark("fetch fail " .. url .. " -> " .. tostring(lastError))
end

if not source then
	mark("give up " .. lastError)
	notify("Gagal ambil payload. Cek koneksi atau pakai mirror lain. " .. tostring(lastError))
	return warn("[Potent] Gagal ambil payload: " .. tostring(lastError))
end

local chunk, compileError = loadstring(source, "PotentVBL")
if not chunk then
	mark("compile fail " .. tostring(compileError))
	notify("Compile gagal: " .. tostring(compileError))
	return warn("[Potent] Compile gagal: " .. tostring(compileError))
end
mark("compile ok")

local ok, runError = pcall(chunk)
if not ok then
	mark("runtime fail " .. tostring(runError))
	notify("Runtime error: " .. tostring(runError))
	return warn("[Potent] Runtime error: " .. tostring(runError))
end

local app = shared and shared.PotentVBL
mark("run ok " .. tostring(app and app.version))

if app then
	print("[Potent] loaded v" .. tostring(app.version) .. " (" .. OWNER .. "/" .. REPO .. ")")
else
	warn("[Potent] payload jalan tapi app tidak terdaftar di shared.")
end
