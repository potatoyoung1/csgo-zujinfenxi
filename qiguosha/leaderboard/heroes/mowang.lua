local Q,P=MixedRules,PublicAI
local take=Q.skill("mw_take","断流")
local change=Q.skill("mw_convert","邪眼解放·雷杀")
local burst=Q.skill("mw_release","邪眼解放")
Q.general("mowang","魔王武装","qun",3,false,{take,change,burst})
Q.nation.qc_mowang="至冬"
local open="mw_release-phase"
local old,events=playMatch,olAIEvents
local z
local function own(p)return p and p.general=="qc_mowang" end
local function inc(k,n)z[k]=(z[k] or 0)+(n or 1)end
function playMatch(...)
 z={take=0,paid=0,convert=0,thunder=0,damage=0,free=0,far=0,attacks=0,phases=0,rounds={},bursts={}}
 return old(...)
end
function olAIEvents()local a=json.decode(events());a.mowang=z;return json.encode(a)end
local function physical(p,c)
 return c and c.name=="jink" and not c:isVirtual() and c.id>0 and Fk:getCardById(c.id,true).name=="jink" and p.room:getCardArea(c.id)==Card.Processing
end
for _,timing in ipairs({fk.CardUseFinished,fk.CardRespondFinished}) do
 take:addEffect(timing,{
  can_trigger=function(_,_,t,p,d)
   return t and t~=p and p:hasSkill(take.name) and not p.dead and physical(p,d.card)
  end,
  on_cost=Util.TrueFunc,
  on_use=function(_,_,t,p,d)
   if not physical(p,d.card) then return end
   p.room:obtainCard(p,d.card.id,true,fk.ReasonJustMove,p,take.name)
   if own(p) then
    inc("take");inc(timing==fk.CardUseFinished and "uses" or "responses")
    inc(p.room.current==p and "inTurn" or "outTurn")
    table.insert(z.rounds,p.room:getBanner("RoundCount") or 0)
   end
  end
 })
end
local function card(i)return Fk:getCardById(i)end
local function valid(p,i)return table.contains(p:getCardIds("h"),i) and card(i).name=="jink" end
local function convert(p,i)
 if not valid(p,i) then return end
 local c=Fk:cloneCard("thunder__slash");c:addSubcard(i);c.skillName=change.name;return c
end
change:addEffect("viewas",{
 pattern="slash",
 card_filter=function(_,p,i,sel)return #sel==0 and valid(p,i)end,
 view_as=function(_,p,ids)if #ids==1 then return convert(p,ids[1]) end end,
 enabled_at_play=function(_,p)return table.find(p:getCardIds("h"),function(i)return valid(p,i)end)~=nil end,
 enabled_at_response=function(_,p,response)return not response end
})
local function canPay(p)
 return not p.dead and p.hp>1 and p.phase==Player.Play and p.room.current==p and p:hasSkill(burst.name) and p:getMark(open)==0
end
local function active(p,c)
 return c and c.name=="thunder__slash" and p.phase==Player.Play and p.room.current==p and p:getMark(open)>0
end
local function release(p)
 if not canPay(p)then return false end
 p.room:setPlayerMark(p,open,1)
 if own(p)then inc("paid");table.insert(z.bursts,{hp=p.hp,n=0,dmg=0})end
 p.room:loseHp(p,1,burst.name)
 return true
