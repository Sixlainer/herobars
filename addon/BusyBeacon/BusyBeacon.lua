local BLOCK = 4
local HEADER = { 7, 4, 2, 1, 3, 5, 6, 0 }
local DATA_BYTES = 21
local DATA_BLOCKS = DATA_BYTES * 8 / 3
local TOTAL_BLOCKS = #HEADER + DATA_BLOCKS + 1
local FACTIONS = { Alliance = 1, Horde = 2 }
local INTERVAL = 0.1

local floor = math.floor
local issecret = issecretvalue or function() return false end

local function plain(value, fallback)
  if value == nil or issecret(value) then return fallback end
  return value
end

local frame = CreateFrame("Frame")
frame:SetFrameStrata("TOOLTIP")
frame:SetFrameLevel(9999)
frame:SetSize(TOTAL_BLOCKS * BLOCK, BLOCK)

local function applyScale()
  local _, physicalHeight = GetPhysicalScreenSize()
  frame:SetScale(768 / physicalHeight)
  frame:ClearAllPoints()
  frame:SetPoint("BOTTOMRIGHT")
end

local backdrop = frame:CreateTexture(nil, "BACKGROUND")
backdrop:SetAllPoints()
backdrop:SetColorTexture(0, 0, 0, 1)

local blocks, shown = {}, {}

for i = 1, TOTAL_BLOCKS do
  local t = frame:CreateTexture(nil, "ARTWORK")
  t:SetSize(BLOCK, BLOCK)
  t:SetPoint("TOPLEFT", (i - 1) * BLOCK, 0)
  if t.SetSnapToPixelGrid then
    t:SetSnapToPixelGrid(false)
    t:SetTexelSnappingBias(0)
  end
  blocks[i] = t
end

local function setBlock(index, bits)
  if shown[index] == bits then return end
  shown[index] = bits
  blocks[index]:SetColorTexture(floor(bits / 4) % 2, floor(bits / 2) % 2, bits % 2, 1)
end

for i, bits in ipairs(HEADER) do setBlock(i, bits) end
setBlock(TOTAL_BLOCKS, 5)

local bytes = {}
local counter = 0
local dead, ghost = false, false

local function put(offset, size, value)
  value = floor(plain(value, 0))
  local limit = 256 ^ size - 1
  if value < 0 then value = 0 elseif value > limit then value = limit end
  for i = size - 1, 0, -1 do
    bytes[offset + i] = value % 256
    value = floor(value / 256)
  end
end

local function update()
  local _, _, classID = UnitClass("player")
  local faction = FACTIONS[plain(UnitFactionGroup("player"), "")] or 0

  dead = plain(UnitIsDead("player"), dead) and true or false
  ghost = plain(UnitIsGhost("player"), ghost) and true or false

  local flags = 0
  if dead then flags = flags + 2 end
  if ghost then flags = flags + 4 end
  if IsResting() then flags = flags + 8 end

  counter = (counter + 1) % 256

  bytes[0] = 0xB6
  put(1, 1, UnitLevel("player"))
  put(2, 3, UnitXP("player"))
  put(5, 3, UnitXPMax("player"))
  put(8, 3, GetXPExhaustion())
  put(11, 1, classID)
  bytes[12] = faction
  bytes[13] = flags
  bytes[14] = counter
  put(15, 4, GetMoney())
  bytes[19] = 0

  local sum = 0
  for i = 0, DATA_BYTES - 2 do sum = (sum * 31 + bytes[i]) % 256 end
  bytes[DATA_BYTES - 1] = sum

  for b = 0, DATA_BLOCKS - 1 do
    local base = floor(b / 8) * 3
    local word = bytes[base] * 65536 + bytes[base + 1] * 256 + bytes[base + 2]
    local shift = 21 - (b % 8) * 3
    setBlock(#HEADER + b + 1, floor(word / 2 ^ shift) % 8)
  end
end

local elapsed = 0
frame:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  if elapsed >= INTERVAL then
    elapsed = 0
    update()
  end
end)

frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
frame:RegisterEvent("UI_SCALE_CHANGED")
frame:SetScript("OnEvent", function()
  applyScale()
  update()
end)

applyScale()

SLASH_BUSYBEACON1 = "/busybeacon"
SlashCmdList.BUSYBEACON = function()
  if frame:IsShown() then
    frame:Hide()
    print("BusyBeacon: off")
  else
    frame:Show()
    print("BusyBeacon: on")
  end
end
