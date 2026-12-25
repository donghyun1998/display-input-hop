-- 맥이 쓰는 화면 구성. PC 로 넘어간 동안 외장 모니터를 내장 화면의 미러로 만들어 창을 한 화면에 모은다

local log = require("display-input-hop.log")

local BUILTIN_UUID = "37D8832A-2D66-02CA-B9F7-8F30A301B230" -- Apple Silicon 맥북 내장 화면의 고정 UUID

-- Hammerspoon 이 PC 상태에서 강제로 꺼져도 다음에 켜질 때 되돌릴 수 있게 디스크에 둔다
local IS_MIRRORED_KEY = "displayInputHop.isMirrored"
local SAVED_MODE_KEY = "displayInputHop.savedBuiltinMode"

local function isBuiltin(screen)
  local name = screen:name() or ""
  return screen:getUUID() == BUILTIN_UUID or name:find("Built-in", 1, true) ~= nil
end

local function findScreen(predicate)
  return hs.fnutils.find(hs.screen.allScreens(), predicate)
end

local function isSameResolution(a, b)
  return a.w == b.w and a.h == b.h
end

local function setMode(screen, mode)
  local isChanged = screen:setMode(mode.w, mode.h, mode.scale, mode.freq, mode.depth)
  log.append(string.format("builtin mode %dx%d: %s", mode.w, mode.h, tostring(isChanged)))
  return isChanged
end

local function changeResolution(builtin, resolution)
  local mode = builtin:currentMode()
  if isSameResolution(mode, resolution) then return end
  hs.settings.set(SAVED_MODE_KEY, mode)
  setMode(builtin, { w = resolution.w, h = resolution.h, scale = mode.scale, freq = mode.freq, depth = mode.depth })
end

local function restoreResolution(builtin)
  local savedMode = hs.settings.get(SAVED_MODE_KEY)
  if savedMode and setMode(builtin, savedMode) then hs.settings.clear(SAVED_MODE_KEY) end
end

-- 미러 중인 외장 화면은 allScreens() 에서 빠져 찾을 수 없으므로 내장 화면 쪽에서 푼다
local function stopMirroring(builtin)
  if not hs.settings.get(IS_MIRRORED_KEY) then return end -- 사용자가 직접 켠 미러는 건드리지 않는다
  local isStopped = builtin:mirrorStop()
  log.append("mirror off: " .. tostring(isStopped))
  if isStopped then hs.settings.clear(IS_MIRRORED_KEY) end
end

local function createDisplays(externalName, mirrorMode)
  local function isExternal(screen)
    return screen:name() == externalName
  end

  local function useBuiltinOnly()
    local external, builtin = findScreen(isExternal), findScreen(isBuiltin)
    if not (external and builtin) then return end -- 이미 미러 중이거나, 덮개가 닫혀 내장 화면이 없다

    local isMirrored = external:mirrorOf(builtin)
    log.append("mirror on: " .. tostring(isMirrored))
    if not isMirrored then return end

    hs.settings.set(IS_MIRRORED_KEY, true)
    if mirrorMode then changeResolution(builtin, mirrorMode) end
  end

  local function restore()
    local builtin = findScreen(isBuiltin)
    if not builtin then return end
    stopMirroring(builtin)
    restoreResolution(builtin)
  end

  return { useBuiltinOnly = useBuiltinOnly, restore = restore }
end

return createDisplays
