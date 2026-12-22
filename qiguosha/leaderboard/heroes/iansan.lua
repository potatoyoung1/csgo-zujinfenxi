local Q,P=MixedRules,PublicAI
local train=Q.skill("iansan_train","极限训练",{Skill.Compulsory})
local force=Q.skill("iansan_execute","强势执行")
Q.general("iansan","伊安珊","shu",4,true,{train,force})
local play,output=playMatch,olAIEvents
local z,pending,trainee,active,phase
local function own(p)return p and p.general=="qc_iansan"end
function playMatch(...)
 z={choices=0,finishes=0,calls={},lessons={}}
 pending={};trainee={};active={};phase={}
 return play(...)
end
function olAIEvents()
 local a=json.decode(output());a.iansan=z;return json.encode(a)
end
local function choose(p)
 local best,score,kind=nil,0
 for _,t in ipairs(p.room:getOtherPlayers(p,false))do
  local v,h=P.score(p,t),t:getHandcardNum()
  local skip=t:hasDelayedTrick("indulgence")
  local u,k=0,""
  if v>0 and (skip or h<=1)then
   u=skip and 10 or h==0 and 7 or 2.5
   k=skip and "indulgence" or "low"
  elseif v<0 and h>=3 and not skip then
   u=math.min(8,h+1);k="support"
  end
  if not t.faceup then u=u*.45 end
  if not pending[t.id] and u>score then best,score,kind=t,u,k end
 end
 return best,kind
end
local function payCard(p,t,k)

 local dodge=0
 for _,id in ipairs(p:getCardIds("h")) do if Fk:getCardById(id).name=="jink" then dodge=dodge+1 end end
 local best,value=nil,math.huge
 for _,id in ipairs(p:getCardIds("h"))do
  local c=Fk:getCardById(id)
  if not p:prohibitDiscard(id) and c.name~="peach" and c.name~="analeptic" and c.name~="nullification" and (c.name~="jink" or dodge>1) then
   local v=c.name=="jink" and 5 or Q.cost(p,id)
   if v<value then best,value=id,v end
  end
 end
 return best
end
local function enroll(p,t,k,pay,reduce)
 if not pay or p.dead or not t or t.dead or p==t or pending[t.id] or not table.contains(p:getCardIds("h"),pay) or p:prohibitDiscard(pay)then return end
 local a={from=p.seat,to=t.seat,hand=t:getHandcardNum(),kind=k,started=false,ended=false,draw=false}
 a.reduce=reduce==true
 if pay then
  assert(table.contains(p:getCardIds("h"),pay) and not p:prohibitDiscard(pay))
  a.paid=Fk:getCardById(pay).name
  p.room:throwCard({pay},force.name,p,p)
  assert(not table.contains(p:getCardIds("h"),pay))
 end
 table.insert(z.calls,a)
 pending[t.id]=a
end
force:addEffect(fk.EventPhaseStart,{
 can_trigger=function(_,_,t,p)return t==p and p.phase==Player.Finish and own(p) and p:hasSkill(force.name)and not p:isKongcheng()end,
 on_cost=function(self,ev,t,p)
  z.finishes=z.finishes+1
  local to,k=P.scoped(p,choose,p)
  if to then
   local id=P.scoped(p,payCard,p,to,k)
   if id then ev:setCostData(self,{target=to,kind=k,id=id,reduce=k~="support"});return true end
  end
 end,
 on_use=function(self,ev,t,p)
  local d=ev:getCostData(self);enroll(p,d.target,d.kind,d.id,d.reduce)
 end
})
force:addEffect(fk.TurnStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p and pending[p.id]~=nil end,
 on_refresh=function(_,_,t,p)
  local a=pending[p.id];pending[p.id]=nil;trainee[p.id]=a;a.started=true
  if not p:hasSkill(train.name,true,true)then
   p.room:handleAddLoseSkills(p,train.name,nil,false,true);a.granted=true
  end
 end
})
local function eligible(p)
 return (own(p) or trainee[p.id]~=nil) and p:hasSkill(train.name)
end
local function record(p)
 local a=active[p.id]
 if a then return a end
 local student=trainee[p.id]
 a={to=p.seat,forced=student~=nil,kind=student and student.kind or "self",cost=0,draw=0,plays=0,groups=0,used=0,repeatGroups=0,hitPhases=0}
 table.insert(z.lessons,a);active[p.id]=a
 return a
end
force:addEffect(fk.DrawNCards,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and trainee[p.id]~=nil and d.n>0 end,
 on_refresh=function(_,_,t,p,d)
  local a=record(p)
  trainee[p.id].draw=true
  local entry=trainee[p.id]
  if not entry.reduce then
   entry.waived=(entry.waived or 0)+1
   a.waived=(a.waived or 0)+1
  else
   a.cost=a.cost+1;d.n=d.n-1
  end
 end
})
train:addEffect(fk.EventPhaseStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p and p.phase==Player.Play and eligible(p) end,
 on_refresh=function(_,_,t,p)
  local a=record(p);a.plays=a.plays+1
  phase[p.id]={[Card.TypeBasic]=0,[Card.TypeTrick]=0,[Card.TypeEquip]=0,groups=0}
 end
})
train:addEffect(fk.CardUsing,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and p.phase==Player.Play and phase[p.id] and d.card and eligible(p) end,
 on_refresh=function(_,_,t,p,d)
  local k=d.card.type;local counts=phase[p.id]
  if counts[k]==nil then return end
  local a=active[p.id];a.used=a.used+1;counts[k]=counts[k]+1
  if math.min(counts[Card.TypeBasic],counts[Card.TypeTrick],counts[Card.TypeEquip])>0 then
   for _,typ in ipairs({Card.TypeBasic,Card.TypeTrick,Card.TypeEquip}) do counts[typ]=counts[typ]-1 end
   d.extra_data=d.extra_data or {};d.extra_data.qc_iansan_complete=p.id
  end
 end
})
train:addEffect(fk.CardUseFinished,{
 global=true,can_refresh=function(_,_,t,p,d)
  return t==p and phase[p.id] and d.extra_data and d.extra_data.qc_iansan_complete==p.id and not p.dead and eligible(p)
 end,
 on_refresh=function(_,_,t,p,d)
  d.extra_data.qc_iansan_complete=nil
  local a=active[p.id];local h=phase[p.id]
  h.groups=h.groups+1;a.groups=a.groups+1
  if h.groups>1 then a.repeatGroups=a.repeatGroups+1 else a.hitPhases=a.hitPhases+1 end
  a.draw=a.draw+#p:drawCards(2,train.name)
 end
})
train:addEffect(fk.EventPhaseEnd,{
 global=true,can_refresh=function(_,_,t,p)return t==p and p.phase==Player.Play and phase[p.id]~=nil end,
 on_refresh=function(_,_,t,p)phase[p.id]=nil end
})
force:addEffect(fk.TurnEnd,{
 global=true,can_refresh=function(_,_,t,p)return t==p and (trainee[p.id] or active[p.id])~=nil end,
 on_refresh=function(_,_,t,p)
  local a=trainee[p.id];trainee[p.id]=nil;active[p.id]=nil;phase[p.id]=nil
  if a then
   a.ended=true
   if a.granted then p.room:handleAddLoseSkills(p,"-"..train.name,nil,false,true)end
  end
 end
})
Q.iansan={payCard=payCard,enroll=enroll,train=train.name,stats=function()return z end}
