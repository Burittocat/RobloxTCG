--[[
	PvP 랭크 — 보이는 랭크 점수와 숨은 MMR.

	Roblox API 를 쓰지 않는 순수 Luau 다(Campaign · Collection 과 같은 이유). 판정은 서버가
	하지만 계산 자체에는 DataStore 도 Player 도 필요 없어서 Studio 없이 테스트로 못 박는다
	(tests/specs/rank.luau).

	--------------------------------------------------------------------------
	점수가 둘인 이유

	  랭크 점수 (rankPoints)  **보인다.** 이기면 오르고 지면 조금 내린다. 티어(브론즈 · 실버 …)가
	                          이 점수로 정해진다. 꾸준히 하면 오르는 "진도" 다
	  MMR (mmr)               **안 보인다.** 실력 추정치(Elo). 매칭에만 쓴다 — 비슷한 MMR 끼리
	                          먼저 붙인다(Matchmaking.plan)

	하나로 합치면 둘 중 하나가 망가진다. 랭크를 Elo 로만 두면 실력이 멈춘 사람은 영원히 같은
	숫자를 보고, 매칭을 랭크 점수로 하면 "많이 한 사람" 이 "잘하는 사람" 과 붙는다.
	(2026-11-12 사용자 방향: "승리로 얻는 점수로 랭크, MMR 기반 매칭")

	--------------------------------------------------------------------------
	짧은 판 (★ docs/open-questions.md)

	Campaign.PvpReward.minTurns(4) 턴이 안 돼 끝난 판 — 사실상 항복이나 이탈이다.

	  이긴 쪽  아무것도 적지 않는다(점수 · MMR · 승 수)  → 부계정으로 바로 져 주는 농사를 막는다
	  진 쪽    **그대로 내린다**        → "질 것 같으면 나가기" 로 손해를 피하는 길을 막는다

	골드 보상의 짧은 판 규칙과 같은 기준을 쓴다. 기준이 둘이면 "골드는 받았는데 점수는
	안 오른" 판이 생겨서 설명이 길어진다.

	--------------------------------------------------------------------------
	저장 — 캠페인 진행도(`CampaignProgress_v1`)에 두 칸을 더한다

	    { cleared, gold, pvpDay, pvpWins, rankPoints = 245, mmr = 1032, rankedWins = 31, rankedLosses = 24 }

	rankedWins · rankedLosses 는 프로필 화면의 전적이다.

	없어도 된다. 옛 저장값은 "아직 랭크전을 안 한 사람"(점수 0, MMR 1000) 이다.
	PvP 골드 보상과 같은 저장값이라 같은 이유(대전 서버가 저장된 값 위에서 고친다)를 따른다.

	--------------------------------------------------------------------------
	시즌 (2026-12-18 — ★ docs/open-questions.md)

	한 시즌 = UTC 달력 한 달(Season.luau). 진행도에 두 칸이 더 붙는다.

	    season       랭크 점수가 어느 시즌 것인가 (Season.idOf)
	    seasonPeak   그 시즌에 찍은 가장 높은 랭크 점수

	시즌이 바뀐 뒤 처음 진행도를 만지면(로비 접속 · 랭크전 한 판) **한 번** 넘긴다(rollSeason):

	  1. 지난 시즌 **최고 점수의 티어**로 보상 골드를 준다(Tiers 의 seasonGold). 끝날 때가 아니라
	     최고점인 이유 — 끝날 때 점수로 주면 티어를 찍은 사람이 그 뒤로 랭크전을 안 하게 된다
	  2. 랭크 점수를 **지금 티어의 한 단계 아래 기준점**으로 내린다. 골드 620 → 실버 200,
	     마스터 2300 → 다이아몬드 1400, 브론즈 · 실버 → 0. 처음부터가 아니라서 위에 있던 사람은
	     다시 위로 가는 길이 짧다
	  3. **MMR 은 그대로 둔다.** 실력이 리셋되는 것은 아니다 — MMR 까지 내리면 시즌 첫 주에
	     고수가 초보와 붙는다
	  4. 전적(rankedWins · rankedLosses)도 그대로 둔다. 프로필의 전적은 통산이다

	시즌을 여럿 건너뛰고 돌아온 사람도 **한 번만** 넘긴다 — 쉬는 동안 보상이 쌓이면 안 되고,
	내림도 한 번이면 충분하다.

	랭크 칸이 하나도 없는 진행도(랭크전을 한 번도 안 한 사람)는 넘길 것이 없다 — 저장값을
	만들지 않는다. 첫 판에서 season 이 찍힌다.
]]

local Campaign = require(script.Parent.Campaign)
local Season = require(script.Season)

