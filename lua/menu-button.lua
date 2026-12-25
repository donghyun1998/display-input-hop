local APPEARANCE_BY_HOST = {
  mac = { title = "💻", tooltip = "지금 맥. 클릭하면 PC 로 전환 (⌥클릭: Hammerspoon 콘솔)" },
  pc = { title = "🖥", tooltip = "지금 PC. 클릭하면 맥으로 전환 (⌥클릭: Hammerspoon 콘솔)" },
}

local function createMenuButton()
  local menubarItem = hs.menubar.new(true, "displayInputHop") -- 이름을 줘야 macOS 가 버튼 위치를 기억한다

  local function showHost(host)
    local appearance = APPEARANCE_BY_HOST[host]
    menubarItem:setTitle(appearance.title)
    menubarItem:setTooltip(appearance.tooltip)
  end

  local function setClickHandler(onClick)
    menubarItem:setClickCallback(function(modifiers)
      if modifiers.alt then
        hs.openConsole()
      else
        onClick()
      end
    end)
  end

  showHost("mac")
  return { showHost = showHost, setClickHandler = setClickHandler }
end

return createMenuButton
