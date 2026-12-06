-- CraftForge Engine/JourneyPlanner.lua
-- Builds human-clear multi-leg travel guidance when the target is outside the player's current zone.

local _, ns = ...

local JourneyPlanner = {}
ns.JourneyPlanner = JourneyPlanner

-- Returns nil if already in targetMapID; otherwise returns:
-- {
--   needed = true,
--   summary = "当前在暴风城 -> 向南步行穿过艾尔文森林进入西部荒野",
--   legs = { { text, kind, waypoint? }, ... },
--   activeWaypoint = { mapID, x, y, title, subtitle }
-- }
function JourneyPlanner.Plan(fromMapID, targetMapID, targetX, targetY, targetLabel, faction)
	if not (targetMapID and fromMapID) or fromMapID == targetMapID then
		return nil
	end

	local Zones = ns.Zones
	faction = faction or (ns.Compat and ns.Compat.GetPlayerFaction and ns.Compat.GetPlayerFaction()) or "Alliance"
	local fromName = Zones.GetName(fromMapID) or "当前区域"
	local toName = Zones.GetName(targetMapID) or "目标区域"
	local fCont = Zones.GetContinent(fromMapID)
	local tCont = Zones.GetContinent(targetMapID)
	local hops = Zones.HopDistance(fromMapID, targetMapID)

	local destWP = (targetX and targetY) and {
		mapID = targetMapID,
		x = targetX,
		y = targetY,
		title = targetLabel or ("前往 " .. toName),
		subtitle = string.format("%s (%.1f, %.1f)", toName, targetX, targetY),
	} or nil

	-- Case 1: Adjacent or 2-hop overland on same continent (walk/mount directly!)
	if fCont ~= nil and fCont == tCont and hops and hops <= 2 then
		local legText
		if hops == 1 then
			legText = string.format("当前在%s，直接步行/骑马进入相邻的【%s】", fromName, toName)
		else
			legText = string.format("当前在%s，顺大路步行/骑马前往【%s】（仅隔 1 个区域）", fromName, toName)
		end
		return {
			needed = true,
			mode = "overland",
			summary = legText,
			legs = {
				{ text = legText, kind = "walk" },
				{ text = string.format("抵达【%s】后自动切换至目标点位", toName), kind = "arrive" },
			},
			activeWaypoint = destWP,
		}
	end

	-- Case 2: Same continent but 3+ hops away -> recommend Flight Master if in a capital city
	if fCont ~= nil and fCont == tCont then
		local fm = Zones.CityFlightMasters[fromMapID]
		local fpName = Zones.FlightPointNames[faction] and Zones.FlightPointNames[faction][targetMapID]
		local legs = {}
		local activeWP = destWP

		if fm and fm.faction == faction then
			activeWP = {
				mapID = fromMapID,
				x = fm.x,
				y = fm.y,
				title = "前往" .. fm.npc,
				subtitle = fpName and ("乘鸟点飞往：" .. fpName .. "（" .. toName .. "）") or ("飞往" .. toName .. "附近营地"),
				kind = "flight",
			}
			legs[#legs + 1] = {
				text = string.format("前往%s (%.1f, %.1f)", fm.npc, fm.x, fm.y),
				kind = "flight",
			}
			if fpName then
				legs[#legs + 1] = {
					text = string.format("选择飞行点：【%s】（%s）", fpName, toName),
					kind = "fly",
				}
			else
				legs[#legs + 1] = {
					text = string.format("飞往【%s】附近鸟点后步行进入", toName),
					kind = "fly",
				}
			end
		else
			legs[#legs + 1] = {
				text = fpName
					and string.format("找附近飞行管理员飞往【%s】（%s）", fpName, toName)
					or string.format("沿同大陆主路或鸟点前往【%s】", toName),
				kind = "fly",
			}
		end

		legs[#legs + 1] = {
			text = string.format("进入【%s】后自动开始引导", toName),
			kind = "arrive",
		}

		return {
			needed = true,
			mode = "flight",
			summary = legs[1].text,
			legs = legs,
			activeWaypoint = activeWP,
		}
	end

	-- Case 3: Cross-continent (Eastern Kingdoms <-> Kalimdor / Zephras Isle)
	local transitHint
	if tCont == 1 and fCont == 0 then
		if faction == "Alliance" then
			transitHint = "从暴风城港口乘船至黑海岸奥伯丁，或从湿地米奈希尔港乘船至塞拉摩"
		else
			transitHint = "从幽暗城外/格罗姆高乘坐飞艇前往奥格瑞玛"
		end
	elseif tCont == 0 and fCont == 1 then
		if faction == "Alliance" then
			transitHint = "从黑海岸奥伯丁或尘泥沼泽塞拉摩乘船返回东部王国"
		else
			transitHint = "从奥格瑞玛门外乘坐飞艇前往幽暗城或荆棘谷格罗姆高"
		end
	else
		transitHint = string.format("通过炉石、传送门或船只前往【%s】", toName)
	end

	return {
		needed = true,
		mode = "cross_continent",
		summary = string.format("跨大陆行程：%s", transitHint),
		legs = {
			{ text = transitHint, kind = "transit" },
			{ text = string.format("抵达【%s】后自动切换至目标指引", toName), kind = "arrive" },
		},
		activeWaypoint = destWP,
	}
end
