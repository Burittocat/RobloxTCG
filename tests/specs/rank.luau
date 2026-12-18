--[[
	PvP 랭크 — 보이는 랭크 점수 · 숨은 MMR · 티어.

	여기서 막고 싶은 것 넷.

	  1. **부계정 농사.** 계정 둘로 붙어 한쪽이 바로 항복하면 점수가 무한히 오른다
	  2. **나가서 손해 피하기.** 질 것 같을 때 나가면 점수가 안 깎이는 것
	  3. **점수가 새는 것.** 0 아래로 내려가거나, 이긴 쪽 · 진 쪽 MMR 변화가 어긋나는 것
	  4. **옛 저장값이 깨지는 것.** 랭크 칸이 없는 진행도도 그대로 읽혀야 한다
]]

return function(t, ctx)
	local Rank, Campaign = ctx.Rank, ctx.Campaign

	local LONG = Campaign.PvpReward.minTurns + 10
	local SHORT = Campaign.PvpReward.minTurns - 1

	local function fresh()
		return Campaign.newProgress()
	end

	--==================================================================
	t:describe("처음 상태", function()
		t:it("랭크 칸이 없는 진행도는 0점 · 처음 MMR 이다", function()
			t:eq(Rank.pointsOf(fresh()), 0)
			t:eq(Rank.mmrOf(fresh()), Rank.Mmr.initial)
			t:allowed(Campaign.validateProgress(fresh()))
		end)

		t:it("0점은 가장 낮은 티어다", function()
			t:eq(Rank.tierOf(0).id, Rank.Tiers[1].id)
		end)
	end)

	--==================================================================
	t:describe("티어", function()
		t:it("경계 점수에서 정확히 오른다", function()
			for index, tier in Rank.Tiers do
				t:eq(Rank.tierOf(tier.points).id, tier.id, ("%d점"):format(tier.points))
				if index > 1 then
					t:eq(Rank.tierOf(tier.points - 1).id, Rank.Tiers[index - 1].id, ("%d점"):format(tier.points - 1))
				end
			end
		end)

		t:it("티어 기준이 오름차순이고 첫 티어는 0점부터다", function()
			t:eq(Rank.Tiers[1].points, 0)
			for index = 2, #Rank.Tiers do
				t:truthy(Rank.Tiers[index].points > Rank.Tiers[index - 1].points, Rank.Tiers[index].id)
			end
		end)

		t:it("다음 티어를 알려주고, 맨 위에는 없다", function()
			local _, nextTier = Rank.tierOf(0)
			t:eq(nextTier.id, Rank.Tiers[2].id)
			local _, none = Rank.tierOf(Rank.Tiers[#Rank.Tiers].points + 5000)
			t:eq(none, nil)
		end)

		t:it("라벨은 티어 이름과 점수다", function()
			t:eq(Rank.label(245), ("%s 245점"):format(Rank.tierOf(245).name))
		end)
	end)

	--==================================================================
	t:describe("MMR", function()
		t:it("비슷한 상대면 k 의 절반쯤 오간다", function()
			t:eq(Rank.mmrDelta(1000, 1000), Rank.Mmr.k / 2)
		end)

		t:it("강한 상대를 이기면 더 많이, 약한 상대를 이기면 더 적게 오른다", function()
			t:truthy(Rank.mmrDelta(1000, 1400) > Rank.mmrDelta(1000, 1000))
			t:truthy(Rank.mmrDelta(1400, 1000) < Rank.mmrDelta(1000, 1000))
		end)

		t:it("아무리 약한 상대를 이겨도 최소 1 은 오른다", function()
			t:eq(Rank.mmrDelta(3000, 100), 1)
		end)

		--[[
			두 사람이 각자 자기 진행도에 적는다. 같은 시작 MMR 로 계산하면 한쪽이 얻은 만큼
			다른 쪽이 잃어야 한다 — 어긋나면 판마다 MMR 총량이 늘거나 준다.
		]]
		t:it("이긴 쪽이 얻은 만큼 진 쪽이 잃는다", function()
			local winner, ws = Rank.applyResult(fresh(), true, 1100, 950, LONG)
			local loser, ls = Rank.applyResult(fresh(), false, 950, 1100, LONG)
			t:truthy(winner and loser)
			t:eq(ws.mmr, -ls.mmr)
		end)

		t:it("바닥 아래로 내려가지 않는다", function()
			local low = fresh()
			low.mmr = Rank.Mmr.floor
			local updated = Rank.applyResult(low, false, Rank.Mmr.floor, 2000, LONG)
			t:eq(updated.mmr, Rank.Mmr.floor)
		end)
	end)

	--==================================================================
	t:describe("랭크 점수", function()
		t:it("이기면 오르고 지면 덜 내린다", function()
			t:truthy(Rank.Points.win > Rank.Points.loss, "반반 이기는 사람도 천천히 올라야 합니다")

			local start = fresh()
			start.rankPoints = 100
			local won = Rank.applyResult(start, true, 1000, 1000, LONG)
			local lost = Rank.applyResult(start, false, 1000, 1000, LONG)
			t:eq(won.rankPoints, 100 + Rank.Points.win)
			t:eq(lost.rankPoints, 100 - Rank.Points.loss)
		end)

		t:it("0 아래로 내려가지 않는다", function()
			local updated, summary = Rank.applyResult(fresh(), false, 1000, 1000, LONG)
			t:eq(updated.rankPoints, 0)
			t:eq(summary.points, 0)
		end)

		t:it("티어 경계를 넘으면 승급으로 알린다", function()
			local start = fresh()
			start.rankPoints = Rank.Tiers[2].points - 1
			local _, summary = Rank.applyResult(start, true, 1000, 1000, LONG)
			t:truthy(summary.promoted)
			t:truthy(Rank.describe(summary):find("승급", 1, true), Rank.describe(summary))
		end)

		t:it("경계 아래로 내려가면 강등으로 알린다", function()
			local start = fresh()
			start.rankPoints = Rank.Tiers[2].points
			local _, summary = Rank.applyResult(start, false, 1000, 1000, LONG)
			t:truthy(summary.demoted)
			t:truthy(Rank.describe(summary):find("강등", 1, true), Rank.describe(summary))
		end)

		t:it("알림에 MMR 을 말하지 않는다", function()
			local _, summary = Rank.applyResult(fresh(), true, 1000, 1000, LONG)
			local text = Rank.describe(summary)
			t:falsy(text:find("MMR", 1, true), text)
			t:falsy(text:find(tostring(Rank.Mmr.initial + summary.mmr), 1, true), "숨은 점수가 새고 있습니다: " .. text)
		end)
	end)

	--==================================================================
	t:describe("짧은 판", function()
		t:it("짧은 판을 이긴 쪽은 아무것도 적지 않는다 — 부계정 농사", function()
			local updated, summary = Rank.applyResult(fresh(), true, 1000, 1000, SHORT)
			t:eq(updated, nil, "적을 것이 없어야 합니다")
			t:eq(summary.points, 0)
			t:truthy(summary.short)
			t:truthy(Rank.describe(summary):find("턴", 1, true), Rank.describe(summary))
		end)

		t:it("짧은 판을 진 쪽은 그대로 내린다 — 나가서 손해 피하기", function()
			local start = fresh()
			start.rankPoints = 100
			local updated = Rank.applyResult(start, false, 1000, 1000, SHORT)
			t:eq(updated.rankPoints, 100 - Rank.Points.loss)
			t:eq(updated.mmr, Rank.Mmr.initial - Rank.mmrDelta(1000, 1000))
			t:eq(updated.rankedLosses, 1, "나가도 패배로 셉니다")
		end)
	end)

	--==================================================================
	t:describe("전적과 저장값", function()
		t:it("승 · 패를 센다", function()
			local progress = fresh()
			progress = Rank.applyResult(progress, true, 1000, 1000, LONG)
			progress = Rank.applyResult(progress, true, 1000, 1000, LONG)
			progress = Rank.applyResult(progress, false, 1000, 1000, LONG)
			t:eq(progress.rankedWins, 2)
			t:eq(progress.rankedLosses, 1)
		end)

		t:it("다른 칸(캠페인 · 골드 · PvP 보상)을 지우지 않는다", function()
			local progress = { cleared = 3, gold = 250, pvpDay = 20404, pvpWins = 2 }
			local updated = Rank.applyResult(progress, true, 1000, 1000, LONG)
			t:eq(updated.cleared, 3)
			t:eq(updated.gold, 250)
			t:eq(updated.pvpWins, 2)
			t:allowed(Campaign.validateProgress(updated))
		end)

		t:it("원래 진행도를 고치지 않는다", function()
			local progress = fresh()
			Rank.applyResult(progress, true, 1000, 1000, LONG)
			t:eq(progress.rankPoints, nil)
		end)

		t:it("랭크 칸 모양이 틀리면 진행도 검사가 거부한다", function()
			for _, field in { "rankPoints", "mmr", "rankedWins", "rankedLosses", "season", "seasonPeak" } do
				-- 결과를 지역 변수로 받는다. f(g(), x) 는 g 의 첫 값만 넘겨 사유를 잃는다(CLAUDE.md 함정)
				for _, value in { -1, 1.5 } do
					local bad = fresh()
					bad[field] = value
					local ok, reason = Campaign.validateProgress(bad)
					t:denied(ok, reason, field)
				end
			end
		end)
	end)

	--==================================================================
	-- 시즌 (Rank 머리말 "시즌", Season.luau)
	--
	-- 막고 싶은 것: 보상을 두 번 받는 것 · 쉬는 동안 보상이 쌓이는 것 · 시즌이 생긴 날 예고 없이
	-- 점수를 뺏는 것 · MMR 까지 리셋되어 시즌 첫 주에 고수와 초보가 붙는 것
	--==================================================================
	local Season = Rank.Season
	local DEC_2026 = 2026 * 12 + 11
	local JAN_2027 = DEC_2026 + 1

	local function tierById(id)
		for _, tier in Rank.Tiers do
			if tier.id == id then
				return tier
			end
		end
		error(id)
	end

	-- 지난 시즌(DEC_2026)에 랭크전을 한 진행도
	local function lastSeason(points, peak)
		local progress = fresh()
		progress.rankPoints = points
		progress.seasonPeak = peak or points
		progress.mmr = 1234
		progress.rankedWins = 10
		progress.rankedLosses = 5
		progress.season = DEC_2026
		progress.gold = 300
		return progress
	end

	t:describe("시즌 — 달력", function()
		t:it("UTC 달력의 한 달이 한 시즌이다", function()
			-- 2026-12-18 12:00 UTC = 1797595200
			t:eq(Season.idOf(1797508800), DEC_2026)
			t:eq(Season.name(DEC_2026), "2026년 12월 시즌")
		end)

		t:it("달이 바뀌는 순간 정확히 넘어간다 (UTC)", function()
			local newYear = 1798761600 -- 2027-01-01 00:00:00 UTC
			t:eq(Season.idOf(newYear - 1), DEC_2026)
			t:eq(Season.idOf(newYear), JAN_2027)
			t:eq(Season.name(JAN_2027), "2027년 1월 시즌")
		end)

		t:it("윤년 2월 29일도 2월이다", function()
			local leap = 1709164800 -- 2024-02-29 00:00:00 UTC
			local year, month = Season.yearMonth(leap)
			t:eq(year, 2024)
			t:eq(month, 2)
			t:eq(select(2, Season.yearMonth(leap + 86400)), 3)
		end)

		t:it("순위표 이름이 시즌마다 다르다", function()
			t:truthy(Season.boardName(DEC_2026) ~= Season.boardName(JAN_2027))
		end)
	end)

	t:describe("시즌 — 넘기기", function()
		t:it("이미 이번 시즌이면 아무것도 안 한다", function()
			local updated, summary = Rank.rollSeason(lastSeason(620), DEC_2026)
			t:eq(updated, nil)
			t:eq(summary, nil)
		end)

		t:it("랭크전을 안 해 본 사람은 저장값을 만들지 않는다", function()
			t:eq(Rank.rollSeason(fresh(), JAN_2027), nil)
		end)

		t:it("시즌 전 저장값은 이번 시즌으로 찍기만 한다 — 예고 없이 깎지 않는다", function()
			local old = fresh()
			old.rankPoints = 620
			old.mmr = 1100
			local updated, summary = Rank.rollSeason(old, JAN_2027)
			t:eq(summary, nil, "보상도 리셋도 없습니다")
			t:eq(updated.season, JAN_2027)
			t:eq(updated.rankPoints, 620)
			t:eq(updated.seasonPeak, 620)
			t:allowed(Campaign.validateProgress(updated))
		end)

		t:it("지금 티어의 한 단계 아래 기준점으로 내린다", function()
			local cases = {
				{ 0, 0 },
				{ 150, 0 }, -- 브론즈 → 브론즈 0
				{ 245, 0 }, -- 실버 → 브론즈
				{ 620, tierById("Silver").points }, -- 골드 → 실버
				{ 2300, tierById("Diamond").points }, -- 마스터 → 다이아몬드
			}
			for _, case in cases do
				local updated = Rank.rollSeason(lastSeason(case[1]), JAN_2027)
				t:eq(updated.rankPoints, case[2], ("%d점"):format(case[1]))
				t:eq(updated.seasonPeak, case[2], "새 시즌 최고점은 시작 점수부터")
				t:eq(updated.season, JAN_2027)
			end
		end)

		t:it("보상은 끝날 때가 아니라 시즌 최고 티어로 준다", function()
			-- 골드(500+)를 찍고 실버로 내려온 채 시즌이 끝났다
			local updated, summary = Rank.rollSeason(lastSeason(450, 560), JAN_2027)
			t:eq(summary.peakTier.id, "Gold")
			t:eq(summary.gold, tierById("Gold").seasonGold)
			t:eq(updated.gold, 300 + tierById("Gold").seasonGold, "번 골드 합에 더한다")
			t:eq(updated.rankPoints, 0, "리셋은 끝날 때 점수(실버)로 — 브론즈 0")
		end)

		t:it("브론즈는 보상이 없다 — 한 판 지고 받는 보상이 되면 안 된다", function()
			t:eq(tierById("Bronze").seasonGold, 0)
			local updated, summary = Rank.rollSeason(lastSeason(30), JAN_2027)
			t:eq(summary.gold, 0)
			t:eq(updated.gold, 300)
		end)

		t:it("티어가 높을수록 보상이 크다", function()
			for index = 2, #Rank.Tiers do
				t:truthy(Rank.Tiers[index].seasonGold > Rank.Tiers[index - 1].seasonGold, Rank.Tiers[index].id)
			end
		end)

		t:it("MMR 과 통산 전적은 그대로 둔다", function()
			local updated = Rank.rollSeason(lastSeason(2300), JAN_2027)
			t:eq(updated.mmr, 1234)
			t:eq(updated.rankedWins, 10)
			t:eq(updated.rankedLosses, 5)
		end)

		t:it("한 번 넘긴 값을 다시 넘기지 않는다 — 보상은 한 번", function()
			local once = Rank.rollSeason(lastSeason(2300), JAN_2027)
			t:eq(Rank.rollSeason(once, JAN_2027), nil)
		end)

		t:it("여러 시즌을 쉬고 와도 한 번만 정산한다", function()
			local updated, summary = Rank.rollSeason(lastSeason(2300), JAN_2027 + 5)
			t:eq(summary.gold, tierById("Master").seasonGold)
			t:eq(updated.rankPoints, tierById("Diamond").points)
			t:eq(updated.season, JAN_2027 + 5)
		end)

		t:it("시계가 어긋나 이미 다음 시즌인 값은 건드리지 않는다", function()
			local ahead = lastSeason(620)
			ahead.season = JAN_2027
			t:eq(Rank.rollSeason(ahead, DEC_2026), nil)
		end)

		t:it("원래 진행도를 고치지 않고, 다른 칸을 지우지 않는다", function()
			local progress = lastSeason(620)
			progress.cleared = 3
			progress.pvpWins = 2
			local updated = Rank.rollSeason(progress, JAN_2027)
			t:eq(progress.rankPoints, 620)
			t:eq(progress.season, DEC_2026)
			t:eq(updated.cleared, 3)
			t:eq(updated.pvpWins, 2)
			t:allowed(Campaign.validateProgress(updated))
		end)

		t:it("정산 알림은 지난 시즌 이름 · 최고 티어 · 보상 · 시작 점수를 말한다", function()
			local _, summary = Rank.rollSeason(lastSeason(620), JAN_2027)
			local text = Rank.describeSeason(summary)
			t:truthy(text:find("2026년 12월 시즌", 1, true), text)
			t:truthy(text:find("골드", 1, true), text)
			t:truthy(text:find(tostring(tierById("Gold").seasonGold), 1, true), text)
			t:truthy(text:find(Rank.label(tierById("Silver").points), 1, true), text)
		end)
	end)

	t:describe("시즌 — 판 결과와 함께", function()
		t:it("시즌 최고 점수를 따라 올린다 · 져도 내리지 않는다", function()
			local progress = lastSeason(480, 480)
			progress = Rank.applyResult(progress, true, 1000, 1000, LONG, DEC_2026) -- 500
			progress = Rank.applyResult(progress, false, 1000, 1000, LONG, DEC_2026) -- 490
			t:eq(progress.rankPoints, 480 + Rank.Points.win - Rank.Points.loss)
			t:eq(progress.seasonPeak, 480 + Rank.Points.win)
		end)

		t:it("시즌 첫 판이면 먼저 정산하고 그 위에 적는다", function()
			local updated, summary = Rank.applyResult(lastSeason(620), true, 1000, 1000, LONG, JAN_2027)
			t:truthy(summary.season, "정산 요약이 붙어야 합니다")
			t:eq(summary.before, tierById("Silver").points, "지난 시즌 점수가 아니라 리셋된 점수에서 계산")
			t:eq(updated.rankPoints, tierById("Silver").points + Rank.Points.win)
			t:eq(updated.gold, 300 + tierById("Gold").seasonGold)
			t:eq(updated.season, JAN_2027)
			local text = Rank.describe(summary)
			t:truthy(text:find("시즌 종료", 1, true), text)
			t:truthy(text:find("랭크 점수", 1, true), text)
		end)

		t:it("짧은 판을 이겨도 정산은 적는다", function()
			local updated, summary = Rank.applyResult(lastSeason(620), true, 1000, 1000, SHORT, JAN_2027)
			t:truthy(updated, "정산한 진행도는 저장돼야 합니다")
			t:eq(updated.rankPoints, tierById("Silver").points)
			t:eq(updated.rankedWins, 10, "짧은 판 승리는 여전히 안 센다")
			t:truthy(summary.season)
		end)

		t:it("첫 랭크전에서 시즌이 찍힌다", function()
			local updated = Rank.applyResult(fresh(), true, 1000, 1000, LONG, JAN_2027)
			t:eq(updated.season, JAN_2027)
			t:eq(updated.seasonPeak, Rank.Points.win)
		end)

		t:it("시즌을 안 주면 예전처럼 시즌 칸을 찍지 않는다", function()
			local updated = Rank.applyResult(fresh(), true, 1000, 1000, LONG)
			t:eq(updated.season, nil)
		end)
	end)
end