local Rank = {}

--==========================================================================
-- 수치 (★ 기획서 미확정 — docs/open-questions.md)
--==========================================================================

--[[
	win    이기면 오르는 랭크 점수
	loss   지면 내리는 랭크 점수. 이기는 것보다 작다 — 반반 이기는 사람도 천천히 오른다.
	       랭크가 "진도" 로 읽히려면 그래야 한다. 실력은 MMR 이 따로 잰다
	floor  랭크 점수는 이 아래로 안 내려간다
]]
Rank.Points = table.freeze({
	win = 20,
	loss = 10,
	floor = 0,
})

--[[
	티어. points 이상이면 그 티어다. 아래에서 위 순서.
	color 는 화면 글자 색(0~255) — Roblox 자료형을 안 쓰려고 숫자 셋이다.

	간격이 위로 갈수록 넓다. 승률 50% 면 한 판에 평균 +5 라, 브론즈→실버는 40판,
	다이아몬드→마스터는 120판쯤이다.

	seasonGold 는 시즌이 끝났을 때 **그 시즌 최고 티어**로 받는 골드(★ open-questions).
	브론즈는 0 — 랭크전 한 판만 하고 지기만 해도 받는 보상이 되면 안 된다. 실버 50 은
	PvP 하루 보상(100)의 절반, 마스터 300 은 팩 세 봉이다.
]]
Rank.Tiers = table.freeze({
	table.freeze({ id = "Bronze", name = "브론즈", points = 0, seasonGold = 0, color = { 205, 135, 80 } }),
	table.freeze({ id = "Silver", name = "실버", points = 200, seasonGold = 50, color = { 196, 206, 222 } }),
	table.freeze({ id = "Gold", name = "골드", points = 500, seasonGold = 100, color = { 247, 206, 112 } }),
	table.freeze({ id = "Platinum", name = "플래티넘", points = 900, seasonGold = 150, color = { 110, 214, 196 } }),
	table.freeze({ id = "Diamond", name = "다이아몬드", points = 1400, seasonGold = 200, color = { 126, 186, 250 } }),
	table.freeze({ id = "Master", name = "마스터", points = 2000, seasonGold = 300, color = { 214, 132, 250 } }),
})

Rank.Season = Season

--[[
	MMR (Elo).

	initial  처음 MMR
	k        한 판에 움직일 수 있는 최대치. 비슷한 상대면 그 절반쯤이 오간다
	floor    이 아래로는 안 내려간다 — 너무 낮아지면 다시 올라오는 데 수백 판이 든다
]]
Rank.Mmr = table.freeze({
	initial = 1000,
	k = 32,
	floor = 100,
})

--==========================================================================
-- 읽기
--==========================================================================

function Rank.pointsOf(progress)
	return (progress and tonumber(progress.rankPoints)) or 0
end

function Rank.mmrOf(progress)
	return (progress and tonumber(progress.mmr)) or Rank.Mmr.initial
end

-- 이번 시즌 최고 점수. 칸이 없으면(시즌 전 저장값) 지금 점수다.
function Rank.peakOf(progress)
	local points = Rank.pointsOf(progress)
	local peak = progress and tonumber(progress.seasonPeak)
	return math.max(points, peak or 0)
end

-- 랭크 칸이 하나라도 있나 — 랭크전을 해 본 사람인가.
function Rank.hasPlayed(progress)
	if not progress then
		return false
	end
	return progress.rankPoints ~= nil
		or progress.mmr ~= nil
		or progress.rankedWins ~= nil
		or progress.rankedLosses ~= nil
		or progress.season ~= nil
end

-- 이 점수의 티어. -> tier, 다음 티어(마스터면 nil), 티어 번호(1부터)
function Rank.tierOf(points)
	local current, nextTier, at = Rank.Tiers[1], nil, 1
	for index, tier in Rank.Tiers do
		if points >= tier.points then
			current = tier
			nextTier = Rank.Tiers[index + 1]
			at = index
		end
	end
	return current, nextTier, at
end

-- 시즌이 넘어갈 때 이 점수가 내려갈 곳 — 지금 티어의 한 단계 아래 기준점(머리말 "시즌").
function Rank.seasonResetPoints(points)
	local _, _, at = Rank.tierOf(points)
	return Rank.Tiers[math.max(1, at - 1)].points
end

-- "실버 245점" — 시작 화면 · 결과 알림이 같은 글자를 쓴다.
function Rank.label(points)
	return ("%s %d점"):format(Rank.tierOf(points).name, points)
end

--==========================================================================
-- MMR 계산
--==========================================================================

