-- Potent entry point. Upload this file as Main.lua next to PotentVBL.lua.
-- Set OWNER to your GitHub username, then upload both files to that repo.
local OWNER = "reyskiski"
local REPO = "potent-vbl"
local BRANCH = "main"
local FILE = "PotentVBL.lua"

local MARKER = "POTENT_PAYLOAD"

if OWNER == "GANTI_USERNAME" or OWNER == "" then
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

for _, template in ipairs(sources) do
	local url = string.format(template, OWNER, REPO, BRANCH, FILE)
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
	return warn("[Potent] Gagal ambil payload: " .. tostring(lastError))
end

local chunk, compileError = loadstring(source, "PotentVBL")
if not chunk then
	return warn("[Potent] Compile gagal: " .. tostring(compileError))
end

local ok, runError = pcall(chunk)
if not ok then
	return warn("[Potent] Runtime error: " .. tostring(runError))
end

local app = shared and shared.PotentVBL
if app then
	print("[Potent] loaded v" .. tostring(app.version) .. " (" .. OWNER .. "/" .. REPO .. ")")
else
	warn("[Potent] payload jalan tapi app tidak terdaftar di shared.")
end
