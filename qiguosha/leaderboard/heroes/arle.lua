local Q,P=MixedRules,PublicAI
local blood=Q.skill("arle_blood","血偿")
local moon=Q.skill("arle_moon","厄月将升",{Skill.Limited})
Q.general("arle","仆人","wei",4,true,{blood,moon})
local used="qc_arleblood-phase"
local spent="qc_arlemoon"
local play,events=playMatch,olAIEvents
local z,phase,turn
local function own(p)return p and p.general=="qc_arle" end
function playMatch(...)
 z,phase,turn={phases={},attacks={},reached=0,paid=0,draw=0,lost=0,hit=0,dying=0,moon=0,healed=0},nil,0
 return play(...)
end
function olAIEvents()
 local result=json.decode(events());result.arle=z;return json.encode(result)
end
local function ready(p)
 return p.phase==Player.Play and p.room.current==p and not p.dead and not p.dying and p.hp==1 and p.maxHp>1 and p:getMark(spent)==0 and p:hasSkill(moon.name)
end
local function canPay(p)
 return p.phase==Player.Play and p.hp>1 and not p.dead and p:hasSkill(blood.name) and p:getMark(used)==0
end
blood:addEffect(fk.TurnStart,{
 global=true,
 can_refresh=function(_,_,t,p)return p==t and own(p) end,
 on_refresh=function(_,_,_,p)
  turn=turn+1;phase=nil
  if p.hp==1 and p:getMark(spent)==0 then z.one_at_start=(z.one_at_start or 0)+1 end
 end,
})
blood:addEffect(fk.EventPhaseStart,{
 global=true,
 can_refresh=function(_,_,t,p)return p==t and own(p) and p.phase==Player.Play end,
 on_refresh=function(_,_,_,p)
  phase={turn=turn,seq=#z.phases+1,hp=p.hp,cap=p.maxHp,hand=p:getHandcardNum(),unused=p:getMark(spent)==0,available=ready(p)}
  z.phases[#z.phases+1]=phase
 end,
})
local function rescueReady(p)
 return p.dying and not p.dead and p.hp<=0 and p.maxHp>1 and p:getMark(spent)==0 and p:hasSkill(moon.name)
end
local function resolve(p,rescue)
 if rescue and not rescueReady(p) or not rescue and not ready(p) then return end
 local hp,cap=p.hp,p.maxHp
 local room=p.room
 room:setPlayerMark(p,spent,1)
 if own(p) then
  assert(z.moon==0)
  z.moon=1;z.moon_turn=turn;z.entry=hp;z.cap_before=cap;z.rescue=rescue;z.branch=rescue and "dying" or "play"
  z.moon_outside=p.room.current~=p
  if not rescue then
   assert(phase and p.hp==1)
   phase.moon=true;phase.moon_hp=hp;phase.paid_first=phase.paid==true
  end
 end
 room:changeMaxHp(p,-1)
 if p.dead then return end
 local goal=rescue and 1 or p.maxHp
 local n=goal-p.hp
 if n>0 then Q.heal(p,p,moon.name,n) end
 if own(p) then
  z.cap_after=p.maxHp;z.after=p.hp;z.healed=p.hp-hp;z.rescue_draw=0
  if not rescue then
   phase.heal_request=n;phase.moon_cap=p.maxHp;phase.heal=z.healed;phase.after_moon=p.hp
  end
 end
 if rescue and not p.dead then
  local cards=p:drawCards(2,moon.name)
  if own(p) then z.rescue_draw=#cards end
 end
end
moon:addEffect("active",{
 card_num=0,target_num=0,card_filter=Util.FalseFunc,
 can_use=function(_,p)return ready(p) end,
 on_use=function(_,room,e)resolve(e.from,false) end,
})
moon:addEffect(fk.EnterDying,{
 can_trigger=function(_,_,target,p,d)return p==target and rescueReady(p) end,
 on_cost=function()return true end,
 on_use=function(_,_,_,p)resolve(p,true) end,
})
blood:addEffect("active",{
 card_num=0,target_num=0,card_filter=Util.FalseFunc,
 can_use=function(_,p)return canPay(p)end,
 on_use=function(_,room,e)
  local p=e.from
  if not canPay(p) then return end
  room:setPlayerMark(p,used,1)
  if p:getMark("qc_arleActivated-turn")==0 then
   room:setPlayerMark(p,"qc_arleActivated-turn",1)
   z.unlocked=(z.unlocked or 0)+1
  end
  local before=p.hp
  if own(p) then
    assert(phase and not phase.paid)
    phase.paid=true;phase.spent_at_payment=p:getMark(spent)>0;phase.before=before;phase.hand_before=p:getHandcardNum()
    z.paid=z.paid+1
  end
  room:loseHp(p,1,blood.name)
  if own(p) then phase.after=p.hp end
  if p.dead then return end
  local cards=p:drawCards(2,blood.name)
  if own(p) then
    phase.draw=#cards;phase.hand_after=p:getHandcardNum()
    z.draw=z.draw+#cards
  end
 end,
})
local hurt="qc_arleActivated-turn"
local fired="qc_arlebonus-turn"
local function unlocked(p)
 return own(p) and p.phase==Player.Play and p.room.current==p and p:getMark(hurt)>0 and p:getMark(fired)==0 and p:hasSkill(blood.name)
end
local function active(p)
 return own(p) and p.room.current==p and p:getMark(hurt)>0 and p:hasSkill(blood.name)
end
blood:addEffect("targetmod",{
 residue_func=function(_,p,skill,scope,card)
  if scope==Player.HistoryPhase and card and card.trueName=="slash" and unlocked(p) then return 1 end
 end,
})
blood:addEffect(fk.PreCardUse,{
 global=true,
 can_refresh=function(_,_,t,p,d)
  return p==t and active(p) and d.card.trueName=="slash"
 end,
 on_refresh=function(_,_,_,p,d)
  if not phase then return end
  local n=p:usedCardTimes("slash",Player.HistoryPhase)
  if n==0 then phase.first=true end
  local quota=not d.extraUse and n>=1 and unlocked(p)
  local kind=d.extraUse and "follow" or quota and "bonus" or n==0 and "first" or "later"
  local r={kind=kind,virtual=d.card:isVirtual(),turn=turn,seq=phase.seq,number=n+1,card=d.card.name,source=p:getMark(hurt),first=d.tos[1] and d.tos[1].seat or 0,
   second=d.tos[2] and d.tos[2].seat or 0,count=#d.tos,cross=p:hasSkill("#crossbow_skill"),dealt={},direct=0,chain=0,
   hp=p.hp,hand=p:getHandcardNum(),paid=phase.paid==true}
  if d.tos[1] then r.distance1=p:distanceTo(d.tos[1]) end
  if d.tos[2] then r.distance2=p:distanceTo(d.tos[2]) end
  r.range=p:getAttackRange()
  d.qc_bonus=r
 end,
})
blood:addEffect(fk.CardUsing,{
 global=true,
 can_refresh=function(_,_,target,p,d)return target==p and own(p) and d.qc_bonus end,
 on_refresh=function(_,_,_,p,d)
  local r=d.qc_bonus
  assert(r.count>=1 and (r.count==1 or (p:hasSkill("#halberd_skill") and r.count<=3)) and r.first~=r.second and r.first~=p.seat and r.second~=p.seat)
  if r.kind=="bonus" then
   assert(p:getMark(fired)==0)
   p.room:setPlayerMark(p,fired,1)
   phase.bonus=true
  end
  if r.count==2 then phase.two=true end
  z.attacks[#z.attacks+1]=r
 end,
})
local function traceDamage(p,d)
 if not d.damageEvent or d.num>=0 or not own(d.damageEvent.from) then return end
 local u=Q.event(p,GameEvent.UseCard)
 if not u or not u.qc_bonus or d.damageEvent.card~=u.card then return end
 local r=u.qc_bonus
 if d.damageEvent.chain then r.chain=r.chain-d.num;return end
 r.direct=r.direct-d.num
 table.insert(r.dealt,{seat=p.seat,amount=-d.num})
end
blood:addEffect(fk.Damage,{
 global=true,
 can_refresh=function(_,_,target,p,d)return target==p and own(p) and d.card and d.card.trueName=="slash" end,
 on_refresh=function(_,_,_,p,d)
  local u=Q.event(p,GameEvent.UseCard)
  if u and u.qc_bonus and d.card==u.card then u.qc_bonus.notified=(u.qc_bonus.notified or 0)+d.damage end
 end,
})
local function candidates(p,c)
 local legal={}
 for _,t in ipairs(p.room:getOtherPlayers(p,false)) do
  if P.enemy(p,t) and not p:isProhibited(t,c) and c.skill:targetFilter(p,t,{},{},c,{}) then
   local a=Q.armor(t);local ar=a and Fk:getCardById(a).name or ""
   local blocked=not p:hasSkill("#qinggang_sword_skill") and ((ar=="vine" and c.name=="slash" and not p:hasSkill("#fan_skill")) or (ar=="nioh_shield" and c.color==Card.Black))
   if not blocked then
    local score=P.priority(p,t)
    if ar=="vine" and c.name=="fire__slash" then score=score+3 end
    if p:hasSkill("#guding_blade_skill") and t:isKongcheng() then score=score+3 end
    if c.name~="slash" and t.chained then
     for _,x in ipairs(p.room.alive_players) do
      if x.chained and x~=t then score=score+(P.friend(p,x) and -5 or P.enemy(p,x) and 2 or 0) end
     end
    end
    if score>0 then table.insert(legal,{to=t,v=score}) end
   end
  end
 end
 table.sort(legal,function(a,b)return a.v>b.v or a.v==b.v and a.to.seat<b.to.seat end)
 local chosen,score={},0
 for _,r in ipairs(legal) do
  if #chosen>=(p:hasSkill("#halberd_skill") and 3 or 1) then break end
  if c.skill:targetFilter(p,r.to,chosen,{},c,{}) then table.insert(chosen,r.to);score=score+r.v end
 end
 return table.map(chosen,Util.IdMapper),score
end
local function aim(ai,reply)
 local p=ai.player
 if not active(p) then return reply end
 if #p.room.alive_players==2 and p:usedCardTimes("slash",Player.HistoryPhase)==0 then return reply end
 local proposed=type(reply)=="table" and reply.card
 if proposed and type(proposed)=="table" then return reply end
 if type(proposed)=="number" and Fk:getCardById(proposed).trueName~="slash" then return reply end
 local pick,score
 local ids=ai:getEnabledCards();table.sort(ids)
 for _,i in ipairs(ids) do
  local c=Fk:getCardById(i)
  if c.trueName=="slash" and p:canUse(c) then
    local targets,v=candidates(p,c)
    if #targets>0 and (not pick or v>score) then pick={card=i,targets=targets};score=v end
  end
 end
 if pick then return pick end
 return reply
end

blood:addEffect(fk.HpChanged,{
 global=true,
 can_refresh=function(_,_,target,p,d)return target==p and (own(p) or d.damageEvent and own(d.damageEvent.from)) end,
 on_refresh=function(_,_,_,p,d)
  traceDamage(p,d)
  if not own(p) then return end
  local paid=d.hpLostEvent and d.hpLostEvent.skillName==blood.name
  if paid then assert(not d.damageEvent and d.num==-1);z.lost=z.lost+1 end
  if d.damageEvent and d.num<0 then z.hit=z.hit-d.num end
  if p.hp==1 and p:getMark(spent)==0 and d.num<0 then
   z.reached=z.reached+1
   if paid then z.paid_to_one=(z.paid_to_one or 0)+1 end
  end
  if p.hp<1 and d.num<0 then
   z.dying=z.dying+1
   if p:getMark(spent)==0 then z.dying_unused=(z.dying_unused or 0)+1 end
  end
 end,
})
blood:addEffect(fk.EventPhaseEnd,{
 global=true,
 can_refresh=function(_,_,target,p,d)return target==p and own(p) and p.phase==Player.Play and phase~=nil end,
 on_refresh=function(_,_,_,p)phase.end_hp=p.hp;phase.end_hand=p:getHandcardNum() end,
})
local function decide(p)
 if not canPay(p) then return false end
 local h=p:getCardIds("h");local peach,wine,dodge,attack=0,0,0,0
 for _,i in ipairs(h) do
  local c=Fk:getCardById(i)
  if c.name=="peach" then peach=peach+1 elseif c.name=="analeptic" then wine=wine+1
  elseif c.name=="jink" then dodge=dodge+1 elseif c.trueName=="slash" then attack=attack+1 end
 end
 local danger,close=0,0
 for _,to in ipairs(p.room:getOtherPlayers(p,false)) do
  if P.enemy(p,to) then
   if to:inMyAttackRange(p) and to:getHandcardNum()>0 then danger=danger+1 end
   if to.hp==1 and p:inMyAttackRange(to) then close=close+1 end
  end
 end
 local fresh=p:getMark(spent)==0
 local guard=dodge+wine+peach+(Q.armor(p) and 1 or 0)
 if fresh or p.hp>=4 or peach>0 then return true end
 if p.hp==3 then
  if not fresh and danger>=2 and guard==0 and #h>=3 then return false end
  return fresh or #h<=3 or guard>=1 or danger==0 or close>0
 end
 if not fresh then return (wine>0 and (guard>=2 or #h<=2)) or (#h<=1 and close>0) end
 if danger>=2 and guard<2 then return false end
 if danger<=1 and (guard>=1 or danger==0 or #h<=1 or close>0) then return true end
 return guard>=2 or (p:hasSkill("#crossbow_skill") and attack>0)
end
local old=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if own(p) and ready(p) and table.contains(self:getEnabledSkills(),moon.name) then
  return {card={skill=moon.name,subcards={}},targets={}}
 end
 if own(p) and canPay(p) and table.contains(self:getEnabledSkills(),blood.name) then
  if decide(p) then return {card={skill=blood.name,subcards={}},targets={}} end
  if phase then phase.waited=true end
 end
 local r=old(self)
 if own(p) then return aim(self,r) end
 return r
end
Q.arle={rescueReady=rescueReady,stats=function()return z end,decide=decide,pay=canPay,ready=ready,blood=blood.name,moon=moon.name}
