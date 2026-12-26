local Q,P=MixedRules,PublicAI
local lup=Q.skill("razor_lupical","卢皮卡")
local fang=Q.skill("razor_fang","雷牙")
Q.general("razor","雷泽","wei",4,false,{lup,fang})
Q.nation.qc_razor="蒙德"
local prev,export=playMatch,olAIEvents
local z,shots
function playMatch(...)
 z={follow=0,followOwn=0,followMate=0,followOffers=0,followWolf=0,followDamage=0,afterHold=0,pending={},back=0,gone=0,instant=0,blockedJink=0,solo=0,shared=0,gifts=0,offeredGift=0,offers=0,strikes=0,own=0,partner=0,damage=0,ownDmg=0,mateDmg=0,dodged=0,far=0,wolf=0}
 shots={}
 return prev(...)
end
function olAIEvents()local a=json.decode(export());a.razor=z;return json.encode(a)end
local tag="qc_lupical_mate"
local used="qc_razor_fang-turn"
lup:addEffect(fk.TurnStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p and p:getMark(tag)~=0 end,
 on_refresh=function(_,_,_,p)p.room:setPlayerMark(p,tag,0)end,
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
  p.room:setPlayerMark(p,tag,t.id);z.gifts=z.gifts+1
 end
})

local pile="qc_razor_held"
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
  z[k]=z[k]+1;z.strikes=z.strikes+1
  if t.general=="qc_andrius"then z.wolf=z.wolf+1 end
  if #hand==1 then z.solo=z.solo+1 end
  if Fk:getCardById(id).trueName=="jink" then z.blockedJink=z.blockedJink+1 end
  local ev=assert(p.room.logic:getCurrentEvent():findParent(GameEvent.UseCard))
  local entry={seat=u.seat,id=id,turn=ev.id}
  table.insert(z.pending,entry)
  ev:addCleaner(function()
   for i,v in ipairs(z.pending)do if v==entry then table.remove(z.pending,i);break end end
   if u.dead then z.gone=z.gone+1;return end
   assert(table.contains(u:getPile(pile),id))
   p.room:moveCardTo(id,Card.PlayerHand,u,fk.ReasonJustMove,fang.name,nil,false,u)
   z.back=z.back+1
  end)
  u:addToPile(pile,id,false,fang.name,p)
 end
})

local chased="qc_razor_chased-turn"
local function willing(p,t,source)
 return not P.friend(p,t) and (source==p or P.enemy(p,t)) and Coach90.chain(p,t,1)
end
fang:addEffect(fk.CardEffectCancelledOut,{
 can_trigger=function(_,_,t,p,d)
  return p:hasSkill(fang.name) and not p.dead and d.from and d.to and d.to~=p and not d.to.dead and d.card.trueName=="slash" and
   (d.from==p or d.from.id==p:getMark(tag)) and p:getMark(chased)==0 and
   table.find(d.cardsResponded or {},function(c)return c.trueName=="jink" end)~=nil
 end,
 on_cost=function(_,_,_,p,d)
  z.followOffers=z.followOffers+1
  local c=Fk:cloneCard("thunder__slash")
  return not p:prohibitUse(c) and not p:isProhibited(d.to,c) and P.scoped(p,willing,p,d.to,d.from)
 end,
 on_use=function(_,_,_,p,d)
  p.room:setPlayerMark(p,chased,1)
  local c=Fk:cloneCard("thunder__slash");c.skillName=fang.name
  local kind=d.from==p and "own" or "partner"
  if kind=="own" then z.followOwn=z.followOwn+1 else z.followMate=z.followMate+1 end
  z.follow=z.follow+1
  if #d.to:getPile(pile)>0 then z.afterHold=z.afterHold+1 end
  if d.from.general=="qc_andrius" then z.followWolf=z.followWolf+1 end
  if not p:inMyAttackRange(d.to)then z.far=z.far+1 end
  shots[c]=kind
  p.room:useCard{from=p,tos={d.to},card=c,extraUse=true,extra_data={bypass_distances=true,bypass_times=true}}
 end
})
fang:addEffect(fk.HpChanged,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and d.num<0 and d.damageEvent and shots[d.damageEvent.card] and not d.damageEvent.isVirtualDMG end,
 on_refresh=function(_,_,_,_,d)
  local k=shots[d.damageEvent.card]=="own" and "ownDmg" or "mateDmg"
  z[k]=z[k]-d.num;z.followDamage=z.followDamage-d.num
 end
})
fang:addEffect(fk.CardEffectCancelledOut,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and shots[d.card] and table.find(d.cardsResponded or {},function(c)return c.trueName=="jink" end) end,
 on_refresh=function()z.dodged=z.dodged+1 end
})
