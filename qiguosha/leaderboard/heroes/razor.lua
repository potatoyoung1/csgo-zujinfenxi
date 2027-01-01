local Q,P=MixedRules,PublicAI
local lup=Q.skill("razor_lupical","卢皮卡")
local fang=Q.skill("razor_fang","雷牙")
Q.general("razor","雷泽","wei",4,false,{lup,fang})
Q.nation.qc_razor="蒙德"
local prev,export=playMatch,olAIEvents
local z,shots
function playMatch(...)
 z={thrown=0,mateThrown=0,ownThrown=0,convThrown=0,chainThunder=0,directThunder=0,otherDamage=0,enabled=0,legal=0,picks=0,conversions=0,convDamage=0,nonSlash=0,convFang=0,natural=0,pending={},back=0,gone=0,instant=0,blockedJink=0,solo=0,shared=0,gifts=0,offeredGift=0,offers=0,strikes=0,own=0,partner=0,damage=0,ownDmg=0,mateDmg=0,dodged=0,far=0,wolf=0}
 shots={}
 return prev(...)
end
function olAIEvents()local a=json.decode(export());a.razor=z;return json.encode(a)end
local tag="qc_lupical_mate"
local used="qc_razor_fang-turn"
local conv=Q.skill("razor_gift_slash","卢皮卡·赠牌")
local source="qc_lupical_from"
local token="qc_lupical_card"
local function entitled(t,id)
 local who=t:getMark(source)
 if who==0 or id==0 or id~=t:getMark(token) or not table.contains(t:getCardIds("h"),id) then return false end
 local a=t.room:getPlayerById(who)
 return a and not a.dead and a:getMark(tag)==t.id
end
local function virtual(t,id)
 if not entitled(t,id) then return end
 local c=Fk:cloneCard("thunder__slash");c:addSubcard(id);c.skillName=conv.name
 return c
end
local function converted(c)
 return c and c.trueName=="slash" and table.contains(c.skillNames or {},conv.name)
end
conv:addEffect("viewas",{
 pattern="slash",
 card_filter=function(_,p,i,selected)return #selected==0 and entitled(p,i)end,
 view_as=function(_,p,ids)if #ids==1 then return virtual(p,ids[1])end end,
 enabled_at_play=function(_,p)return entitled(p,p:getMark(token))end,
 enabled_at_response=function(_,p,response)return not response and entitled(p,p:getMark(token))end,
})
conv:addEffect("targetmod",{
 bypass_distances=function(_,p,_,c)return converted(c) and p:hasSkill(conv.name)end
})
local function expire(p)
 local mate=p.room:getPlayerById(p:getMark(tag))
 if mate and mate:getMark(source)==p.id then
  p.room:setPlayerMark(mate,source,0);p.room:setPlayerMark(mate,token,0)
  p.room:handleAddLoseSkills(mate,"-"..conv.name,nil,false,true)
 end
 p.room:setPlayerMark(p,tag,0)
end
local function attach(p,t,id)
 if p:getMark(tag)~=0 then expire(p)end
 local r=p.room
 r:setPlayerMark(p,tag,t.id);r:setPlayerMark(t,source,p.id);r:setPlayerMark(t,token,id)
 r:handleAddLoseSkills(t,conv.name,nil,false,true)
end
local oldPlay=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 local id=p:getMark(token)
 if id==0 or p.phase~=Player.Play or not entitled(p,id) then return oldPlay(self) end
 local ok=table.contains(self:getEnabledSkills(),conv.name)
 if not ok then return oldPlay(self)end
 z.enabled=z.enabled+1
 local c=virtual(p,id)
 local to,score,bonus=nil,-1e9,0
 local orig=Fk:getCardById(id)
 for _,t in ipairs(p.room:getOtherPlayers(p,false)) do
  if P.enemy(p,t) and p:canUseTo(c,t) and not Coach90.blocked(p,t,c) then
   local safe,spread=Coach90.chain(p,t,1)
   local v=P.priority(p,t)+(t:getHandcardNum()==1 and 2 or 0)+spread*2
   if safe and (not to or v>score) then to=t;score=v;bonus=spread end
  end
 end
 local a=oldPlay(self)
 if not to then return a end
 z.legal=z.legal+1
 local n=orig.trueName
 if n=="peach" or n=="ex_nihilo" or n=="nullification" or (p.hp<=2 and (n=="jink" or n=="analeptic")) then return a end
 if n=="slash" and (bonus<=0 or orig.name~="slash") and p:canUseTo(orig,to) and not Coach90.blocked(p,to,orig) then return a end
 if a and a~="" then
  if type(a)~="table" or type(a.card)~="number" then return a end
  local card=Fk:getCardById(a.card)
  if card.trueName=="slash" then
   local prev=a.targets and a.targets[1] and p.room:getPlayerById(a.targets[1])
   if not prev or #a.targets~=1 or P.priority(p,prev)>=score then return a end
  elseif a.card~=id or (orig.type~=Card.TypeEquip or orig.sub_type==Card.SubtypeArmor) then return a end
 end
 z.picks=z.picks+1
 return {card={skill=conv.name,subcards={id}},targets={to.id}}
