-- 외장 모니터가 PC 로 넘어가면 맥이 내장 화면만 쓰게 하고, 맥으로 돌아오면 되돌린다.
-- 입력을 바꿔도 macOS 는 모니터가 계속 연결된 것으로 보기 때문에 직접 감지해야 한다.
-- 설정 방법은 README.md 에 있다.
--
-- host 는 모니터가 지금 보여 주는 쪽이다: "mac" | "pc" | "unknown"

local log = require("display-input-hop.log")
local parseConfig = require("display-input-hop.config")
local createDisplays = require("display-input-hop.displays")
local createInputDetector = require("display-input-hop.input-detector")
local createMenuButton = require("display-input-hop.menu-button")
local createUsbDetector = require("display-input-hop.usb-detector")
local monitorInput = require("display-input-hop.monitor-input")

-- 화면 변경·잠자기 복귀 직후에는 USB 가 늦게 붙어 잘못 판정할 수 있어 넉넉히 기다린다
local DISPLAY_SETTLE_SECONDS = 1.5

-- Lua 가 쓰지 않는 watcher 를 거둬 가면 감지가 멈추므로 모듈이 살아 있는 동안 붙잡아 둔다
local retained = {}

local function createHostDetector(config)
  if config.detect.type == "usb" then return createUsbDetector(config.detect) end
  return createInputDetector(config.inputs.mac)
end

local function watchDisplayChanges(onSettled)
  local settleTimer = hs.timer.delayed.new(DISPLAY_SETTLE_SECONDS, onSettled)
  local screenWatcher = hs.screen.watcher.new(function() settleTimer:start() end):start()
  local wakeWatcher = hs.caffeinate.watcher.new(function(event)
    if event == hs.caffeinate.watcher.systemDidWake then settleTimer:start() end
  end):start()
  return { settleTimer, screenWatcher, wakeWatcher }
end

local function runBeforeShutdown(cleanUp)
  local previousCallback = hs.shutdownCallback
  hs.shutdownCallback = function()
    if previousCallback then previousCallback() end
    cleanUp()
  end
end

local function start(rawConfig)
  local config = parseConfig(rawConfig)
  local detector = createHostDetector(config)
  local displays = createDisplays(config.monitor, config.mirrorMode)
  local menuButton = createMenuButton()
  local currentHost = "unknown"

  local function applyHost(host)
    if host == "unknown" then return end
    currentHost = host
    menuButton.showHost(host)
    if host == "pc" then
      displays.useBuiltinOnly()
    else
      displays.restore()
    end
  end

  local function syncHost()
    detector.detectHost(applyHost)
  end

  local function syncHostIfChanged()
    detector.detectHost(function(host)
      if host ~= currentHost then applyHost(host) end
    end)
  end

  local function toggleInput()
    detector.detectHost(function(host)
      if host == "unknown" then
        hs.alert.show("모니터가 지금 입력을 알려 주지 않습니다")
        return
      end
      local nextInput = host == "mac" and config.inputs.pc or config.inputs.mac
      monitorInput.change(nextInput, syncHostIfChanged)
    end)
  end

  menuButton.setClickHandler(toggleInput)
  retained = {
    menuButton = menuButton,
    hotkey = config.hotkey and hs.hotkey.bind(config.hotkey.modifiers, config.hotkey.key, toggleInput),
    hostWatchers = detector.watch(syncHostIfChanged),
    displayWatchers = watchDisplayChanges(syncHost),
  }
  -- 꺼진 동안에는 아무도 미러를 풀어 주지 않는다
  runBeforeShutdown(displays.restore)

  log.append("start detect=" .. config.detect.type)
  syncHost()
end

-- 허브의 vendorID:productID 를 찾을 때 쓴다. 화면은 바꾸지 않고 기록만 한다
local function watchUsb()
  retained = { usbWatcher = hs.usb.watcher.new(log.appendUsbEvent):start() }
  log.append("watching usb")
end

return { start = start, watchUsb = watchUsb }
