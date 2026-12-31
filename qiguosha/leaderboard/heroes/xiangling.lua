local Q,P=MixedRules,PublicAI
local feast=Q.skill("xl_wanmin","万民堂")
local extra=Q.skill("xl_second","再来一份")
Q.general("xiangling","香菱","shu",3,true,{feast,extra})
Q.nation.qc_xiangling="璃月"
local old,events=playMatch,olAIEvents
local z,tracked,current,holder
function playMatch(...)
 tracked={};current=nil;holder=nil
 z={plays=0,wanmin=0,virtual=0,physical=0,pick=0,rest=0,trail={},feasts={}}
 return old(...)
end
function olAIEvents()
 local a=json.decode(events())
 z.mismatch=0
 for id,v in pairs(tracked)do
  if not holder or not table.contains(holder:getCardIds("h"),id) then z.mismatch=z.mismatch+1 end
 end
 a.xiangling=z;return json.encode(a)
end
local used="xl_wanmin-phase"
local function own(p)return p and p.general=="qc_xiangling"end
local function clone(i)
 local c=Fk:cloneCard("amazing_grace");c:addSubcard(i);c.skillName=feast.name;return c
end
local function may(p)return p.phase==Player.Play and p:getMark(used)==0 and not p.dead and p:hasSkill(feast.name) and not p:isKongcheng()end
local function legal(p,i)return i and table.contains(p:getCardIds("h"),i) and p:canUse(clone(i)) end
local function use(p,i,t)
 if not may(p) or not legal(p,i) or not t or t.dead then return false end
 local c=clone(i)
 if not table.contains(c:getAvailableTargets(p),t) then return false end
 p.room:setPlayerMark(p,used,1);z.plays=z.plays+1
 p.room:useCard{from=p,card=c,tos={},extra_data={xl_first=t.id}}
 return true
end
feast:addEffect("active",{
 card_num=1,target_num=1,can_use=function(_,p)return may(p)end,
 card_filter=function(_,p,i,ids)return #ids==0 and legal(p,i)end,
 target_filter=function(_,p,t,sel,cards)return #sel==0 and cards[1] and table.contains(clone(cards[1]):getAvailableTargets(p),t) end,
 on_use=function(_,room,e)use(e.from,e.cards[1],e.tos[1])end
})
local ag=Fk:cloneCard("amazing_grace").skill
local action=ag.onAction
extra:addEffect(fk.CardUsing,{
 can_refresh=function(_,_,t,p,d)return t==p and own(p) and p:hasSkill(extra.name) and d.card.name=="amazing_grace" end,
 on_refresh=function(_,_,t,p,d)
  d.extra_data=d.extra_data or {};d.extra_data.xl_more=true
 end
})
local notify=Room.notifyMoveCards
local function leave(room,p,m,rec,id)
 local why=m.moveReason
 local ev=room.logic:getCurrentEvent()
 rec.reason=why;rec.skill=m.skillName or "";rec.dest=m.toArea
 if m.to then rec.target=m.to.seat end
 if m.proposer then rec.proposer=m.proposer.seat end
 if why==fk.ReasonUse or why==fk.ReasonResponse then
  local u=ev:findParent(why==fk.ReasonUse and GameEvent.UseCard or GameEvent.RespondCard)
  local c=u and u.data.card
  rec.as=c and c.name or ""
  if c and c:isVirtual() and table.contains(c.subcards or {},id)then
   rec.skill=table.concat(c.skillNames or {},",")
   return table.contains(c.skillNames or {},feast.name) and "refeast" or "convert"
  end
  return why==fk.ReasonUse and "use" or "respond"
 end
 if rec.skill=="phase_discard"then return "discard"end
 if p.dead then return "death"end
 if m.to and m.to~=p and m.toArea==Card.PlayerHand and why~=fk.ReasonGive then return "taken"end
 if why==fk.ReasonDiscard and m.proposer and m.proposer~=p then return "forced" end
 if why==fk.ReasonDiscard and m.skillName and m.skillName~="" and m.proposer==p then return "pay" end
 if why==fk.ReasonGive then return "give"end
 if why==fk.ReasonRecast then return "recast" end
 if why==fk.ReasonPindian then return "compare"end
 return "other"
end
-- The engine has committed these physical moves, but has not run AfterCardsMove triggers yet.
function Room:notifyMoveCards(ps,moves,eid)
 if eid and z then
  for _,m in ipairs(moves)do
   for _,mi in ipairs(m.moveInfo)do
    local id=mi.cardId
    if tracked[id] and own(m.from) and mi.fromArea==Card.PlayerHand and not(m.to==m.from and m.toArea==Card.PlayerHand)then
     local rec=tracked[id];tracked[id]=nil
     rec.exit=eid;rec.how=leave(self,m.from,m,rec,id)
    end
    if current and current.room==self and m.to==current.p and m.toArea==Card.PlayerHand and mi.fromArea==Card.Processing and (m.skillName==ag.name or m.skillName==extra.name) then
     local src=m.skillName==ag.name and "pick" or "rest"
     local rec={id=id,src=src,entry=eid,how="held",name=Fk:getCardById(id,true).name,seq=current.seq}
     assert(not tracked[id])
     table.insert(z.trail,rec);tracked[id]=rec
     z[src]=z[src]+1;current.stat[src]=current.stat[src]+1
    end
   end
  end
 end
 return notify(self,ps,moves,eid)
