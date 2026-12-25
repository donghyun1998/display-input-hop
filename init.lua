-- 외장 모니터가 PC 로 넘어가면 내장 화면의 미러로 만들고, 맥으로 돌아오면 푼다.
-- 입력을 바꿔도 macOS 는 모니터가 계속 연결된 것으로 보기 때문에 직접 감지해야 한다.
-- 설정 방법은 README.md 에 있다.

local MONITOR_INPUT_PATH = hs.configdir .. "/display-input-hop/monitor-input"
local LOG_PATH = hs.configdir .. "/display-input-hop.log"
local SAVED_MODE_KEY = "displayInputHop.savedBuiltinMode" -- Hammerspoon 이 죽어도 되돌릴 수 있게 디스크에 둔다
local BUILTIN_UUID = "37D8832A-2D66-02CA-B9F7-8F30A301B230" -- Apple Silicon 맥북 내장 화면의 고정 UUID

local USB_SETTLE_SECONDS = 0.2 -- 허브와 거기 물린 기기 이벤트가 한꺼번에 오므로 묶어서 한 번만 판정한다
local SCREEN_SETTLE_SECONDS = 1.5 -- 화면 변경·잠자기 복귀 직후에는 USB 가 늦게 붙어 잘못 판정할 수 있어 넉넉히 기다린다
local INPUT_POLL_SECONDS = 2

local M = {}

local function appendLog(message)
  local file = io.open(LOG_PATH, "a")
  if not file then return end
  local now = hs.timer.secondsSinceEpoch()
  file:write(os.date("%Y-%m-%d %H:%M:%S", math.floor(now)), string.format(".%03d ", math.floor(now % 1 * 1000)), message, "\n")
  file:close()
end

local function logUsbEvent(event)
  appendLog(string.format("usb %s %s (%s:%s)", event.eventType, event.productName, event.vendorID, event.productID))
end

local function findScreen(predicate)
  for _, screen in ipairs(hs.screen.allScreens()) do
    if predicate(screen) then return screen end
  end
end

local function findBuiltin()
  return findScreen(function(s) return s:getUUID() == BUILTIN_UUID or (s:name() or ""):find("Built%-in") ~= nil end)
end

local runningTasks = {} -- 끝나기 전에 GC 가 거둬 가지 않게 붙잡아 둔다

local function runMonitorInput(arguments, onExit)
  local task
  task = hs.task.new(MONITOR_INPUT_PATH, function(exitCode, stdout, stderr)
    runningTasks[task] = nil
    onExit(exitCode, stdout, stderr)
  end, arguments)
  runningTasks[task] = true
  if not task:start() then
    runningTasks[task] = nil
    onExit(-1, "", "cannot run " .. MONITOR_INPUT_PATH)
  end
end

-- 감지기: check(onHost) 는 "mac" | "pc" | "unknown" 을 넘기고, start(requestCheck) 는 다시 확인할 때마다 requestCheck 를 부른다

local function createUsbDetector(detect)
  local function check(onHost)
    for _, device in ipairs(hs.usb.attachedDevices() or {}) do
      if device.vendorID == detect.vendorID and device.productID == detect.productID then return onHost("mac") end
    end
    onHost("pc")
  end

  local function start(requestCheck)
    local timer = hs.timer.delayed.new(USB_SETTLE_SECONDS, requestCheck)
    local watcher = hs.usb.watcher.new(function(event)
      logUsbEvent(event)
      timer:start()
    end):start()
    return { timer, watcher }
  end

  return { check = check, start = start }
end