end
lup:addEffect(fk.CardUsing,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and t:getMark(source)~=0 and d.card end,
 on_refresh=function(_,_,t,p,d)
  if converted(d.card) then
   assert(#d.card.subcards==1 and d.card.subcards[1]==p:getMark(token))
   z.conversions=z.conversions+1
   if Fk:getCardById(d.card.subcards[1]).trueName~="slash"then z.nonSlash=z.nonSlash+1 end
   if d.tos[1] and not p:inMyAttackRange(d.tos[1])then z.far=z.far+1 end
  elseif d.card.id==p:getMark(token) then z.natural=z.natural+1 end
 end
})
lup:addEffect(fk.Damage,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and converted(d.card)end,
 on_refresh=function(_,_,_,_,d)z.convDamage=z.convDamage+d.damage
  local key=d.damageType~=fk.ThunderDamage and "otherDamage" or (d.chain and "chainThunder" or "directThunder")
  z[key]=z[key]+d.damage
 end
})


lup:addEffect(fk.TurnStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p and p:getMark(tag)~=0 end,
 on_refresh=function(_,_,_,p)expire(p)end,
})
local function gift(p)
 local best,value=nil,0
 for _,t in ipairs(p.room:getOtherPlayers(p,false))do
  if not t.dead and P.friend(p,t) then
   for _,id in ipairs(p:getCardIds("h"))do
    local n=Fk:getCardById(id).trueName
    local protect=(n=="jink" or n=="peach" or n=="analeptic") and p.hp<=2
    local v=9+(n=="slash" and 1 or 0)+(t.general=="qc_andrius" and 2 or 0)+(t:getHandcardNum()<2 and 2 or 0)-Q.cost(p,id)-(protect and 8 or 0)
    if v>value then best={id=id,t=t};value=v end
   end
  end
 end
 return best
end
lup:addEffect(fk.EventPhaseStart,{
 can_trigger=function(_,_,t,p)return t==p and p.phase==Player.Finish and p:hasSkill(lup.name) and #p.room.alive_players>2 and not p:isKongcheng() end,
 on_cost=function(self,e,_,p)
  z.offeredGift=z.offeredGift+1
  local a=P.scoped(p,gift,p);if not a then return false end
  e:setCostData(self,{tos={a.t},cards={a.id}});return true
 end,
 on_use=function(self,e,_,p)
  local a=e:getCostData(self);local t=a.tos[1]
  assert(t~=p and table.contains(p:getCardIds("h"),a.cards[1]))
  p.room:moveCardTo(a.cards[1],Card.PlayerHand,t,fk.ReasonGive,lup.name,nil,false,p)
  attach(p,t,a.cards[1]);z.gifts=z.gifts+1
 end
})

local pile="qc_razor_held"
-- Resolve only the marked slash effect on the original target, after axe and other overrides.
fang:addEffect(fk.CardEffectFinished,{
 global=true,
 can_refresh=function(_,_,t,p,d)
  return t==p and d.use and shots[d.use] and shots[d.use].victim==t and d.card and d.card.trueName=="slash"
 end,
 on_refresh=function(_,_,_,_,d)
  local x=shots[d.use]
  if d.isCancellOut and table.find(d.cardsResponded or {},function(c)return c.trueName=="jink" end) then x.evaded=true end
 end
})

fang:addEffect(fk.TargetSpecified,{
 can_trigger=function(_,_,t,p,d)
  return p:hasSkill(fang.name) and not p.dead and t and (t==p or t.id==p:getMark(tag)) and d.from==t
   and d.to and d.to~=p and not d.to.dead and not d.to:isKongcheng() and d.card.trueName=="slash"
   and #d.use.tos==1 and d:isOnlyTarget(d.to) and not d.cancelled and not d:isNullified() and p:getMark(used)==0
 end,
 on_cost=function(_,_,t,p,d)
  z.offers=z.offers+1
  return not P.friend(p,d.to)
 end,
 on_use=function(_,_,t,p,d)
  local u=d.to;local hand=u:getCardIds("h")
  if #hand==0 then return end
  local id=hand[math.random(#hand)]
  p.room:setPlayerMark(p,used,1)
  local k=t==p and "own" or "partner"
  if converted(d.card)then z.convFang=z.convFang+1 end
  z[k]=z[k]+1;z.strikes=z.strikes+1
  if t.general=="qc_andrius"then z.wolf=z.wolf+1 end
  if #hand==1 then z.solo=z.solo+1 end
  if Fk:getCardById(id).trueName=="jink" then z.blockedJink=z.blockedJink+1 end
  local ev=assert(p.room.logic:getCurrentEvent():findParent(GameEvent.UseCard))
  local entry={seat=u.seat,id=id,turn=ev.id}
  local key=d.use
  local x={victim=u,evaded=false}
  shots[key]=x
  table.insert(z.pending,entry)
  ev:addCleaner(function()
   shots[key]=nil
   for i,v in ipairs(z.pending)do if v==entry then table.remove(z.pending,i);break end end
   if u.dead then z.gone=z.gone+1;return end
   assert(table.contains(u:getPile(pile),id))
   if x.evaded then
    z.dodged=z.dodged+1
    p.room:moveCardTo(id,Card.DiscardPile,nil,fk.ReasonDiscard,fang.name,nil,true,p)
    z.thrown=z.thrown+1
    if k=="own" then z.ownThrown=z.ownThrown+1 else z.mateThrown=z.mateThrown+1 end
    if converted(d.card)then z.convThrown=z.convThrown+1 end
    return
   end
   p.room:moveCardTo(id,Card.PlayerHand,u,fk.ReasonJustMove,fang.name,nil,false,u)
   z.back=z.back+1
  end)
  u:addToPile(pile,id,false,fang.name,p)
 end
})
