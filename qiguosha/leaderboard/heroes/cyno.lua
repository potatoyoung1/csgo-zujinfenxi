local Q = MixedRules
local joke = Q.skill("cyno_joke", "另有所指")
local stats = {}

local play = playMatch
function playMatch(...)
  stats = {}
  return play(...)
end

local existingEvents = olAIEvents
function olAIEvents()
  local events = json.decode(existingEvents())
  for key, value in pairs(stats) do events[key] = value end
  return json.encode(events)
end

local function count(player, key, amount)
  if player.general == "qc_cyno" then
    stats[key] = (stats[key] or 0) + (amount or 1)
  end
end

local function handCard(player, id)
  local room = player.room
  return room:getCardArea(id) == Card.PlayerHand and room:getCardOwner(id) == player
end

local function drawValue(player)
  return 5 + (player.hp <= 2 and 2 or 0) - math.min(player:getHandcardNum(), 5) * 0.45
end

local function wouldJoin(player, source, replies)
  return PublicAI.friend(player,source) or drawValue(player) > drawValue(source) + 0.75
end

local function lowestMatchingCard(player, rank)
  local best
  for _, id in ipairs(player:getCardIds("h")) do
    if Fk:getCardById(id).number == rank and (not best or Q.cost(player, id) < Q.cost(player, best)) then
      best = id
    end
  end
  return best
end

joke:addEffect("active", {
  card_num = 1, target_num = 0,
  can_use = function(self, player)
    return player.phase == Player.Play and not Q.invoked(player, joke.name) and not player:isKongcheng()
  end,
  card_filter = function(self, player, id, cards)
    return #cards == 0 and not player:prohibitDiscard(id) and table.contains(player:getCardIds("h"), id)
  end,
  on_use = function(self, room, effect)
    local source, id = effect.from, effect.cards[1]
    if source.dead or not id or not handCard(source, id) then return end
    local rank = Fk:getCardById(id).number
    source:showCards({id})
    count(source, "cyno_joke_uses")
    local players = room:getOtherPlayers(source, false)
    room:sortByAction(players, source)
    local replies,locked = {},{}
    for _, player in ipairs(players) do
      if not player.dead and PublicAI.scoped(player,wouldJoin,player,source,0) then
        local reply = PublicAI.scoped(player,lowestMatchingCard,player,rank)
        if reply then
          locked[player]=reply
          replies[#replies + 1] = player
        end
      end
    end
    for _,actor in ipairs(replies) do actor:showCards({locked[actor]}) end
    if source.dead or not handCard(source,id) or source:prohibitDiscard(id) then return end
    room:throwCard({id},joke.name,source,source)
    count(source,"cyno_paid")
    if #replies == 0 then
      count(source, "cyno_joke_no_reply")
    else
      count(source, "cyno_joke_joined")
      count(source, "cyno_joke_responders", #replies)
    end
    count(source, "cyno_n_" .. #replies)
    for _, player in ipairs(replies) do
      if not player.dead then
        local key = source:isFriend(player) and "cyno_joke_ally_draws" or "cyno_joke_other_draws"
        count(source, key, #player:drawCards(1, joke.name))
      end
    end
    if not source.dead then
      local n = #source:drawCards(1 + #replies, joke.name)
      count(source, "cyno_joke_own_draws", n)
      if n>3 then count(source, "cyno_extra", n-3) end
    end
  end,
})

joke:addAI(Q.AI.newActiveStrategy {
  use_priority = 1.85,
  think = function(self, ai)
    local player = ai.player
    local gain, loss = 0, 0
    for _, to in ipairs(player.room:getOtherPlayers(player, false)) do
      local chance = 1 - (12 / 13) ^ to:getHandcardNum()
      if to:isFriend(player) then
        gain = gain + 1.7 * chance
      elseif wouldJoin(to, player, 0) then
        loss = loss + 0.30 * chance
      end
    end
    local ids = player:getCardIds("h")
    local chosen, value
    for _, id in ipairs(ids) do
      local rank = Fk:getCardById(id).number
      local copies = #table.filter(ids, function(other) return Fk:getCardById(other).number == rank end)
      local trade = 6 - Q.cost(player, id)
      local expected = (gain - loss) * math.max(0, 1 - (copies - 1) * 0.15)
        + (not player:prohibitDiscard(id) and math.max(0, trade) or 0)
      if not player:prohibitDiscard(id) and expected > 0 and (not value or expected > value) then chosen, value = id, expected end
    end
    if chosen then return {{chosen}, {}}, math.max(0.2, value) end
  end,
})

-- The trial uses the registered general and replaces its only skill before installation.
for _, general in ipairs(Q.models) do
  if general[1] == "cyno" then
    general[6] = {joke}
    return
  end
end
error("Cyno must be registered before loading the trial")
