local Q, P = MixedRules, PublicAI
local hunt = Q.skill("andrius_hunt", "奔狼影袭")
local rescue = Q.skill("andrius_rescue", "北风之魂")
Q.general("andrius", "安德留斯", "wei", 4, false, {hunt, rescue})
Q.nation.qc_andrius = "蒙德"

-- Two virtual elemental variants, no physical cards are added to the draw pile.
Fk:addDamageNature(fk.IceDamage, "qc_ice")
local elements = {qc_ice__slash = fk.IceDamage, qc_wind__slash = Q.wind}
for name, nature in pairs(elements) do
  local card = Fk:cloneCard("slash")
  card.name, card.damage_type = name, nature
  Fk.all_card_types[name] = card
end
local oldPlay, oldEvents = playMatch, olAIEvents
local stats, active
local preyMark = "qc_andrius_prey"
local ownerMark = "@qc_andrius_hunted"
function playMatch(...)
  stats = {marked=0, declined=0, expired=0, prohibited=0, ice=0, wind=0,
    offered=0, passed=0, saved=0, dodgedIce=0, dodgedWind=0, iceHit=0,
    iceDamage=0, windDamage=0, chainDamage=0, outOfRange=0, savedAlly=0}
  active = nil
  return oldPlay(...)
end
function olAIEvents()
  local a = json.decode(oldEvents())
  a.andrius = stats
  return json.encode(a)
end
local function prey(p)
  local id = p:getMark(preyMark)
  if id ~= 0 then return p.room:getPlayerById(id) end
end
local function clear(p)
  local t = prey(p)
  if t then p.room:setPlayerMark(t, ownerMark, 0) end
  p.room:setPlayerMark(p, preyMark, 0)
end
local function slash(wind)
  local c = Fk:cloneCard(wind and "qc_wind__slash" or "qc_ice__slash")
  c.skillName = wind and rescue.name or hunt.name
  assert(c.trueName == "slash" and c:isRuleVirtual())
  return c
end
local function legal(p, t, card)
  return t and not t.dead and not p.dead and not p:prohibitUse(card) and not p:isProhibited(t, card)
end
local function selectPrey(p)
  local best, value
  for _, t in ipairs(p.room:getOtherPlayers(p, false)) do
    if P.enemy(p, t) and Coach90.chain(p, t, 1) then
      local score = P.priority(p, t) + 2 / (1 + t:getHandcardNum())
      if Coach90.armor(t) == "eight_diagram" then score = score - 1 end
      if not best or score > value then best, value = t, score end
    end
  end
  return best
end
local function intercept(p, t, victim)
  local ally = P.friend(p, victim)
  if P.friend(p, t) or not Coach90.chain(p, t, 1) then return false, ally end
  if P.enemy(p, victim) and not ally then return false, ally end
  return ally or (P.enemy(p, t) and (t.hp == 1 or t:isKongcheng())), ally
end

-- Track HP loss from this specific Slash, excluding unrelated nested attacks.
hunt:addEffect(fk.PreDamage, {
  global=true,
  can_refresh=function(_,_,t,p,d)
    return t==p and d.card and elements[d.card.name] and not d.chain
  end,
  on_refresh=function(_,_,_,_,d) d.damageType = elements[d.card.name] end,
})
hunt:addEffect(fk.HpChanged, {
  global=true,
  can_refresh=function(_,_,t,p,d)
    local damage = d.damageEvent
    return active and t==p and d.num<0 and damage and damage.card==active.card
      and damage.from==active.from and not damage.isVirtualDMG
  end,
  on_refresh=function(_,_,_,_,d)
    assert(d.damageEvent.damageType == active.card.damage_type)
    if d.damageEvent.chain then stats.chainDamage = stats.chainDamage-d.num
    else active.loss = active.loss-d.num end
  end,
})
hunt:addEffect(fk.CardEffectCancelledOut, {
  global=true,
  can_refresh=function(_,_,t,p,d)
    return active and t==p and d.card==active.card and
      table.find(d.cardsResponded or {},function(c) return c.trueName=="jink" end)
  end,
  on_refresh=function() active.dodged=true end,
})
local function strike(p,t,wind)
  local c = slash(wind)
  if not legal(p,t,c) then stats.prohibited=stats.prohibited+1; return false end
  local shot = {from=p,card=c,loss=0}
  local parent = active
  active = shot
  if not p:inMyAttackRange(t) then stats.outOfRange=stats.outOfRange+1 end
  local key = wind and "wind" or "ice"
  stats[key] = stats[key]+1
  p.room:useCard{from=p,tos={t},card=c,extraUse=true,
    extra_data={bypass_distances=true,bypass_times=true}}
  active = parent
  stats[key.."Damage"] = stats[key.."Damage"]+shot.loss
  if shot.dodged then
    local field = wind and "dodgedWind" or "dodgedIce"
    stats[field]=stats[field]+1
  end
  if not wind and shot.loss>0 then stats.iceHit=stats.iceHit+1 end
  return shot.loss>0
