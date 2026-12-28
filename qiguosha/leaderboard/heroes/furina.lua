local Q,P=MixedRules,PublicAI
local salon=Q.skill("furina_salon","孤心沙龙")
local cheer=Q.skill("furina_cheer","万众狂欢")
local wake=Q.skill("furina_wake","水的女儿",{Skill.Wake})
local ode=Q.skill("furina_ode","众水的颂诗")
Q.general("furina","芙宁娜","wu",3,true,{salon,cheer,wake,ode})
Q.nation.qc_furina="枫丹"
local meter="furina_mood"
local aw="furina_aw"
local light="furina_light"
local sr="furina_salon-round"
local er="furina_echo-round"
local prev,export=playMatch,olAIEvents
local z,active
function playMatch(...)
 active=nil
 z={prompts=0,recorded=0,offTurn=0,offTurnChosen=0,dyings=0,short=0,awAtZero=0,awNegative=0,awLast=0,awSelfSave=0,loss=0,heal=0,ode=0,odeProc=0,peak=0,wake=0,awRound=0,awHeal=0,black=0,white=0,preBlack=0,preWhite=0,selfHeal=0,invite=0,accept=0,decline=0,selfEcho=0,others=0,fromSelf=0,aoe=0,damage=0,aoeDmg=0,hp=0,draw=0,friendDmg=0,enemyDmg=0,otherDmg=0,plays={},salons={}}
 return prev(...)
end
function olAIEvents()local a=json.decode(export());a.furina=z;return json.encode(a)end
local function round(p)return p.room:getBanner("RoundCount") or 0 end
local function gain(p,k)
 local n=p:getMark(meter)
 if n<5 then p.room:setPlayerMark(p,meter,n+1);z[k]=z[k]+1;z.peak=math.max(z.peak,n+1) end
end
local function team(p,t)
 if p==t then return 1 end
 if p.role=="renegade" or t.role=="renegade" then return 0 end
 return ((p.role=="rebel")== (t.role=="rebel")) and 1 or -1