end
local seen="qc_mw_seen-phase"
local function hit(p,t)return table.contains(p:getTableMark(seen),t.id) end
burst:addEffect("prohibit",{
 is_prohibited=function(_,p,t,c)return own(p) and t and active(p,c) and hit(p,t) or false end,
})
burst:addEffect("active",{
 card_num=0,target_num=0,card_filter=Util.FalseFunc,can_use=function(_,p)return canPay(p)end,
 on_use=function(_,room,e)release(e.from)end,
})
burst:addEffect("targetmod",{
 bypass_distances=function(_,p,_,c)return active(p,c)end,
 bypass_times=function(_,p,_,scope,c)return scope==Player.HistoryPhase and active(p,c)end,
})
burst:addEffect(fk.EventPhaseStart,{
 global=true,can_refresh=function(_,_,t,p)return p==t and own(p)and p.phase==Player.Play end,
 on_refresh=function()inc("phases")end,
})
burst:addEffect(fk.CardUsing,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and own(p) and d.card.trueName=="slash"end,
 on_refresh=function(_,_,t,p,d)
  inc("attacks")
  if p.phase==Player.Play and p.room.current==p then
   for _,to in ipairs(d.tos or {})do
    if active(p,d.card) then
     assert(not hit(p,to),"repeated target")
     inc("checked")
    end
    if not hit(p,to) then p.room:addTableMark(p,seen,to.id)end
   end
  end
  if d.card.name~="thunder__slash" then return end
  inc("thunder")
  if table.contains(d.card.skillNames or {},change.name) then inc("convert")end
  if active(p,d.card) then
   inc("free");local b=z.bursts[#z.bursts];b.n=b.n+1
   if d.tos[1] and not p:inMyAttackRange(d.tos[1]) then inc("far")end
  end
 end
})
burst:addEffect(fk.Damage,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and own(p) and d.card and d.card.name=="thunder__slash"end,
 on_refresh=function(_,_,t,p,d)
  inc("damage",d.damage)
  if table.contains(d.card.skillNames or {},change.name) then inc("convertedDamage",d.damage) end
  if active(p,d.card) then inc("unlockedDamage",d.damage);local b=z.bursts[#z.bursts];b.dmg=b.dmg+d.damage end
 end
})
local function choice(p,skills)
 local jink,guard=0,0
 local attacks={}
 for _,id in ipairs(p:getCardIds("h"))do
  local c=card(id)
  if c.name=="jink" then
   jink=jink+1
   if table.contains(skills,change.name)then table.insert(attacks,{c=convert(p,id),id=id,virtual=true})end
  elseif c.trueName=="slash" then table.insert(attacks,{c=c,id=id})
  elseif c.name=="peach" or c.name=="analeptic" then guard=guard+1 end
 end
 local best,vb,extra,ve,shots=nil,-1e8,nil,-1e8,0
 local distinct={}
 local pay=canPay(p) and table.contains(skills,burst.name)
 for _,a in ipairs(attacks)do
  local c=a.c
  local possible=false
  for _,t in ipairs(p.room:getOtherPlayers(p,false))do
   if P.enemy(p,t) and not Coach90.blocked(p,t,c)then
    local safe,spread=true,0
    if c.name~="slash"then safe,spread=Coach90.chain(p,t,1)end
    if safe then
     local danger=t.hp==1 or (t.hp<=2 and t:isKongcheng())
     local v=P.priority(p,t)+spread*2+(danger and 5 or 0)-(a.virtual and 4 or 0)
     if not active(p,c) and c.name=="thunder__slash"then v=v-1 end
     local conserve=a.virtual and jink==1 and p.hp<=2 and guard==0 and not danger and not active(p,c) and #p.room.alive_players>2
     if p:canUseTo(c,t) then
      if not conserve and v>vb then best={card=a.virtual and {skill=change.name,subcards={a.id}}or a.id,targets={t.id}};vb=v end
     elseif pay and not hit(p,t) and c.name=="thunder__slash" and p:canUseTo(c,t,{bypass_times=true,bypass_distances=true})then
      distinct[t.id]=true;possible=true
      if v>ve then extra=t;ve=v end
     end
    end
   end
  end
  if possible then shots=shots+1 end
 end
 if best then return best end
 local count=0;for _ in pairs(distinct) do count=count+1 end;shots=math.min(shots,count)
 if extra then
  local weak=extra.hp==1 or extra.hp<=1 and extra:getHandcardNum()<=1
  if weak or shots>=2 and (p.hp>=3 or guard>0 or #p.room.alive_players==2) or p.hp>=3 and (extra.hp<=2 or extra:isKongcheng() or guard>0 or jink>=2) then
   return {card={skill=burst.name,subcards={}},targets={}}
  end
 end
end
local prior=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if not own(p) or p.phase~=Player.Play then return prior(self)end
 local a=prior(self)
 if type(a)=="table" and type(a.card)=="number"and card(a.card).trueName~="slash" then return a end
 local s=self:getEnabledSkills()
 local b=choice(p,s)
 if b then return b end
 if type(a)=="table" and type(a.card)=="table" and (a.card.skill==burst.name or a.card.skill==change.name) then return "" end
 return a
end
Q.mw={release=release,convert=convert,active=active,choice=choice,canPay=canPay}
