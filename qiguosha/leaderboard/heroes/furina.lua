local Q,P=MixedRules,PublicAI
local salon=Q.skill("furina_salon","孤心沙龙")
local cheer=Q.skill("furina_cheer","万众狂欢",{Skill.Compulsory})
local stage=Q.skill("furina_stage","世界皆舞台")
local wake=Q.skill("furina_wake","水的女儿",{Skill.Wake})
local ode=Q.skill("furina_ode","众水的颂诗")
Q.general("furina","芙宁娜","wu",3,true,{salon,cheer,stage,wake,ode})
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
 z={dyings=0,short=0,awAtZero=0,awNegative=0,awLast=0,awSelfSave=0,loss=0,heal=0,ode=0,odeProc=0,peak=0,wake=0,awRound=0,awHeal=0,black=0,white=0,preBlack=0,preWhite=0,selfHeal=0,invite=0,accept=0,decline=0,selfEcho=0,others=0,fromSelf=0,aoe=0,damage=0,aoeDmg=0,hp=0,draw=0,friendDmg=0,enemyDmg=0,otherDmg=0,plays={},salons={}}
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
local function clone(n)local c=Fk:cloneCard(n);c.skillName=stage.name;return c end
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
 if n=="analeptic" or n=="nullification" or n=="jink" then return end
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
local function invite(p,actor,n)
 if n=="jink" or n=="nullification" or n=="analeptic" then return end
 local pick,score=nil,-1e9
 for _,q in ipairs(p.room.alive_players)do
  if q~=actor and (p~=q or p:getMark(aw)==1) and (p==q or P.friend(p,q)) then
   local c=clone(n);local a=c:getAvailableTargets(q)
   if #a>0 then
    local v=0
    if q==p then
     local targets,value=proposal(p,n)
     v=value or 0
    elseif n=="ex_nihilo" then v=9
    elseif n=="peach" then v=q.hp==1 and 11 or 7
    elseif area(n) then v=Coach90.area(p,c) and 6 or 0
    elseif n=="god_salvation" or n=="amazing_grace" then v=3
    else
     for _,t in ipairs(a)do
      if P.enemy(p,t) and not Coach90.blocked(q,t,c) then
       v=math.max(v,(n=="snatch" and 7 or n=="iron_chain" and 2 or 4)+(t.hp==1 and 4 or 0)+(t:isKongcheng() and 2 or 0))
      end
     end
    end
    if v>0 then
     v=v+(q==p and 0.5 or isLord(p) and fontaine(q) and 1.2 or 0)
     if v>score then pick=q;score=v end
    end
   end
  end
 end
 local min=3
 if p:getMark(aw)==0 and p:getMark(meter)>=4 then min=p:isWounded() and 9 or 7 end
 if pick and score>=min then return pick end
end
stage:addEffect(fk.CardUseFinished,{
 can_trigger=function(_,_,t,p,d)
  return t and d.from==t and t.phase==Player.Play and p.room.current==t and p:hasSkill(stage.name) and
    p:getMark(er)==0 and p:getMark(meter)>=3 and d.card and (d.card.type==Card.TypeBasic or d.card:isCommonTrick()) and not d.responseToEvent
 end,
 on_cost=function(self,e,t,p,d)
  local q=invite(p,t,d.card.name)
  if not q then return false end
  e:setCostData(self,{q=q});return true
 end,
 on_use=function(self,e,t,p,d)
  local q=e:getCostData(self).q;local r=p.room;local n=d.card.name
  assert(t~=q and (p~=q or p:getMark(aw)==1) and not q.dead and p:getMark(er)==0 and p:getMark(meter)>=3)
  r:setPlayerMark(p,er,1);r:setPlayerMark(p,meter,p:getMark(meter)-3)
  z.invite=z.invite+1
  local a={round=round(p),actor=t.seat,invited=q.seat,name=n,accepted=false,aw=p:getMark(aw)}
  table.insert(z.plays,a)
  local tos=proposal(q,n)
  if not tos then z.decline=z.decline+1;return end
  a.accepted=true;z.accept=z.accept+1
  if t==p then z.fromSelf=z.fromSelf+1 end
  if q==p then z.selfEcho=z.selfEcho+1 else z.others=z.others+1 end
  if area(n)then z.aoe=z.aoe+1 end
  local c=clone(n);active={from=q,owner=p,card=c,play=a}
  r:useCard{from=q,tos=tos,card=c}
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
stage:addEffect(fk.HpChanged,{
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
stage:addEffect(fk.AfterCardsMove,{
 global=true,
 can_refresh=function(_,_,_,p,m)return active and p==active.owner and active.play.name=="ex_nihilo" end,
 on_refresh=function(_,_,_,p,m)
  for _,v in ipairs(m)do
   if v.to==active.from and v.toArea==Card.PlayerHand and v.moveReason==fk.ReasonDraw and v.skillName=="ex_nihilo_skill" then z.draw=z.draw+#v.moveInfo end
  end
 end
})