-- a 가 b 를 이길 확률(Elo).
function Rank.expected(a, b)
	return 1 / (1 + 10 ^ ((b - a) / 400))
end

--[[
	이긴 쪽 MMR 변화량. 진 쪽은 같은 만큼 내린다. 최소 1 — 아무리 약한 상대를 이겨도
	0 이 되면 "이겼는데 아무 일도 없는" 판이 생긴다.
]]
function Rank.mmrDelta(winnerMmr, loserMmr)
	local raw = Rank.Mmr.k * (1 - Rank.expected(winnerMmr, loserMmr))
	return math.max(1, math.floor(raw + 0.5))
end

--==========================================================================
-- 한 판 결과 적용
--==========================================================================

local function copy(progress)
	local out = {}
	for key, value in progress or {} do
		out[key] = value
	end
	return out
end

-- 짧은 판인가 (머리말 "짧은 판").
function Rank.isShort(turns)
	return (tonumber(turns) or 0) < Campaign.PvpReward.minTurns
end

--[[
	시즌을 넘긴다(머리말 "시즌"). -> 새 진행도 | nil, 요약 | nil

	    seasonId   지금 시즌 번호 (Season.idOf(os.time()))

	새 진행도가 nil 이면 적을 것이 없다 — 이미 이번 시즌이거나, 랭크전을 안 해 본 사람이다.
	요약은 **보상을 정산했을 때만** 나온다:

	    { from, to, peakTier, gold, before, after }
	      from/to   지난 · 이번 시즌 번호
	      peakTier  지난 시즌 최고 티어 (보상을 정한 티어)
	      gold      받은 골드 (진행도의 gold 에 이미 더했다)
	      before    넘기기 전 랭크 점수,  after  이번 시즌 시작 점수

	season 칸이 없는 옛 저장값(시즌이 생기기 전에 랭크전을 한 사람)은 **이번 시즌 것으로 찍기만**
	한다. 시즌이 생긴 날 모두가 한 번에 깎이면 아무 예고 없이 점수를 뺏는 것이 된다.

	시계가 어긋난 서버(달이 바뀌는 순간)가 이미 넘긴 값을 보면(season > seasonId) 손대지 않는다.
	원래 진행도는 고치지 않는다.
]]
function Rank.rollSeason(progress, seasonId)
	if type(seasonId) ~= "number" or not Rank.hasPlayed(progress) then
		return nil, nil
	end

	local stamped = tonumber(progress.season)
	if stamped ~= nil and stamped >= seasonId then
		return nil, nil
	end

	local updated = copy(progress)
	local points = Rank.pointsOf(progress)

	if stamped == nil then
		updated.season = seasonId
		updated.seasonPeak = Rank.peakOf(progress)
		return updated, nil
	end

	local peakTier = Rank.tierOf(Rank.peakOf(progress))
	local after = Rank.seasonResetPoints(points)

	updated.season = seasonId
	updated.rankPoints = after
	updated.seasonPeak = after
	updated.gold = (tonumber(updated.gold) or 0) + peakTier.seasonGold

	return updated,
		{
			from = stamped,
			to = seasonId,
			peakTier = peakTier,
			gold = peakTier.seasonGold,
			before = points,
			after = after,
		}
end

--[[
	시즌 정산 한 줄. "2026년 11월 시즌 종료 — 최고 골드 · 보상 100 골드 · 실버 200점에서 다시 시작"
]]
function Rank.describeSeason(rolled)
	local parts = {
		("%s 종료 — 최고 %s"):format(Season.name(rolled.from), rolled.peakTier.name),
	}
	if rolled.gold > 0 then
		table.insert(parts, ("보상 %d 골드"):format(rolled.gold))
	end
	if rolled.after ~= rolled.before then
		table.insert(parts, ("%s에서 다시 시작"):format(Rank.label(rolled.after)))
	end
	return table.concat(parts, " · ")
end

