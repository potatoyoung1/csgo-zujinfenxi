local Q,P=MixedRules,PublicAI
local wave=Q.skill("mualani_wave","踏鲨破浪",{Skill.Compulsory})
local bite=Q.skill("mualani_bite","鲨鲨撕咬")
Q.general("mualani","玛拉妮","shu",3,true,{wave,bite})
local ride="qc_mualani_ride-phase"
local used="qc_mualani_used-phase"
local old,events=playMatch,olAIEvents
local z
function playMatch(...)
 z={measure={ph={},shots={}},colors={},round=0,phases=0,uses=0,bites={},slashes=0,multi=0,cap=0,assist=0}
 return old(...)
end
function olAIEvents()local a=json.decode(events());a.mualani=z;return json.encode(a)end
local function own(p)return p and p.general=="qc_mualani"end
local function adj(p,t)return p:getNextAlive()==t or p:getLastAlive()==t end
local function card(i)return Fk:getCardById(i)end
local function active(t,p)return t==p and p.phase==Player.Play and own(p)end

wave:addEffect(fk.Death,{
 global=true,
 can_refresh=function(_,_,t,p,d)return own(p) and not p.dead and #p.room.alive_players==3 end,
 on_refresh=function(_,_,t,p,d)z.last3={turn=z.round,hp=p.hp,hand=p:getHandcardNum()} end,
})
wave:addEffect(fk.PreCardUse,{
 global=true,
 can_refresh=function(_,_,t,p,d)return active(t,p) and d.card.trueName=="slash" end,
 on_refresh=function(_,_,t,p,d)
  z.logs=z.logs or {}
  local c=d.card
  local n=p:usedCardTimes("slash",Player.HistoryPhase)
  local rec={phase=z.phases,step=p:getMark(ride),alive=#p.room.alive_players,number=n+1,free=not not d.extraUse,targets={},damage=0}
  local base=c.skill:withinTimesLimit(p,Player.HistoryPhase,c,"slash")
  rec.over=not base and not d.extraUse
  for _,v in ipairs(d.tos)do
   table.insert(rec.targets,{seat=v.seat,near=adj(p,v),dist=p:distanceTo(v)})
  end
  table.insert(z.logs,rec)
  d.mua_report=rec
 end,
})
wave:addEffect(fk.Damage,{
 global=true,can_refresh=function(_,_,t,p,d)return t==p and own(p) and d.card and d.card.trueName=="slash" end,
 on_refresh=function(_,_,_,p,d)
  local u=Q.event(p,GameEvent.UseCard)
  if u and u.mua_report and u.card==d.card and not d.chain then
   u.mua_report.damage=u.mua_report.damage+d.damage
  end
 end,
})
wave:addEffect(fk.EventPhaseStart,{
 global=true,can_refresh=function(_,_,t,p)return active(t,p)end,
 on_refresh=function(_,_,t,p)z.phases=z.phases+1;z.measure.ph[z.phases]={z.round,0};assert(p:getMark(ride)==0 and p:getMark(used)==0)end,
})
local first="qc_mualani_first-turn"
wave:addEffect(fk.TurnStart,{
 global=true,can_refresh=function(_,_,t,p)return own(p) and t==p end,
 on_refresh=function()z.round=z.round+1 end,
})
wave:addEffect("distance",{
 correct_func=function(_,p,t)
  if p~=t and p.phase==Player.Play and p:getMark(ride)>0 and p:hasSkill(wave.name)then return -p:getMark(ride)end
  return 0
 end,
})
wave:addEffect(fk.CardUseFinished,{
 can_refresh=function(_,_,t,p,d)return active(t,p)and p:hasSkill(wave.name)end,
 on_refresh=function(_,_,t,p,d)
  z.uses=z.uses+1
  p.room:addPlayerMark(p,ride,1)
  z.measure.ph[z.phases][2]=p:getMark(ride)
  z.cap=math.max(z.cap,p:getMark(ride))

 end,
})

local once=false
bite:addEffect(fk.TargetSpecified,{
 can_trigger=function(_,_,t,p,d)
  if not active(t,p) or not p:hasSkill(bite.name) or d.card.trueName~="slash" or not d.to or d.to.dead or not adj(p,d.to) then return false end
  if d.use.mua_adj_checked then return false end
  d.use.mua_adj_checked=true
  local rec=assert(d.use.mua_report)
  rec.near_trigger=d.to.seat
  if p:getMark(used)>0 then
   rec.again=true
   if once then return false end
  end
  return true
 end,
 on_cost=function() return true end,
 on_use=function(_,_,_,p,d)
  p.room:setPlayerMark(p,used,1)
  d.use.mua_report.bonus_draw=#p:drawCards(1,bite.name)
 end,
})
local function allowed(p,t)
 return t and p~=t and not t.dead and own(p) and p:hasSkill(bite.name)
   and not adj(p,t) and p:distanceTo(t)==1
end
bite:addEffect("targetmod",{
 bypass_times=function(_,p,sk,scope,c,to)
  if scope==Player.HistoryPhase and c and c.trueName=="slash" and allowed(p,to)then return true end
 end,
})
-- Check each additional target of a multi-target attack independently.
local prev=playMatch
local installed=false
function playMatch(...)
 if not installed then
  local seen={}
  for _,name in ipairs({"slash","fire__slash","thunder__slash"})do
   local sk=Fk:cloneCard(name).skill
   if not seen[sk] then
    seen[sk]=true
    local filter=sk.targetFilter
    sk.targetFilter=function(self,p,to,selected,ids,c,x)
     if own(p) and #selected>0 and p.phase==Player.Play and not (x and x.bypass_times)
       and not self:withinTimesLimit(p,Player.HistoryPhase,c,"slash",to) then return false end
     return filter(self,p,to,selected,ids,c,x)
    end
   end
  end
  installed=true
 end
 return prev(...)
end
local function choose(p,ids)
 local best,hi=nil,-99
 for _,i in ipairs(ids)do
  local c=card(i)
  if c.trueName=="slash"then
   for _,t in ipairs(p.room:getOtherPlayers(p,false))do
    if P.enemy(p,t) and p:canUseTo(c,t) and c.skill:targetFilter(p,t,{},{i},c)then
     local val=P.priority(p,t)
     local n=Coach90.armor(t)
     local w=p:getEquipment(Card.SubtypeWeapon)
     local ignore=w and card(w).name=="qinggang_sword"
     if ignore then n=nil end
     if p:usedCardTimes("slash",Player.HistoryPhase)==0 and adj(p,t) then
      local nextHit=false
      for _,j in ipairs(ids)do if j~=i and card(j).trueName=="slash" then nextHit=true;break end end
      if nextHit and table.find(p.room.alive_players,function(v)
       return p~=v and not adj(p,v) and p:distanceTo(v)<=2 and P.enemy(p,v)
      end)then val=val+2 end
     end

     if t.hp==1 then val=val+4 end
     if n=="vine"and c.name=="slash"or(n=="renwang_shield"or n=="nioh_shield")and c.color==Card.Black then val=-100 end
     if n=="vine"and c.name=="fire__slash"then val=val+5 end
     if c.name~="slash"and t.chained then
      for _,a in ipairs(p.room.alive_players)do
       if a~=t and a.chained then val=val+(P.friend(p,a)and -8 or P.enemy(p,a)and 3 or 0)end
      end
     end
     if val>hi and (c.name=="slash" or Coach90.chain(p,t,1+(p.drank or 0))) then
       best={card=i,targets={t.id}};hi=val
     end
    end
   end
  end
 end
 return best
end
local prior=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if not own(p)or p.phase~=Player.Play or not p:hasSkill(bite.name) then return prior(self)end
 local ids=self:getEnabledCards();table.sort(ids)
 for _,i in ipairs(ids)do
  local c=card(i)
  if (c.name=="ex_nihilo" or c.name=="peach"and p:isWounded() or c.type==Card.TypeEquip and not p:getEquipment(c.sub_type))and p:canUseTo(c,p)then return {card=i,targets={p.id}}end
 end
 local ans=prior(self)
 if type(ans)=="table" and type(ans.card)=="number"and card(ans.card).trueName~="slash" then return ans end
 if type(ans)=="table"and ans.card and type(ans.card)~="number" then return ans end
 local b=choose(p,ids)
 if b then
  local t=p.room:getPlayerById(b.targets[1])
  if #t:getCardIds("he")>0 then
   for _,i in ipairs(ids)do
    local c=card(i)
    if (c.name=="snatch"or c.name=="dismantlement")and p:canUseTo(c,t)then return {card=i,targets={t.id}}end
   end
  end
  if p.drank==0 and p.hp>1 and (t.hp<=3 or t:getHandcardNum()==0) then
   for _,i in ipairs(ids)do
    local c=card(i)
    if c.name=="analeptic"and p:canUseTo(c,p)then return {card=i,targets={p.id}}end
   end
  end
  return b
 end
 return ans
end
Q.mualani={stats=function()return z end,adj=adj,choose=choose,ride=ride,used=used}

-- Enforce per-target quotas after shared AI refocus, only when the actual reply would be illegal.
local entry=playMatch
local guard=false
function playMatch(...)
 if not guard then
  local play=SmartAI.handlePlayCard
  function SmartAI:handlePlayCard()
   local ans=play(self)
   local p=self.player
   if not own(p) or p.phase~=Player.Play or type(ans)~="table" or type(ans.card)~="number" then return ans end
   local c=card(ans.card)
   if c.trueName~="slash" or c.skill:withinTimesLimit(p,Player.HistoryPhase,c,"slash") then return ans end
   for _,id in ipairs(ans.targets or {}) do
    local to=p.room:getPlayerById(id)
    if not c.skill:withinTimesLimit(p,Player.HistoryPhase,c,"slash",to)then
     z.retarget=(z.retarget or 0)+1
     local function fix()
      local preferred=choose(p,{ans.card})
      if preferred then return preferred end
      local enabled=self:getEnabledCards();table.sort(enabled)
      return choose(p,enabled) or ""
     end
     if P.viewer() then return fix() end
     return P.scoped(p,fix)
    end
   end
   return ans
  end
  guard=true
 end
 return entry(...)
end