local function createInputDetector(inputs)
  local isChecking = false
  local waiting = {}

  -- 모니터가 답하지 않으면 어느 쪽인지 알 수 없다. PC 로 단정하면 연결이 잠깐 불안할 때 화면이 바뀐다
  local function parseHost(exitCode, stdout)
    local input = exitCode == 0 and tonumber((stdout:gsub("%s", ""))) or nil
    if not input then return "unknown" end
    return input == tonumber(inputs.mac) and "mac" or "pc"
  end

  local function check(onHost)
    waiting[#waiting + 1] = onHost
    if isChecking then return end
    isChecking = true
    runMonitorInput({ "get" }, function(exitCode, stdout)
      local callbacks, host = waiting, parseHost(exitCode, stdout)
      waiting, isChecking = {}, false
      for _, callback in ipairs(callbacks) do callback(host) end
    end)
  end

  local function start(requestCheck)
    return { hs.timer.doEvery(INPUT_POLL_SECONDS, requestCheck) }
  end

  return { check = check, start = start }
end

local function createDetector(config)
  if config.detect.type == "usb" then return createUsbDetector(config.detect) end
  return createInputDetector(config.inputs)
end

local function validateConfig(config)
  local function expect(condition, message)
    if not condition then error("display-input-hop: " .. message, 0) end
  end
  expect(type(config) == "table", "start() 에 설정을 넘겨야 합니다")
  expect(type(config.monitor) == "string", "monitor 에 모니터 이름을 적어야 합니다")
  expect(type(config.inputs) == "table" and tonumber(config.inputs.mac) and tonumber(config.inputs.pc), 'inputs 는 { mac = "0x11", pc = "0x0F" } 모양이어야 합니다')
  local detect = config.detect
  expect(type(detect) == "table" and (detect.type == "usb" or detect.type == "input"), 'detect.type 은 "usb" 나 "input" 이어야 합니다')
  expect(detect.type ~= "usb" or (type(detect.vendorID) == "number" and type(detect.productID) == "number"), "USB 감지에는 vendorID 와 productID 가 필요합니다")
end

-- 허브의 vendorID:productID 를 찾을 때 쓴다. 화면은 바꾸지 않고 기록만 한다
function M.watchUsb()
  M.running = { hs.usb.watcher.new(logUsbEvent):start() }
  appendLog("watching usb")
end

-- mirrorMode 와 hotkey 는 필요 없으면 뺀다
function M.start(config)
  validateConfig(config)

  local detector = createDetector(config)
  local menu = hs.menubar.new(true, "displayInputHop") -- 이름을 줘야 macOS 가 버튼 위치를 기억한다
  local lastHost = "unknown"
  -- 미러 중인 화면은 allScreens() 에서 빠지므로, 풀 때 쓰려고 마지막으로 본 객체를 들고 있는다
  local lastExternal = nil

  local function findExternal()
    return findScreen(function(s) return s:name() == config.monitor end)
  end

  local function setMode(screen, mode)
    local ok = screen:setMode(mode.w, mode.h, mode.scale, mode.freq, mode.depth)
    appendLog(string.format("builtin mode %dx%d: %s", mode.w, mode.h, tostring(ok)))
    return ok
  end

  local function enterMirrorMode(builtin)
    local target, mode = config.mirrorMode, builtin:currentMode()
    if not target or (mode.w == target.w and mode.h == target.h) then return end
    hs.settings.set(SAVED_MODE_KEY, { w = mode.w, h = mode.h, scale = mode.scale, freq = mode.freq, depth = mode.depth })
    setMode(builtin, { w = target.w, h = target.h, scale = mode.scale, freq = mode.freq, depth = mode.depth })
  end

  local function restoreBuiltinMode(builtin)
    local saved = hs.settings.get(SAVED_MODE_KEY)
    if saved and builtin and setMode(builtin, saved) then hs.settings.clear(SAVED_MODE_KEY) end
  end

  local function showMac()
    if not findExternal() and lastExternal then
      appendLog("mirror off: " .. tostring(lastExternal:mirrorStop()))
    end
    restoreBuiltinMode(findBuiltin())
  end

  local function showPc()
    local external, builtin = findExternal(), findBuiltin()
    if not (external and builtin) then return end -- 이미 미러 중이거나, 덮개가 닫혀 내장 화면이 없다
    local isMirrored = external:mirrorOf(builtin)
    appendLog("mirror on: " .. tostring(isMirrored))
    if isMirrored then enterMirrorMode(builtin) end
  end

  local function updateMenu(host)
    menu:setTitle(host == "pc" and "🖥" or "💻")
    menu:setTooltip((host == "pc" and "지금 PC. 클릭하면 맥으로 전환" or "지금 맥. 클릭하면 PC 로 전환") .. " (⌥클릭: Hammerspoon 콘솔)")
  end

  local function applyHost(host)
    if host == "unknown" then return end
    lastExternal = findExternal() or lastExternal
    lastHost = host
    updateMenu(host)
    if host == "pc" then showPc() else showMac() end
  end

  local function applyIfChanged()
    detector.check(function(host)
      if host ~= lastHost then applyHost(host) end
    end)
  end

  local function applyAlways()
    detector.check(applyHost)
  end

  local function selectInput(input)
    runMonitorInput({ "set", input }, function(exitCode, _, stderr)
      appendLog(string.format("input %s exit=%d %s", input, exitCode, stderr))
      if exitCode ~= 0 then hs.alert.show("모니터 입력 전환 실패") end
      applyIfChanged()
    end)
  end

  local function toggleInput()
    detector.check(function(host)
      if host == "unknown" then return hs.alert.show("모니터가 지금 입력을 알려 주지 않음") end
      selectInput(host == "mac" and config.inputs.pc or config.inputs.mac)
    end)
  end

  local function handleMenuClick(modifiers)
    if modifiers.alt then hs.openConsole() else toggleInput() end
  end

  local screenTimer = hs.timer.delayed.new(SCREEN_SETTLE_SECONDS, applyAlways)
  updateMenu(lastHost)

  -- 지역 변수로 두면 GC 가 watcher 를 거둬 가므로 모듈에 붙잡아 둔다
  M.running = {
    menu = menu:setClickCallback(handleMenuClick),
    hotkey = config.hotkey and hs.hotkey.bind(config.hotkey[1], config.hotkey[2], toggleInput),
    detector = detector.start(applyIfChanged),
    screenWatcher = hs.screen.watcher.new(function() screenTimer:start() end):start(),
    wakeWatcher = hs.caffeinate.watcher.new(function(event)
      if event == hs.caffeinate.watcher.systemDidWake then screenTimer:start() end
    end):start(),
  }

  -- 다시 시작하면 lastExternal 을 잃어 미러를 풀 수 없으므로 끝나기 전에 푼다
  local previousShutdown = hs.shutdownCallback
  hs.shutdownCallback = function()
    if previousShutdown then previousShutdown() end
    if lastHost == "pc" then showMac() end
  end

  appendLog("start detect=" .. config.detect.type)
  applyAlways()
end

return M