--[[
	한 판의 결과를 한 사람의 진행도에 적는다. -> 새 진행도, 요약

	    won           이 사람이 이겼나
	    opponentMmr   **판이 시작될 때** 상대 MMR. 끝난 뒤에 다시 읽지 않는 이유 —
	                  상대 쪽 쓰기가 먼저 끝나면 이미 바뀐 값으로 계산하게 되어,
	                  두 사람의 변화량이 서로 달라진다
	    myMmr         판이 시작될 때 내 MMR. 변화량 계산에만 쓰고, 적는 것은 저장된 값 위다

	요약 = { points = 랭크 점수 변화, mmr = MMR 변화, before = 전 점수, after = 후 점수,
	         promoted = 티어가 올랐나, demoted = 내렸나, short = 짧은 판이었나 }

	**짧은 판을 이긴 쪽은 새 진행도가 nil 이다** — 적을 것이 없다. 전적(승 수)도 안 센다.
	세면 부계정 농사로 프로필의 승 수를 부풀릴 수 있다. 요약은 그래도 돌려준다(알림용).

	원래 진행도는 고치지 않는다(Campaign.applyClear 와 같은 이유).

	    seasonId      (없어도 된다) 지금 시즌. 주면 **먼저 시즌을 넘기고**(rollSeason) 그 위에
	                  적는다. 대전 서버에서 시즌 첫 판을 한 사람도 지난 시즌 점수로 계산되지 않게.
	                  넘겼으면 요약의 season 에 rollSeason 의 요약이 붙는다. 짧은 판을 이겨도
	                  넘긴 것은 적어야 하므로 그때는 넘긴 진행도를 돌려준다
]]
function Rank.applyResult(progress, won, myMmr, opponentMmr, turns, seasonId)
	local rolled, seasonSummary = Rank.rollSeason(progress, seasonId)
	if rolled then
		progress = rolled
	end

	local updated = copy(progress)
	local short = Rank.isShort(turns)

	local beforePoints = Rank.pointsOf(progress)
	local beforeMmr = Rank.mmrOf(progress)

	if won and short then
		return rolled,
			{
				points = 0,
				mmr = 0,
				before = beforePoints,
				after = beforePoints,
				promoted = false,
				demoted = false,
				short = true,
				season = seasonSummary,
			}
	end

	local pointsChange, mmrChange = 0, 0
	local delta = Rank.mmrDelta(won and myMmr or opponentMmr, won and opponentMmr or myMmr)

	if won then
		pointsChange = Rank.Points.win
		mmrChange = delta
	else
		pointsChange = -Rank.Points.loss
		mmrChange = -delta
	end

	local afterPoints = math.max(Rank.Points.floor, beforePoints + pointsChange)
	local afterMmr = math.max(Rank.Mmr.floor, beforeMmr + mmrChange)

	updated.rankPoints = afterPoints
	updated.mmr = afterMmr
	updated.seasonPeak = math.max(Rank.peakOf(progress), afterPoints)
	if seasonId ~= nil and updated.season == nil then
		updated.season = seasonId -- 첫 랭크전. 넘길 것은 없고 찍기만 한다
	end

	-- 전적. 진 판은 짧아도 센다(나가도 패배다). 짧은 판의 승리는 위에서 이미 걸렀다.
	if won then
		updated.rankedWins = (progress and progress.rankedWins or 0) + 1
	else
		updated.rankedLosses = (progress and progress.rankedLosses or 0) + 1
	end

	local beforeTier = Rank.tierOf(beforePoints)
	local afterTier = Rank.tierOf(afterPoints)

	return updated,
		{
			points = afterPoints - beforePoints,
			mmr = afterMmr - beforeMmr,
			before = beforePoints,
			after = afterPoints,
			promoted = afterTier.points > beforeTier.points,
			demoted = afterTier.points < beforeTier.points,
			short = short,
			season = seasonSummary,
		}
end

--[[
	결과 알림 한 줄. 화면에는 **MMR 을 말하지 않는다** — 숨은 점수다.
]]
local describeResult

function Rank.describe(summary)
	local text = describeResult(summary)
	-- 이 판에서 시즌을 넘겼으면 정산을 앞에 붙인다. 알림 칸이 하나라 한 줄로 묶는다(PvpReward 머리말).
	if summary.season then
		return ("%s  ·  %s"):format(Rank.describeSeason(summary.season), text)
	end
	return text
end

function describeResult(summary)
	local tier = Rank.tierOf(summary.after)

	if summary.promoted then
		return ("승급! %s — 랭크 점수 %+d (%d점)"):format(tier.name, summary.points, summary.after)
	end
	if summary.demoted then
		return ("강등 — %s, 랭크 점수 %+d (%d점)"):format(tier.name, summary.points, summary.after)
	end
	if summary.points == 0 and summary.short then
		return ("%d턴 안에 끝난 판은 랭크 점수가 오르지 않습니다 (%s)"):format(
			Campaign.PvpReward.minTurns,
			Rank.label(summary.after)
		)
	end
	return ("랭크 점수 %+d — %s"):format(summary.points, Rank.label(summary.after))
end

--[[
	저장값 모양 검사는 Campaign.validateProgress 가 한다(rankPoints · mmr · rankedWins ·
	rankedLosses 도 거기 목록에 있다). 이 모듈이 Campaign 을 require 하므로 거꾸로 부르면
	순환이 된다.
]]

return Rank
