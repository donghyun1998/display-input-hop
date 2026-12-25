-- 모니터의 USB 허브가 맥에 붙어 있으면 맥, 빠졌으면 PC 로 본다

local log = require("display-input-hop.log")

local HUB_SETTLE_SECONDS = 0.2 -- 허브와 거기 물린 기기 이벤트가 한꺼번에 오므로 묶어서 한 번만 판정한다

local function createUsbDetector(hub)
  local function isHub(device)
    return device.vendorID == hub.vendorID and device.productID == hub.productID
  end

  local function detectHost(onDetected)
    local isHubAttached = hs.fnutils.some(hs.usb.attachedDevices() or {}, isHub)
    onDetected(isHubAttached and "mac" or "pc")
  end

  local function watch(onMaybeChanged)
    local settleTimer = hs.timer.delayed.new(HUB_SETTLE_SECONDS, onMaybeChanged)
    local usbWatcher = hs.usb.watcher.new(function(event)
      log.appendUsbEvent(event)
      settleTimer:start()
    end):start()
    return { settleTimer, usbWatcher }
  end

  return { detectHost = detectHost, watch = watch }
end

return createUsbDetector
