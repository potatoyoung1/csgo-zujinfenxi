local Q,P=MixedRules,PublicAI
local armor=Q.skill("dvalin_armor","风龙护甲",{Skill.Compulsory})
local gale=Q.skill("dvalin_gale","终天闭幕曲")
Q.general("dvalin","特瓦林","wei",4,false,{armor,gale})
Q.nation.qc_dvalin="蒙德"
local old,ev=playMatch,olAIEvents
local z
local shield="qc_dvalin_shield"
local hit="qc_dvalin_hit-turn"
local spent="qc_dvalin_cast-phase"
function playMatch(...)
 z={free=0,defCost=0,held=0,blockedCast=0,fee=0,empty=0,declined=0,initial=0,blocks=0,renew=0,phases=0,ready=0,uses=0,two=0,targets=0,paid=0,wing=0,bonus=0,wHand=0,wEquip=0,attempt=0,actual=0,chain=0,finish=0,noRenew=0,none=0,refused=0,skipped=0}
 return old(...)
end
function olAIEvents()local a=json.decode(ev());a.dvalin=z;return json.encode(a) end
local function own(p)return p.general=="qc_dvalin" end
local function up(p)return p:getMark(shield)>0 end
armor:addEffect(fk.GameStart,{
 can_trigger=function(_,_,t,p)return p:hasSkill(armor.name) and not up(p) end,
 on_use=function(_,_,_,p)p.room:setPlayerMark(p,shield,1);z.initial=z.initial+1 end,
})
armor:addEffect("prohibit",{
 is_prohibited=function(_,from,to,c)return c and c.sub_type==Card.SubtypeDelayedTrick and up(to) and to:hasSkill(armor.name) end,
})
armor:addEffect(fk.DamageInflicted,{
 can_trigger=function(_,_,t,p,d)return t==p and p:hasSkill(armor.name) and up(p) and d.damage>0 and not d.isVirtualDMG end,
 on_cost=function(self,e,t,p,d)
  local id=Q.material(p,"h")[1]
  if not id then return false end
  local card=Fk:getCardById(id)
  if p.hp>d.damage and (card.trueName=="peach" or card.trueName=="ex_nihilo") then return false end
  e:setCostData(self,{id=id})
  return true
 end,
 on_use=function(self,e,t,p,d)
  local id=e:getCostData(self).id
  assert(table.contains(p:getCardIds("h"),id) and not p:prohibitDiscard(id))
  p.room:setPlayerMark(p,shield,0)
  p.room:throwCard({id},armor.name,p,p)
  z.defCost=z.defCost+1;z.blocks=z.blocks+1;d:changeDamage(-1)
 end,
})
armor:addEffect(fk.HpChanged,{
 global=true,can_refresh=function(_,_,t,p,d)
  local a=d.damageEvent
  return own(p) and d.num<0 and d.reason=="damage" and a and a.from==p and not a.isVirtualDMG
 end,
 on_refresh=function(_,_,_,p,d)
  if p.room.current==p then p.room:setPlayerMark(p,hit,1) end
  if d.damageEvent.skillName==gale.name then
   if d.damageEvent.chain then z.chain=z.chain-d.num else z.actual=z.actual-d.num end
  end
 end,
})
armor:addEffect(fk.EventPhaseStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p and own(p) end,
 on_refresh=function(_,_,_,p)
  if p.phase==Player.Play then
   z.phases=z.phases+1;if up(p) then z.ready=z.ready+1 end
  elseif p.phase==Player.Finish then
   z.finish=z.finish+1
   if up(p) then z.held=z.held+1 else z.held=0 end
   if p:getMark(hit)>0 then z.noRenew=z.noRenew+1 end
  end
 end,
 can_trigger=function(_,_,t,p)return t==p and p.phase==Player.Play and p:hasSkill(armor.name) and not up(p) end,
 on_cost=function(self,e,t,p)
  local ids=Q.material(p,"he")
  if #ids==0 then z.empty=z.empty+1;return false end
  local id=ids[1]
  local c=Fk:getCardById(id)
  if c.trueName=="peach" or c.trueName=="ex_nihilo" or (c.trueName=="analeptic" and p.hp==1) then
   z.declined=z.declined+1;return false
  end
  e:setCostData(self,{id=id});return true
 end,
 on_use=function(self,e,t,p)
  local id=e:getCostData(self).id
  assert(table.contains(p:getCardIds("he"),id) and not p:prohibitDiscard(id) and not up(p) and p.phase==Player.Play)
  p.room:throwCard({id},armor.name,p,p);z.fee=z.fee+1
  if not p.dead then p.room:setPlayerMark(p,shield,1);z.renew=z.renew+1;z.ready=z.ready+1 end
 end,
})
local function wing(c)return c.sub_type==Card.SubtypeOffensiveRide or c.sub_type==Card.SubtypeDefensiveRide end
local function choose(t,p)
 local ids=Q.material(t,"he")
 local best,cost=nil,1e6
 for _,i in ipairs(ids) do
  local c=Fk:getCardById(i);local hand=table.contains(t:getCardIds("h"),i)
  local v=Q.cost(t,i)
  if wing(c) then v=hand and -2 or 0
  elseif not hand and c.name=="silver_lion" and t:isWounded() then v=-1
  elseif not hand and c.sub_type==Card.SubtypeArmor then v=10
  elseif c.trueName=="jink" and t.hp<=2 then v=9 end
  if v<cost then best=i;cost=v end
 end
 if not best then return nil,true end
 if cost<=0 or t.hp<=1 then return best end
 if t.hp>=3 and (cost>=7 or (t:getHandcardNum()<=1 and cost>=5)) and not t.chained then return nil,false end
 if t.hp==2 and cost>=15 and not t.chained then return nil,false end
 return best
