local Q,P=MixedRules,PublicAI
local pair=Q.skill("navia_team","最佳搭档")
local truth=Q.skill("navia_truth","玫瑰回旋")
Q.general("navia","娜维娅","qun",3,true,{pair,truth})
local play,export=playMatch,olAIEvents
local z,last
function playMatch(...)
 z={teams={},checks={},eligible=0,phases=0,wanted=0,empty=0,kept=0,paid=0}
 last=nil
 return play(...)
end
function olAIEvents()
 local x=json.decode(export());x.navia=z;return json.encode(x)
end
local function card(id)return Fk:getCardById(id) end
local function same(a,b)
 local c=card(a).color
 return (c==Card.Red or c==Card.Black) and c==card(b).color
end
local function stamp(p,k)
 local e=p.room.logic:getCurrentEvent():findParent(k,true)
 return e and e.id or -1
end
-- Each chooser is passed exactly two private IDs. Friendly picks lean towards
-- leaving red when card values are close. No hidden information is exchanged.
local function pick(p,q,a,b,navia)
 local relation=P.score(p,q)
 local function value(i,j)
  local v=Q.cost(p,i)
  if card(i).trueName=="jink" and not table.find(p:getCardIds("h"),function(h)return card(h).trueName=="jink" end)then v=v+4 end
  if navia or relation<0 then
   if card(j).color==Card.Red then v=v+2.5 end
  elseif relation>0 and card(j).color==Card.Black then v=v+2.5 end
  return v
 end
 if value(b,a)>value(a,b)then return b,a end
 return a,b
end
pair:addEffect(fk.EventPhaseStart,{global=true,can_refresh=function(_,_,t,p)return t==p and p.general=="qc_navia" and p.phase==Player.Play end,on_refresh=function()z.phases=z.phases+1 end})
pair:addEffect("active",{
 card_num=0,target_num=1,card_filter=Util.FalseFunc,
 can_use=function(_,p)return not Q.invoked(p,pair.name)end,
 target_filter=function(_,p,to,sel)return #sel==0 and to~=p and not to.dead end,
 on_use=function(_,r,e)
  local p,t=e.from,e.tos[1]
  r:getNCards(4)
  local top,bot=r:getNCards(2),r:getNCards(2,"bottom")
  local a,x=P.scoped(p,pick,p,t,top[1],top[2],true)
  local b,y=P.scoped(t,pick,t,p,bot[1],bot[2],false)
  local h={phase=stamp(p,GameEvent.Phase),to=t.seat,a=a,b=b,x=x,y=y,match=same(x,y)}
  table.insert(z.teams,h);last=h
  -- The partner's unchosen card stays at the bottom. Place the other beneath it.
  r:moveCards({ids={a},to=p,toArea=Card.PlayerHand,moveReason=fk.ReasonJustMove,skillName=pair.name,moveVisible=false,proposer=p},
  {ids={b},to=t,toArea=Card.PlayerHand,moveReason=fk.ReasonJustMove,skillName=pair.name,moveVisible=false,proposer=t},
  {ids={x},toArea=Card.DrawPile,drawPilePosition=-1,moveReason=fk.ReasonJustMove,skillName=pair.name,moveVisible=false,proposer=p})
  h.bottom=r.draw_pile[#r.draw_pile]==x and r.draw_pile[#r.draw_pile-1]==y
 end
})
pair:addAI(Q.AI.newActiveStrategy{use_priority=3.1,think=function(_,ai)
 local p=ai.player
 if Q.invoked(p,pair.name)then return end
 local best,v=nil,-1000
 for _,t in ipairs(p.room:getOtherPlayers(p,false))do
  local rel=P.score(p,t)
  local u=-rel*5+(rel<0 and (5-t.hp+math.max(0,4-t:getHandcardNum())) or 0)
  if u>v then best,v=t,u end
 end
 if best and (v>=0 or (p:getHandcardNum()<=math.max(2,p.hp) and best.hp>1))then return {{},{best}},v>=0 and 7 or 2 end
end})
local function boon(t,d)
 local n=d.card.trueName
 return n=="ex_nihilo" or n=="god_salvation" or n=="amazing_grace" or (n=="iron_chain" and t.chained)
end
local function willing(p,t,d)
 if d.card.trueName=="nullification" then return false end
 if boon(t,d)then return P.score(p,t)>0 end
 return d.from~=p and (p==t or P.score(p,t)<0)
end
truth:addEffect(fk.TargetConfirmed,{
 can_trigger=function(_,_,t,p,d)
  return t and d.to==t and not p.dead and p:hasSkill(truth.name) and d.card:isCommonTrick() and d.card.trueName~="collateral" and d.card.trueName~="nullification" and d:isOnlyTarget(t) and not d:isNullified() and not Q.invoked(p,truth.name,Player.HistoryTurn)
 end,
 on_cost=function(self,ev,t,p,d)
  z.eligible=z.eligible+1
  if not P.scoped(p,willing,p,t,d)then return false end
  z.wanted=z.wanted+1
  local ids=Q.material(p,"h")
  if #ids==0 then z.empty=z.empty+1;return false end
  local n=d.card.trueName
  local urgent=t.hp<=1 and (n=="duel" or n=="fire_attack" or n=="savage_assault" or n=="archery_attack")
  local function value(id)
   local c=card(id)
   local v=Q.cost(p,id)
   if (c.trueName=="jink" or c.trueName=="slash" or c.name=="analeptic") and not table.find(ids,function(h)return h~=id and card(h).trueName==c.trueName end)then
    if c.trueName=="jink" or (c.trueName=="slash" and t==p and (n=="duel" or n=="savage_assault")) or (c.name=="analeptic" and p.hp<=2)then v=12 end
   end
   return v
  end
  local id=ids[1]
  for _,x in ipairs(ids)do if value(x)<value(id)then id=x end end
  local v=value(id)
  local cap=urgent and 8 or (#ids>=3 and 6 or 5)
  if #ids==1 and not urgent and not (t==p and (n=="snatch" or n=="dismantlement" or n=="fire_attack"))then cap=0 end
  if v>cap then z.kept=z.kept+1;return false end
  ev:setCostData(self,{id=id})
  return true
 end,
 on_use=function(self,ev,t,p,d)
  local r=p.room
  local id=ev:getCostData(self).id
  assert(table.contains(p:getCardIds("h"),id) and not p:prohibitDiscard(id))
  local mat=card(id).name
  r:throwCard({id},truth.name,p,p)
  z.paid=z.paid+1
  local ids=r:getNCards(2,"bottom")
  local a,b=ids[1],ids[2]
  local linked=last and ((a==last.x and b==last.y)or(a==last.y and b==last.x))or false
  local hit=same(a,b)
  table.insert(z.checks,{payment=id,mat=mat,turn=stamp(p,GameEvent.Turn),to=t.seat,src=d.from.seat,card=d.card.name,good=boon(t,d) or false,a=a,b=b,hit=hit,linked=linked,prior=last~=nil})
  last=nil
  r:moveCardTo(ids,Card.Processing,nil,fk.ReasonJustMove,truth.name,nil,true,p)
  if hit then d:setNullified(t)end
  local left=table.filter(ids,function(i)return r:getCardArea(i)==Card.Processing end)
  if #left>0 then r:moveCardTo(left,Card.DiscardPile,nil,fk.ReasonPutIntoDiscardPile,truth.name,nil,true,p)end
 end
})