end
cheer:addEffect(fk.HpChanged,{
 can_refresh=function(_,_,t,p,d)return p:hasSkill(cheer.name) and not p.dead and d.num~=0 end,
 on_refresh=function(_,_,t,p,d)
  local k=d.num<0 and "loss" or (d.recoverEvent and "heal")
  if k then
   local mark="furina_"..k.."-turn"
   if t==p and d.num<0 and p.hp<=0 then
    z.awLastPending=(p:getMark(aw)==0 and p:getMark(mark)==0 and p:getMark(meter)==4)
   end
   if p:getMark(mark)==0 then p.room:setPlayerMark(p,mark,1);gain(p,k) end
  end
 end
})
wake:addEffect(fk.EnterDying,{
 priority=10,
 can_refresh=function(_,_,t,p)return t==p and p:hasSkill(wake.name) end,
 on_refresh=function(_,_,t,p)
  z.dyings=z.dyings+1
  if p:getMark(aw)==0 and p:getMark(meter)<5 then z.short=z.short+1 end
 end,
 can_trigger=function(_,_,t,p)return t==p and p.dying and p.hp<1 and p:hasSkill(wake.name) and p:getMark(aw)==0 and p:getMark(meter)==5 end,
 on_cost=Util.TrueFunc,
 on_use=function(_,_,_,p)
  z.wake=z.wake+1;z.awRound=round(p);assert(z.wake==1)
  p.room:setPlayerMark(p,aw,1);p.room:setPlayerMark(p,meter,0)
  local before=p.hp
  assert(before<=0)
  if before==0 then z.awAtZero=1 else z.awNegative=1 end
  z.awLast=z.awLastPending and 1 or 0
  Q.heal(p,p,wake.name);z.awHeal=math.max(0,p.hp-before)
  if p.hp>0 then z.awSelfSave=1 end
 end
})
local function chooseSalon(p,t)
 local any=p:getMark(aw)==1
 if (any or p:getMark(light)==0) and p~=t and P.enemy(p,t) and p.hp>1 and
   (p.hp>=3 or t.hp==1 or (p.hp==2 and (p:getMark(meter)>=4 or #p.room.alive_players==2 and t.hp<=2))) then return "black" end
 if (any or p:getMark(light)==1) and t:isWounded() and (t==p or P.friend(p,t)) then
  local id=Q.material(p,"h")[1]
  if id and (Q.cost(p,id)<15 or t.hp<=1) and (p==t or p.hp>1 or t.hp==1) then return "white",id end
 end
end
salon:addEffect(fk.EventPhaseStart,{
 can_trigger=function(_,_,t,p)return t and not t.dead and t.phase==Player.Finish and p:hasSkill(salon.name) and p:getMark(sr)==0 end,
 on_cost=function(self,e,t,p)
  local k,id=chooseSalon(p,t)
  if not k then return false end
  e:setCostData(self,{k=k,id=id});return true
 end,
 on_use=function(self,e,t,p)
  local r=p.room;local x=e:getCostData(self);local k=x.k
  assert(p:getMark(sr)==0)
  r:setPlayerMark(p,sr,1)
  if p:getMark(aw)==0 then
   assert((p:getMark(light)==0)==(k=="black"))
   r:setPlayerMark(p,light,k=="black" and 1 or 0)
   if k=="black" then z.preBlack=z.preBlack+1 else z.preWhite=z.preWhite+1 end
  end
  z[k]=z[k]+1;table.insert(z.salons,{round(p),k,t.seat,p:getMark(aw)})
  if k=="black" then
   assert(t~=p);r:loseHp(p,1,salon.name);if not t.dead then r:loseHp(t,1,salon.name)end
  else
   r:throwCard({x.id},salon.name,p,p)
   if t==p then z.selfHeal=z.selfHeal+1 end
   Q.heal(t,p,salon.name)
  end
 end
})
local function isLord(p)return p.role=="lord" and #p.room.players>2 and p:hasSkill(ode.name) end
local function fontaine(p)return Q.nation[p.general]=="枫丹" end
local function area(n)return n=="archery_attack" or n=="savage_assault" end
local function clone(n)local c=Fk:cloneCard(n);c.skillName=cheer.name;return c end
local function proposal(q,n)
 local c=clone(n)
 local a=c:getAvailableTargets(q)
 if #a==0 then return end
 if n=="ex_nihilo" then return a,10 end
 if n=="peach" then return a,q.hp==1 and 12 or 8 end
 if area(n) then
  if not Coach90.area(q,c) then return end
  return a,7
 end
 if n=="god_salvation" then
  local v=0
  for _,t in ipairs(a)do if t:isWounded() then v=v+(P.friend(q,t) and 1 or P.enemy(q,t) and -1 or 0) end end
  if v>0 then return a,5+v end
  return
 end
 if n=="amazing_grace" then
  local v=0
  for _,t in ipairs(a)do v=v+(P.friend(q,t) and 1 or P.enemy(q,t) and -1 or 0) end
  if v>0 then return a,4 end
  return
 end
 if n=="analeptic" then return a,1 end
 if n=="nullification" or n=="jink" then return end
 local best,val=nil,-1e9
 for _,t in ipairs(a)do
  local good=P.enemy(q,t) and not Coach90.blocked(q,t,c)
  if c.trueName=="slash" and n~="slash" then good=good and Coach90.chain(q,t,1) end
  if n=="iron_chain" then good=good and not t.chained or P.friend(q,t) and t.chained end
  if n=="fire_attack" and q:isKongcheng() then good=false end
  if n=="duel" and q:getHandcardNum()+1<t:getHandcardNum() and t.hp>1 then good=false end
  if good then
   local v=P.priority(q,t)
   if v>val then
    if n=="collateral" then
     for _,b in ipairs(q.room.alive_players)do
      if t~=b and P.enemy(q,b) and c:getSkill(q):targetFilter(q,b,{t},{},c,{})then best={t,b};val=v;break end
     end
    else best={t};val=v end
   end
  end
 end
 if best then
  local t=best[1]
  if n=="iron_chain" then return best,2 end
  if n=="snatch" then return best,7 end
  if n=="dismantlement" or n=="collateral" then return best,5 end
  return best,4+(t.hp==1 and 4 or 0)+(t:isKongcheng() and 2 or 0)
 end
end
-- Only the turn owner's actual uses, including self-rescue and saving another player.
local history="furina_history-turn"
local prompted="furina_prompted-phase"
local function eligible(c)
 return c and (c.type==Card.TypeBasic or c:isCommonTrick())
  and c.trueName~="jink" and c.trueName~="nullification"
end
cheer:addEffect(fk.CardUsing,{
 can_refresh=function(_,_,t,p,d)
  return p:hasSkill(cheer.name) and not p.dead and t and t==p.room.current and d.from==t and eligible(d.card)
    and not (active and (active.use==d or active.card==d.card))
    and not table.contains(d.card.skillNames or {},cheer.name)
 end,
 on_refresh=function(_,_,t,p,d)
  local n=d.card.name
  for _,x in ipairs(p:getTableMark(history))do
   if x.id==t.id and x.name==n then return end
  end
  p.room:addTableMark(p,history,{id=t.id,seat=t.seat,name=n})
  z.recorded=z.recorded+1
  if t~=p.room.current then z.offTurn=z.offTurn+1 end
 end
})
-- The turn owner cannot replay their own card, even after awakening.
local function choices(p,q)
 local a,seen={},{}
 if q==p.room.current or q.dead or q.hp<=0 or (p==q and p:getMark(aw)==0) then return a end
 for _,x in ipairs(p:getTableMark(history))do
  if x.id==p.room.current.id and x.id~=q.id and not seen[x.name] then
   seen[x.name]=true
   local c=clone(x.name)
   if (c.trueName~="analeptic" or (q.drank or 0)==0) and #c:getAvailableTargets(q)>0 then
    table.insert(a,x)
   end
  end
 end
 return a
end
local function value(p,q,n)
 if q==p then
  local _,v=proposal(q,n)
  return v or 0
 end
 if n=="ex_nihilo" then return 9 end
 if n=="peach" then return q.hp==1 and 11 or 7 end
 if n=="analeptic" then return 1 end
 local c=clone(n)
 if area(n) then
  local v=0
  for _,t in ipairs(c:getAvailableTargets(q))do
   if t~=q and Coach90.armor(t)~="vine" then
    v=v+(P.enemy(p,t) and 1 or P.friend(p,t) and (t.hp==1 and -4 or -1.3) or 0)
   end
  end
  return v>0 and 6 or 0
 end
 if n=="god_salvation" or n=="amazing_grace" then return 3 end
 local best=0
 for _,t in ipairs(c:getAvailableTargets(q))do
  if P.enemy(p,t) and not Coach90.blocked(q,t,c) then
   local v=(n=="snatch" and 7 or n=="iron_chain" and 2 or 4)+(t.hp==1 and 4 or 0)+(t:isKongcheng() and 2 or 0)
   best=math.max(best,v)
  end
 end
 return best
end
local function bestCard(p,q,list)
 local best,score=nil,-1
 for _,x in ipairs(list)do
  local v=value(p,q,x.name)
  if v>score then best=x;score=v end
 end
 return best,score
end
local function invite(p)
 local pick,score=nil,-1
 for _,q in ipairs(p.room.alive_players)do
  if q==p or P.friend(p,q) then
   local _,v=bestCard(p,q,choices(p,q))
   if v>0 then
    v=v+(q==p and 0.5 or isLord(p) and fontaine(q) and 1.2 or 0)
    if v>score then pick=q;score=v end
   end
  end
 end
 local min=3
 if p:getMark(aw)==0 and p:getMark(meter)>=4 then min=p:isWounded() and 9 or 7 end
 if pick and score>=min then return pick end
end
cheer:addEffect(fk.EventPhaseStart,{
 -- Salon has priority 1. Check points, history and legal targets after it.
 priority=0,
 can_trigger=function(_,_,t,p)
  if not t or t.dead or t.phase~=Player.Finish or t~=p.room.current or p.dead or p.hp<=0 or
    not p:hasSkill(cheer.name) or p:getMark(er)~=0 or p:getMark(prompted)~=0 or p:getMark(meter)<3 then return false end
  for _,q in ipairs(p.room.alive_players)do if #choices(p,q)>0 then return true end end
  return false
 end,
 on_cost=function(self,e,t,p)
  p.room:setPlayerMark(p,prompted,1);z.prompts=z.prompts+1
  local q=invite(p)
  if not q then return false end
  e:setCostData(self,{q=q});return true
 end,
 on_use=function(self,e,t,p)
  local q=e:getCostData(self).q;local r=p.room
  local list=choices(p,q)
  assert(#list>0 and p:getMark(er)==0 and p:getMark(meter)>=3 and t.phase==Player.Finish)
  local paidFrom=p:getMark(meter)
  r:setPlayerMark(p,er,1);r:setPlayerMark(p,meter,paidFrom-3)
  z.invite=z.invite+1
  local x=assert(bestCard(p,q,list))
  assert(x.id==t.id and x.id~=q.id and (q~=p or p:getMark(aw)==1))
  local n=x.name
  local a={round=round(p),actor=x.seat,turnOwner=t.seat,invited=q.seat,name=n,options=#list,
    before=paidFrom,after=p:getMark(meter),accepted=false,aw=p:getMark(aw)}
  table.insert(z.plays,a)
  if x.id~=t.id then z.offTurnChosen=z.offTurnChosen+1 end
  local tos=proposal(q,n)
  if not tos then z.decline=z.decline+1;return end
  a.accepted=true;z.accept=z.accept+1
  if x.id==p.id then z.fromSelf=z.fromSelf+1 end
  if q==p then z.selfEcho=z.selfEcho+1 else z.others=z.others+1 end
  if area(n)then z.aoe=z.aoe+1 end
  local c=clone(n);active={from=q,owner=p,card=c,play=a}
  r:useCard{from=q,tos=tos,card=c,extraUse=true}
  active=nil
 end
})

ode:addEffect(fk.PreCardUse,{
 global=true,
 can_refresh=function(_,_,t,p,d)return active and p==t and t==active.from and d.card==active.card end,
 on_refresh=function(_,_,t,p,d)active.use=d end
})
ode:addEffect(fk.CardUsing,{
 global=true,
 can_refresh=function(_,_,t,p,d)return active and p==t and t==active.from and (d==active.use or d.card==active.card) end,
 on_refresh=function(_,_,t,p,d)
  active.play.used=true
  if d.card~=active.card then active.play.changed=d.card.name;active.card=d.card end
 end
})
ode:addEffect(fk.CardUseFinished,{
 global=true,
 can_refresh=function(_,_,t,p,d)
  return active and p==active.owner and active.play.used and active.from==t and d.card==active.card and t~=p and fontaine(t) and isLord(p) and not p.dead
 end,
 on_refresh=function(_,_,t,p,d)z.odeProc=z.odeProc+1;gain(p,"ode") end
})
salon:addEffect(fk.HpChanged,{
 global=true,
 can_refresh=function(_,_,t,p,d)
  return active and p==active.owner and (d.damageEvent and d.damageEvent.card==active.card or d.recoverEvent and d.recoverEvent.card==active.card)
 end,
 on_refresh=function(_,_,t,p,d)
  if d.num<0 then
   local k=team(p,t);local field=k==1 and "friendDmg" or k==-1 and "enemyDmg" or "otherDmg"
   z[field]=z[field]-d.num;z.damage=z.damage-d.num
   if area(active.play.name) then z.aoeDmg=z.aoeDmg-d.num end
  else z.hp=z.hp+d.num end
 end
})
cheer:addEffect(fk.AfterCardsMove,{
 global=true,
 can_refresh=function(_,_,_,p,m)return active and p==active.owner and active.play.name=="ex_nihilo" end,
 on_refresh=function(_,_,_,p,m)
  for _,v in ipairs(m)do
   if v.to==active.from and v.toArea==Card.PlayerHand and v.moveReason==fk.ReasonDraw and v.skillName=="ex_nihilo_skill" then z.draw=z.draw+#v.moveInfo end
  end
 end
})