end

hunt:addEffect(fk.EventPhaseStart, {
  can_trigger=function(_,_,t,p)
    return t==p and p:hasSkill(hunt.name) and not p.dead and
      ((p.phase==Player.Finish and not prey(p)) or (p.phase==Player.Start and prey(p)~=nil))
  end,
  on_cost=function(self,e,_,p)
    if p.phase==Player.Start then return true end
    local t=P.scoped(p,selectPrey,p)
    if not t then stats.declined=stats.declined+1;return false end
    e:setCostData(self,{tos={t}})
    return true
  end,
  on_use=function(self,e,_,p)
    if p.phase==Player.Finish then
      local t=e:getCostData(self).tos[1]
      p.room:setPlayerMark(p,preyMark,t.id)
      p.room:setPlayerMark(t,ownerMark,p.id)
      stats.marked=stats.marked+1
    else
      local t=prey(p)
      clear(p)
      local ids=Q.material(p,"h")
      local id=ids[1]
      if legal(p,t,slash(false)) then
       stats.ready=(stats.ready or 0)+1
       if #ids>0 then stats.have=(stats.have or 0)+1 end
      end
      id=Q.material(p,"h",function(c)return c.type==Card.TypeBasic end)[1]
      if not id and #ids>0 and legal(p,t,slash(false))then stats.noneBasic=(stats.noneBasic or 0)+1 end
      if not id or not legal(p,t,slash(false)) then stats.noPay=(stats.noPay or 0)+1;return end
      local c=Fk:getCardById(id)
      if (c.trueName=="peach" and p.hp<=2 or c.trueName=="ex_nihilo") and t.hp>1 then stats.reserve=(stats.reserve or 0)+1;return end
      assert(table.contains(p:getCardIds("h"),id) and not p:prohibitDiscard(id))
      assert(c.type==Card.TypeBasic)
      local key="pay_"..(c.type==Card.TypeBasic and c.trueName or "other")
      stats[key]=(stats[key]or 0)+1
      p.room:throwCard({id},hunt.name,p,p)
      stats.paid=(stats.paid or 0)+1
      strike(p,t,false)
    end
  end,
})
hunt:addEffect(fk.Death, {
  global=true,
  can_refresh=function(_,_,t,p)
    return p:getMark(preyMark)~=0 and (t==p or prey(p)==t)
  end,
  on_refresh=function(_,_,_,p)
    clear(p)
    stats.expired=stats.expired+1
  end,
})
rescue:addEffect(fk.TargetSpecifying, {
  can_trigger=function(_,_,t,p,d)
    return t and t==prey(p) and d.from==t and p:hasSkill(rescue.name) and
      not p.dead and not t.dead and d.to and not d.to.dead and d.to~=p and d.to~=t
      and d.card.trueName=="slash" and #d.use.tos==1 and d:isOnlyTarget(d.to)
      and not d.cancelled and not d:isNullified() and legal(p,t,slash(true))
  end,
  on_cost=function(self,e,t,p,d)
    stats.offered=stats.offered+1
    local take, ally=P.scoped(p,intercept,p,t,d.to)
    if not take then stats.passed=stats.passed+1;return false end
    e:setCostData(self,{ally=ally})
    return true
  end,
  on_use=function(self,e,t,p,d)
    local ally=e:getCostData(self).ally
    clear(p)
    if strike(p,t,true) then
      d.use:setNullified()
      stats.saved=stats.saved+1
      if ally then stats.savedAlly=stats.savedAlly+1 end
    end
  end,
})
