local Q,P=MixedRules,PublicAI
local guard=Q.skill("dehya_guard","熔铁流狱")
local lion=Q.skill("dehya_lion","炎啸狮子咬",{Skill.Compulsory})
Q.general("dehya","迪希雅","shu",4,true,{guard,lion})
Q.nation.qc_dehya="须弥"
local old,events=playMatch,olAIEvents
local z
function playMatch(...)
 z={lionDraw=0,lionTriggers=0,fireHits=0,converted=0,equalFire=0,lossAll=0,lossCases=0,loss=0,direct=0,equal=0,equalSwap=0,empty=0,nude=0,equalEmpty=0,equalOffer=0,emptyOffer=0,offers=0,ally=0,rejected=0,guards=0,spent=0,redirect=0,delay=0,held=0,returned=0,draw=0,heal=0,helped={},slash=0,trick=0}
 return old(...)
end
function olAIEvents()local r=json.decode(events());r.dehya=z;return json.encode(r)end
lion:addEffect(fk.PreCardEffect,{
 priority=10,
 can_trigger=function(_,_,_,p,d)
  return d.from==p and p:hasSkill(lion.name) and d.to and d.to.hp>=p.hp
    and d.card.trueName=="slash" and d.card.name~="fire__slash"
 end,
 on_use=function(_,_,_,p,d)
  local original=d.card
  local fire=Fk:cloneCard("fire__slash",original.suit,original.number)
  fire:addSubcard(original)
  fire.skillName=lion.name
  d.card=fire
  d.skill=fire.skill
  z.converted=z.converted+1
  if p.hp==d.to.hp then z.equalFire=z.equalFire+1 end
 end,
})
lion:addEffect(fk.DamageCaused,{
 global=true,
 can_refresh=function(_,_,_,p,d)
  return d.from==p and d.card and d.card.skillName==lion.name
 end,
 on_refresh=function(_,_,_,_,d)
  assert(d.damageType==fk.FireDamage)
  z.fireHits=z.fireHits+1
 end,
})
local lionMark="qc_dehya_lion_draw-turn"
lion:addEffect(fk.Damage,{
 can_trigger=function(_,_,t,p,d)
  return t==p and d.from==p and p:hasSkill(lion.name) and not p.dead
    and d.card and d.card.skillName==lion.name and d.damage>0
    and not d.isVirtualDMG and p:getMark(lionMark)==0
 end,
 on_use=function(_,_,_,p)
  p.room:setPlayerMark(p,lionMark,1)
  z.lionTriggers=z.lionTriggers+1
  z.lionDraw=z.lionDraw+#p:drawCards(1,lion.name)
 end,
})
local pile="qc_dehya_wait"
-- AI only. Use own known legal answers and visible effects; never budget the unknown skill draw.
local function safeSlash(p,d)
 local from=d.from
 local w=from:getEquipment(Card.SubtypeWeapon)
 local weapon=w and (from:getVirtualEquip(w) or Fk:getCardById(w)).name
 if from:hasSkill("tieji") or from:hasSkill("ex__tieji") or from:hasSkill("liegong") or from:hasSkill("ex__liegong") or from:hasSkill("jianchu") then return nil end
 if Coach90.blocked(from,p,d.card) and not (weapon=="fan" and Coach90.armor(p)=="vine") and p:getMark("ArmorNullified")==0 then return "armor" end
 if weapon=="blade" or d:isDisresponsive(p) or d:isUnoffsetable(p) or weapon=="axe" or weapon=="double_swords" or (d.use.additionalEffect or 0)>0 then return nil end
 if table.contains(d.use.prohibitedCardNames or {},"jink") then return nil end
 local need=math.max(d:getResponseTimes(p),from:hasSkill("wushuang") and 2 or 1)
 for _,i in ipairs(p:getCardIds("h"))do
  local c=Fk:getCardById(i)
  if c.trueName=="jink" and not p:prohibitUse(c) and not p:prohibitResponse(c) then need=need-1 end
 end
 if need<=0 then return "jink" end