end
gale:addEffect("active",{
 card_num=0,min_target_num=1,max_target_num=2,card_filter=Util.FalseFunc,
 can_use=function(_,p)return p.phase==Player.Play and up(p) and p:getMark(spent)==0 end,
 target_filter=function(_,p,to,sel)return #sel<2 and to~=p and not to.dead and not table.contains(sel,to) end,
 on_use=function(_,r,e)
  local p=e.from;assert(up(p) and #e.tos>=1 and #e.tos<=2 and p:getMark(spent)==0)
  r:setPlayerMark(p,spent,1);r:setPlayerMark(p,shield,0)
  z.held=0;z.uses=z.uses+1;if #e.tos==2 then z.two=z.two+1 end
  for _,t in ipairs(e.tos) do
   assert(t~=p)
   if t.dead then z.skipped=z.skipped+1 else
    z.targets=z.targets+1
    local i,nude=P.scoped(t,choose,t,p)
    if i then
     local c=Fk:getCardById(i);local h=table.contains(t:getCardIds("h"),i)
     assert(table.contains(t:getCardIds("he"),i) and not t:prohibitDiscard(i))
     z.paid=z.paid+1;r:throwCard({i},gale.name,t,t)
     if wing(c) then
      z.wing=z.wing+1;if h then z.wHand=z.wHand+1 else z.wEquip=z.wEquip+1 end
      if not t.dead then z.bonus=z.bonus+#t:drawCards(1,gale.name) end
     end
    else
     z.attempt=z.attempt+1;if nude then z.none=z.none+1 else z.refused=z.refused+1 end
     r:damage{from=p,to=t,damage=1,damageType=Q.wind,skillName=gale.name}
    end
   end
  end
 end,
})
local function spendShield(p, candidates)
  local threats = 0
  local exposed = false
  for _, entry in ipairs(candidates) do
    local enemy = entry.t
    if enemy:isNude() then
      if enemy.hp == 1 then return true end
      exposed = true
    elseif enemy:getHandcardNum() > 0 and enemy:inMyAttackRange(p) then
      threats = threats + 1
    end
  end
  if z.held >= 2 then return true end
  if p.hp == 1 and threats > 0 then return false end
  if exposed then return true end
  if #candidates >= 2 then
    return p.hp > 2 or threats < 2
  end
  local enemy = candidates[1].t
  if enemy:getEquipment(Card.SubtypeDefensiveRide) or enemy:getEquipment(Card.SubtypeOffensiveRide) then
    return false
  end
  return enemy:getHandcardNum() == 1 and #enemy:getCardIds("e") == 0
    and p.hp >= 2 and (enemy.hp <= 2 or p:getHandcardNum() > p.hp)
end

local play=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if p:hasSkill(gale.name) and up(p) and p:getMark(spent)==0 and table.contains(self:getEnabledSkills(),gale.name) then
  local candidates={}
  for _,t in ipairs(p.room:getOtherPlayers(p,false))do
   if P.enemy(p,t) then
    local v=P.priority(p,t)+(t:isNude() and (t.hp==1 and 1000 or 10) or 0)+(t.hp==1 and 6 or 0)-(t:getEquipment(Card.SubtypeDefensiveRide) and 3 or 0)-(t:getEquipment(Card.SubtypeOffensiveRide) and 3 or 0)
    table.insert(candidates,{t=t,v=v})
   end
  end
  table.sort(candidates,function(a,b)return a.v>b.v or (a.v==b.v and a.t.seat<b.t.seat) end)
  if #candidates > 0 and spendShield(p, candidates) then
   local ids={candidates[1].t.id}
   if candidates[2] then ids[2]=candidates[2].t.id end
   return {card={skill=gale.name,subcards={}},targets=ids}
  end
 end
 return play(self)
end
