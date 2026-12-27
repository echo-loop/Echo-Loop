-- 展开或合上 iPhone Duo 模拟器：osascript duo_posture.applescript Open|Closed
-- 命令行工具没有这个能力，只能点 Device Hub 窗口底部的按钮；需要给终端授予「辅助功能」权限。
on run argv
	set posture to item 1 of argv
	tell application "System Events" to tell process "DeviceHub"
		-- 窗口可能停在别的模拟器上，先在侧栏选中 Duo。
		if not (exists (first window whose name contains "iPhone Duo")) then
			my selectDuo(window 1)
			delay 5
		end if
		repeat with w in windows
			if name of w contains "iPhone Duo" then
				-- 逐层遍历要二十多秒，先按当前版本的层级直接取，取不到再遍历。
				set target to missing value
				try
					set pane to last UI element of UI element 1 of UI element 1 of UI element 1 of UI element 1 of w
					set target to first button of pane whose help is posture
				end try
				if target is missing value then set target to my findButton(w, posture)
				if target is not missing value then
					perform action "AXPress" of target
					return "ok"
				end if
			end if
		end repeat
	end tell
	error "Device Hub 里没有找到 iPhone Duo 的 " & posture & " 按钮"
end run

on selectDuo(e)
	tell application "System Events"
		try
			if role of e is "AXRow" then
				repeat with t in static texts of UI element 1 of e
					if value of t contains "Shot iPhone Duo" then
						set selected of e to true
						return true
					end if
				end repeat
				return false
			end if
		end try
		try
			repeat with c in UI elements of e
				if my selectDuo(c) then return true
			end repeat
		end try
	end tell
	return false
end selectDuo

on findButton(e, posture)
	tell application "System Events"
		try
			if role of e is "AXButton" and help of e is posture then return e
		end try
		try
			repeat with c in UI elements of e
				set found to my findButton(c, posture)
				if found is not missing value then return found
			end repeat
		end try
	end tell
	return missing value
end findButton
