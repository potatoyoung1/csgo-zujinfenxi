local Q,P=MixedRules,PublicAI
local light=Q.skill("flins_lamp","执灯")
local patrol=Q.skill("flins_watch","夜巡")
Q.general("flins","菲林斯","qun",4,false,{light,patrol})
local pile="qc_flins_lamp"
local old,events=playMatch,olAIEvents
local z,current,activeSlash
function playMatch(...)
 z={finish=0,available=0,lit=0,back=0,extra=0,matches=0,passes=0,hits={},damages={},swaps=0,avoid=0,exposed=0,onReturn=true}
 current=nil;activeSlash=nil
 return old(...)
end
function olAIEvents()local r=json.decode(events());r.flins=z;return json.encode(r)end
local function lamp(p)return p:getPile(pile)[1]end
local function card(i)return Fk:getCardById(i)end
local function pick(p)
 local best,v
 local jinks=0
 for _,i in ipairs(p:getCardIds("h"))do if card(i).name=="jink"then jinks=jinks+1 end end
 for _,i in ipairs(p:getCardIds("h"))do
  local c=card(i);local cost=Q.cost(p,i)
  if c.name=="jink"then cost=jinks>1 and 4 or (p.hp<=2 and 18 or 9)end
  if c.name=="analeptic" and p.hp==1 then cost=16 end
  if c.name=="nullification" and p.hp<=2 then cost=11 end
  if c.suit~=Card.NoSuit and (not v or cost<v)then best,v=i,cost end
 end
 if v and v<=9 then return best end
end
local function place(p,id)
 assert(not lamp(p) and table.contains(p:getCardIds("h"),id))
 p:addToPile(pile,id,true,light.name,p)
 assert(lamp(p)==id);z.lit=z.lit+1
end
local used="qc_flins_lit-turn"
local function canLight(p)
 return p.phase==Player.Play and p.room.current==p and not p.dead and not lamp(p)
   and p:hasSkill(light.name) and p:getMark(used)==0 and not p:isKongcheng()
end
local function lightCard(p,id)
 return id and table.contains(p:getCardIds("h"),id) and card(id).suit~=Card.NoSuit
end
light:addEffect("active",{
 card_num=1,target_num=0,can_use=function(_,p)return canLight(p)end,
 card_filter=function(_,p,id,ids)return #ids==0 and lightCard(p,id)end,
 on_use=function(_,r,d)
  local p=d.from
  if not canLight(p) or #d.cards~=1 or not lightCard(p,d.cards[1]) then return end
  r:setPlayerMark(p,used,1)
  place(p,d.cards[1])
 end,
})
light:addEffect(fk.EventPhaseStart,{
 can_trigger=function(_,_,t,p)return t==p and p:hasSkill(light.name) and p.phase==Player.Start and lamp(p)~=nil end,
 on_cost=function()return true end,
 on_use=function(_,_,t,p)
  local id=lamp(p)
  p.room:obtainCard(p,id,true,fk.ReasonJustMove,p,light.name)
  z.back=z.back+1
  if not p.dead then z.extra=z.extra+#p:drawCards(1,light.name) end
 end,
})
local function want(p,t)
 if not P.enemy(p,t) then return false end
 if not Coach90.chain(p,t,1) then return false end
 if t.hp<=2 or #p.room.alive_players==2 or (t.role_shown and t.role=="lord") then return true end
 if P.score(p,t)<2 then return false end
 for _,v in ipairs(p.room.alive_players)do
  if v~=t and v~=p and v.hp==1 and v:getHandcardNum()>1 and P.enemy(p,v)then return false end
 end
 return true
end
local function thunder()
 local c=Fk:cloneCard("thunder__slash")
 c.skillName=patrol.name
 return c
end
local function valid(p,t,c)
 return not p:prohibitUse(c) and not p:isProhibited(t,c)