end
function ag:onAction(room,u,finished)
 local x=u.extra_data or {}
 if not x.xl_more or not own(u.from)then return action(self,room,u,finished)end
 local p=u.from;holder=p
 if not finished then
  if x.xl_first and table.contains(u.card.skillNames or {},feast.name) and table.find(u.tos,function(t)return t.id==x.xl_first end)then
   while u.tos[1].id~=x.xl_first do table.insert(u.tos,table.remove(u.tos,1))end
  end
  local typ=x.xl_first and "wanmin" or u.card:isVirtual() and "virtual" or "physical"
  local stat={kind=typ,first=u.tos[1].seat,order=table.map(u.tos,function(t)return t.seat end),pick=0,rest=0}
  z[typ]=z[typ]+1;table.insert(z.feasts,stat)
  current={p=p,room=room,seq=#z.feasts,stat=stat,parent=current}
  local orig=x.orig_cards
  if orig then
   x.orig_cards=table.simpleClone(orig);table.insertTable(x.orig_cards,room:getNCards(1))
  else x.orig_cards=room:getNCards(#u.tos+1) end
  stat.shown=#x.orig_cards
  action(self,room,u,finished);x.orig_cards=orig
 else
  local stat=current.stat;stat.taken=#x.AGResult
  local ids=table.filter(x.AGFilled or {},function(i)return room:getCardArea(i)==Card.Processing end)
  stat.remainder=#ids
  if #ids>0 and not p.dead then
   room:moveCards{ids=ids,to=p,toArea=Card.PlayerHand,moveReason=fk.ReasonPrey,skillName=extra.name,moveVisible=true,proposer=p}
  end
  stat.finished=true
  current=current.parent
  return action(self,room,u,finished)
 end
end
local function value(p,id)
 local c=Fk:getCardById(id)
 local v=Q.cost(p,id)
 if c.name=="jink" and not table.find(p:getCardIds("h"),function(i)return Fk:getCardById(i).name=="jink"end)then v=p.hp<=2 and 16 or 10 end
 if c.name=="ex_nihilo"then v=18 end
 if c.type==Card.TypeEquip and #p:getEquipments(c.sub_type)==0 then v=v+3 end
 return v
end
local function pick(p,a,b)return value(p,a)>=value(p,b) and a or b end
-- The headless engine falls back to random AG picks. Use the same public-card policy for every seat here.
local ask=Room.askToAG
local function chooseAG(p,ids)
 local best=ids[1]
 for i=2,#ids do best=pick(p,best,ids[i])end
 return best
end
function Room:askToAG(p,params)
 if params.skill_name==ag.name and #params.id_list>1 and not params.cancelable then
  return P.scoped(p,chooseAG,p,params.id_list)
 end
 return ask(self,p,params)
end
local function decide(p)
 local id,cost
 for _,i in ipairs(p:getCardIds("h"))do
  local c=Fk:getCardById(i);local v=Q.cost(p,i)
  if c.name=="amazing_grace"then v=99 end
  if c.name=="analeptic" and p.hp<=2 then v=15 end
  if c.type==Card.TypeEquip and #p:getEquipments(c.sub_type)==0 then v=v+2 end
  if (not cost or v<cost) and legal(p,i) then id,cost=i,v end
 end
 if not id then return end
 local order=clone(id):getAvailableTargets(p)
 p.room:sortByAction(order)
 local n=#order;if n<2 then return end
 local best,bv
 for i,t in ipairs(order) do
  local score=0
  for j=0,n-1 do
   local x=order[(i-1+j)%n+1];local v=P.score(p,x)
   local w=x==p and 5 or v<0 and 2.2 or v>0 and -2 or 0
   if x.hp<=2 or x:isKongcheng() then w=w*1.35 end
   score=score+w*(n-1-j)/(n-1)
  end
  if not best or score>bv then best,bv=t,score end
 end
 if cost<=9 then return id,best end
end
local prior=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if own(p) and p.phase==Player.Play then
  for _,id in ipairs(self:getEnabledCards())do
   local c=Fk:getCardById(id)
   if c.name=="amazing_grace" and p:canUse(c)then return {card=id,targets={}}end
  end
 end
 if own(p) and may(p) and table.contains(self:getEnabledSkills(),feast.name)then
  local i,t=decide(p)
  if i then return {card={skill=feast.name,subcards={i}},targets={t.id}} end
 end
 return prior(self)
end
Q.xl={use=use,decide=decide,may=may,pick=pick}
