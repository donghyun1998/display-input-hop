-- 사용자가 init.lua 에 적은 값을 한 번 읽어 검사한다. 이 뒤로는 값이 올바르다고 믿고 쓴다

local function assertConfig(isValid, message)
  if not isValid then error("display-input-hop: " .. message, 0) end
end

local function parseInputs(raw)
  local inputs = type(raw) == "table" and { mac = tonumber(raw.mac), pc = tonumber(raw.pc) } or {}
  assertConfig(inputs.mac and inputs.pc, 'inputs 는 { mac = "0x11", pc = "0x0F" } 모양이어야 합니다')
  return inputs
end

local function parseDetect(raw)
  local detectType = type(raw) == "table" and raw.type
  if detectType == "input" then return { type = "input" } end
  assertConfig(detectType == "usb", 'detect.type 은 "usb" 나 "input" 이어야 합니다')

  local hasDeviceId = type(raw.vendorID) == "number" and type(raw.productID) == "number"
  assertConfig(hasDeviceId, "USB 감지에는 vendorID 와 productID 가 필요합니다")
  return { type = "usb", vendorID = raw.vendorID, productID = raw.productID }
end

-- 빼면 내장 화면 해상도를 바꾸지 않는다
local function parseMirrorMode(raw)
  if raw == nil then return nil end
  local isResolution = type(raw) == "table" and type(raw.w) == "number" and type(raw.h) == "number"
  assertConfig(isResolution, "mirrorMode 는 { w = 1512, h = 982 } 모양이어야 합니다")
  return { w = raw.w, h = raw.h }
end

-- 빼면 단축키를 만들지 않는다
local function parseHotkey(raw)
  if raw == nil then return nil end
  local isHotkey = type(raw) == "table" and type(raw[1]) == "table" and type(raw[2]) == "string"
  assertConfig(isHotkey, 'hotkey 는 { { "ctrl", "alt", "cmd" }, "K" } 모양이어야 합니다')
  return { modifiers = raw[1], key = raw[2] }
end

local function parseConfig(raw)
  assertConfig(type(raw) == "table", "start() 에 설정을 넘겨야 합니다")
  assertConfig(type(raw.monitor) == "string", "monitor 에 모니터 이름을 적어야 합니다")
  return {
    monitor = raw.monitor,
    inputs = parseInputs(raw.inputs),
    detect = parseDetect(raw.detect),
    mirrorMode = parseMirrorMode(raw.mirrorMode),
    hotkey = parseHotkey(raw.hotkey),
  }
end

return parseConfig
