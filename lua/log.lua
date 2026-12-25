local LOG_PATH = hs.configdir .. "/display-input-hop.log"

local function formatTimestamp(epochSeconds)
  local seconds = math.floor(epochSeconds)
  local milliseconds = math.floor((epochSeconds - seconds) * 1000)
  return string.format("%s.%03d", os.date("%Y-%m-%d %H:%M:%S", seconds), milliseconds)
end

local function append(message)
  local file = io.open(LOG_PATH, "a")
  if not file then return end -- 기록을 못 남겨도 화면 전환은 계속해야 한다
  file:write(formatTimestamp(hs.timer.secondsSinceEpoch()), " ", message, "\n")
  file:close()
end

-- README 가 이 줄에서 vendorID:productID 를 찾으라고 안내한다
local function appendUsbEvent(event)
  append(string.format("usb %s %s (%s:%s)", event.eventType, event.productName, event.vendorID, event.productID))
end

return { append = append, appendUsbEvent = appendUsbEvent }