end
local function choose(p,t,d)
 if not P.friend(p,t) then return nil,false end
 local name=d.card.trueName
 if d.use.qcDehyaSwapped or name=="amazing_grace" or name=="god_salvation" or name=="ex_nihilo" or (name=="iron_chain" and t.chained) then return nil,true end
 local slash=name=="slash"
 if slash and Coach90.blocked(d.from,t,d.card) then return nil,true end
 local lord=t.role_shown and t.role=="lord"
 local risk=1+math.max(d.use.additionalDamage or 0,0)+math.max(d.additionalDamage or 0,0)
 local critical=t.hp<=risk
 local threat=critical or t.hp<=2 or t:isKongcheng() or risk>1 or d:isDisresponsive(t) or d:isUnoffsetable(t)
 if p.role=="renegade" and (not lord or not threat) then return nil,true end
 local ids=Q.material(p,"he")
 local function price(i)
  local c=Fk:getCardById(i)
  return Q.cost(p,i)+(c.trueName=="jink" and 10 or 0)+(c.trueName=="slash" and name=="duel" and 6 or 0)
 end
 table.sort(ids,function(i,j)return price(i)<price(j) or price(i)==price(j) and i<j end)
 local id=ids[1]
 local can=not d.from:isProhibited(p,d.card) and not p:hasDelayedTrick(d.card.name)
 local why=can and slash and safeSlash(p,d)
 if can and (name=="snatch" or name=="dismantlement") and #p:getCardIds("he")>=1 and (not id or price(id)<=5) then why="utility" end
 if why then return {swap=true,why=why},true end
 -- No safe response. A duel can demand further slashes. Nullify only if the public stakes justify it.
 if not id then return nil,true end
 if (slash or name=="duel") and not threat and not (lord and t:getHandcardNum()<=1) then return nil,true end
 local cost=price(id)
 local m=Fk:getCardById(id)
 if (m.name=="peach" or m.name=="analeptic" or m.trueName=="jink" or m.name=="nullification" or m.sub_type==Card.SubtypeArmor) and not (critical and lord and p.role=="loyalist") then return nil,true end
 if cost>=15 and not (critical and lord and p.role=="loyalist") then return nil,true end
 return {id=id,swap=false,why="nullify"},true
end
guard:addEffect(fk.TargetConfirming,{
 can_trigger=function(_,_,t,p,d)
  return t and not t.dead and not p.dead and p:hasSkill(guard.name) and p~=t and t.hp<=p.hp and d.from and d.from~=p and d.from~=t and not d.cancelled and d.to==t and #d.use.tos==1 and d:isOnlyTarget(t) and (d.card.trueName=="slash" or d.card.type==Card.TypeTrick and d.card.color==Card.Black) and ((not d.from:isProhibited(p,d.card) and not p:hasDelayedTrick(d.card.name)) or #Q.material(p,"he")>0)
 end,
 on_cost=function(self,e,t,p,d)
  z.offers=z.offers+1
  if t.hp==p.hp then z.equalOffer=z.equalOffer+1 end
  if p:isKongcheng() then z.emptyOffer=z.emptyOffer+1 end
  local c,ally=P.scoped(p,choose,p,t,d)
  if ally then z.ally=z.ally+1 end
  if not c then z.rejected=z.rejected+1;return false end
  e:setCostData(self,c);return true
 end,
 on_use=function(self,e,t,p,d)
  local c=e:getCostData(self);local r=p.room
  z.guards=z.guards+1
  if t.hp==p.hp then z.equal=z.equal+1;if c.swap then z.equalSwap=z.equalSwap+1 end end
  if p:isKongcheng() then z.empty=z.empty+1;if t.hp==p.hp then z.equalEmpty=z.equalEmpty+1 end end
  if p:isNude() then z.nude=z.nude+1;assert(c.swap) end
  local key=d.card.trueName=="slash" and "slash" or "trick";z[key]=z[key]+1
  table.insert(z.helped,{seat=t.seat,src=d.from.seat,card=d.card.name,swap=c.swap,reason=c.why,lost=0,equal=t.hp==p.hp,empty=p:isKongcheng(),nude=p:isNude()})
  if c.swap then
   d.use.qcDehyaSwapped=#z.helped;z.redirect=z.redirect+1;z.draw=z.draw+#p:drawCards(1,guard.name)
   if d:cancelCurrentTarget() then d:addTarget(p) end
  else
   assert(c.id and not p:prohibitDiscard(c.id))
   z.delay=z.delay+1;z.spent=z.spent+1
   r:throwCard({c.id},guard.name,p,p)
   d:setNullified(t)
   local ids=table.filter(Card:getIdList(d.card),function(i)return r:getCardArea(i)==Card.Processing end)
   if #ids>0 and not d.from.dead then z.held=z.held+#ids;d.from:addToPile(pile,ids,true,guard.name) end
  end
 end,
})
guard:addEffect(fk.TurnEnd,{
 global=true,late_refresh=true,
 can_refresh=function(_,_,t,p)return not p.dead and #p:getPile(pile)>0 end,
 on_refresh=function(_,_,t,p)
  local ids=table.simpleClone(p:getPile(pile));z.returned=z.returned+#ids
  p.room:obtainCard(p,ids,true,fk.ReasonJustMove,p,guard.name)
 end,
})
-- Observe actual negative HP changes within the accepted use, including nested effects.
guard:addEffect(fk.HpChanged,{
 global=true,
 can_refresh=function(_,_,t,p,d)return t==p and p.general=="qc_dehya" and d.num<0 end,
 on_refresh=function(_,_,t,p,d)
  z.lossAll=z.lossAll-d.num
  local ev=p.room.logic:getCurrentEvent():findParent(GameEvent.UseCard,true)
  while ev do
   if ev.data.qcDehyaSwapped then
    local h=z.helped[ev.data.qcDehyaSwapped]
    if h.lost==0 then z.lossCases=z.lossCases+1 end
    h.lost=h.lost-d.num
    z.loss=z.loss-d.num
    if d.damageEvent and d.damageEvent.card==ev.data.card then z.direct=z.direct-d.num end
    break
   end
   ev=ev:findParent(GameEvent.UseCard,false)
  end
 end,
})