end
patrol:addEffect(fk.CardUseFinished,{
 can_trigger=function(_,_,t,p,d)
  if not t or p==t or t.dead or p.room.current~=t or d.from~=t or not p:hasSkill(patrol.name)then return false end
  local id=lamp(p)
  return id and d.card and d.card.suit~=Card.NoSuit and d.card.suit==card(id).suit and valid(p,t,thunder())
 end,
 on_cost=function(_,_,t,p)
  z.matches=z.matches+1
  if P.scoped(p,want,p,t)then return true end
  z.passes=z.passes+1;return false
 end,
 on_use=function(_,_,t,p,d)
  local id=lamp(p)
  local x={to=t.seat,suit=card(id).suit,cardSuit=d.card.suit,hp=t.hp,used=false,dodged=false,damage=0}
  p.room:moveCardTo(id,Card.DiscardPile,nil,fk.ReasonPutIntoDiscardPile,patrol.name,nil,true,p)
  assert(not lamp(p));table.insert(z.hits,x)
  if not p.dead and not t.dead then
   local s=thunder()
   if not valid(p,t,s)then return end
   current=x;activeSlash=s
   p.room:useCard{from=p,tos={t},card=s,extraUse=true,extra_data={bypass_distances=true,bypass_times=true}}
   current=nil;activeSlash=nil
  end
 end
})
patrol:addEffect(fk.CardUsing,{
 global=true,
 can_refresh=function(_,_,t,p,d)return current and p==t and d.card==activeSlash end,
 on_refresh=function(_,_,t,p,d)current.used=true end
})
patrol:addEffect(fk.CardEffectCancelledOut,{
 global=true,
 can_refresh=function(_,_,t,p,d)return current and p==t and d.card==activeSlash end,
 on_refresh=function(_,_,t,p,d)
  if table.find(d.cardsResponded or {},function(c)return c.trueName=="jink" end) then current.dodged=true end
 end
})
patrol:addEffect(fk.Damaged,{
 global=true,can_refresh=function(_,_,t,p,d)return current and t==p and d.from and d.from.general=="qc_flins" and d.damageType==fk.ThunderDamage and (d.card==activeSlash or d.chain) end,
 on_refresh=function(_,_,t,p,d)if t.seat==current.to then current.damage=current.damage+d.damage end;table.insert(z.damages,{to=t.seat,n=d.damage,chain=t.seat~=current.to})end
})
local play=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if p.general=="qc_flins" and canLight(p) and table.contains(self:getEnabledSkills(),light.name)then
  z.available=z.available+1
  local i=pick(p)
  if i then return {card={skill=light.name,subcards={i}},targets={}} end
 end
 local plan=play(self)
 if type(plan)~="table" or type(plan.card)~="number" or p.phase~=Player.Play or p.room.current~=p then return plan end
 local l=table.find(p.room.alive_players,function(t)return t~=p and t.general=="qc_flins" and lamp(t) and t:hasSkill(patrol.name)end)
 if not l or P.friend(p,l) then return plan end
 local c=card(plan.card)
 if c.suit~=card(lamp(l)).suit then return plan end
 z.exposed=z.exposed+1
 if table.contains(p:getCardIds("h"),plan.card) and #(plan.targets or {})==1 then
  local t=p.room:getPlayerById(plan.targets[1])
  for _,i in ipairs(self:getEnabledCards())do
   local alt=card(i)
   if t and alt.name==c.name and alt.suit~=c.suit and table.contains(p:getCardIds("h"),i) and p:canUseTo(alt,t)then
    plan.card=i;z.swaps=z.swaps+1;return plan
   end
  end
 end
 if p.hp<=1 and P.enemy(p,l) and (c.type==Card.TypeEquip or c.name=="lightning") then
  z.avoid=z.avoid+1;return ""
 end
 return plan
end
Q.flins={canLight=canLight,stats=function()return z end,place=place,lamp=lamp}
