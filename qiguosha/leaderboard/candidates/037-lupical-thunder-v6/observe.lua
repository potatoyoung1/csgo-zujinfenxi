-- Observational adapter. Never uses identity, player input, random draws, or mutable room marks.
local play,export=playMatch,olAIEvents
local rows,startHP,skipBy,delayed,roomSeen
function playMatch(...)
 rows={};startHP={};skipBy={};delayed={};roomSeen=false
 return play(...)
end
local function add(k,e,a,t,n)
 if a and t and a.seat and t.seat and n and n>0 then
  table.insert(rows,{kind=k,event=e,actor=a.seat,target=t.seat,amount=n})
 end
end
local function skillOf(e)
 local se=e:findParent(GameEvent.SkillEffect,true)
 if se and se.data.skill and not se.data.skill.cardSkill and se.data.who then return se.data.who,se end
end
local function reduction(d,n)
 local cur=d.to.room.logic:getCurrentEvent()
 local owner,se=skillOf(cur)
 local dm=cur:findParent(GameEvent.Damage,true)
 if owner and dm and dm.data==d and se.id>dm.id and n>0 then
  add("prevent",dm.id,owner,d.to,math.min(n,math.max(0,d.damage)))
 end
end
local change,prevent=DamageData.changeDamage,DamageData.preventDamage
function DamageData:changeDamage(n)
 if n<0 and not self.prevented then reduction(self,-n)end
 return change(self,n)
end
function DamageData:preventDamage()
 if not self.prevented and self.damage>0 then reduction(self,self.damage)end
 return prevent(self)
end
local hp=GameEvent.ChangeHp.main
function GameEvent.ChangeHp:main()
 startHP[self.data]=self.data.who.hp
 return hp(self)
end
local originalSkip=ServerPlayer.skip
function ServerPlayer:skip(phase)
 local cur=self.room.logic:getCurrentEvent()
 local turn=cur:findParent(GameEvent.Turn,true)
 if turn and (phase==Player.Draw or phase==Player.Play)then
  local src=skillOf(cur)
  local effect=cur:findParent(GameEvent.CardEffect,true)
  if effect and effect.data.card and (effect.data.card.name=="indulgence" or effect.data.card.name=="supply_shortage")then
   src=delayed[effect.data.card:getEffectiveId()] or effect.data.from
  end
  for j=turn.data.phase_index+1,#turn.data.phase_table do
   local item=turn.data.phase_table[j]
   if item.phase==phase and not item.skipped and src then skipBy[item]={src,cur.id};break end
  end
 end
 return originalSkip(self,phase)
end
local phasePrepare=GameEvent.Phase.prepare
function GameEvent.Phase:prepare()
 local skipped=phasePrepare(self)
 local x=skipBy[self.data]
 if x and skipped and self.data.skipped then
  add(self.data.phase==Player.Play and "skip_play" or "skip_draw",x[2],x[1],self.data.who,1)
 end
 return skipped
end
local moveMain=GameEvent.MoveCards.main
function GameEvent.MoveCards:main()
 local result=moveMain(self)
 for _,m in ipairs(self.data)do
  for _,i in ipairs(m.moveInfo)do
   if m.toArea==Card.PlayerJudge then
    local ce=self:findParent(GameEvent.UseCard)
    local owner=skillOf(self)
    delayed[i.cardId]=m.proposer or owner or (ce and ce.data.from) or m.from
   elseif i.fromArea==Card.PlayerJudge and m.toArea~=Card.Processing then delayed[i.cardId]=nil end
  end
 end
 return result
end
local original=Room.getGameSummary
function Room:getGameSummary(winners)
 local summary=original(self,winners)
 if roomSeen then return summary end
 roomSeen=true
 local function each(ty,f)
  self.logic:getEventsOfScope(ty,1,function(e)f(e,e.data);return false end,Player.HistoryGame)
 end
 self.logic:getActualDamageEvents(1,function(e)
  local d=e.data;add("damage",e.id,d.from,d.to,d.damage);return false
 end,nil,1)
 each(GameEvent.ChangeHp,function(e,d)
  if d.reason=="recover" and d.recoverEvent and startHP[d] and not d.prevented and d.num>0 then
   local src=d.recoverEvent.recoverBy
   add("heal",e.id,src,d.who,d.num)
   if startHP[d]<=0 and startHP[d]+d.num>0 then add("rescue",e.id,src,d.who,1)end
  end
 end)
 -- Attribute shields only when absorbed. Unknown starting stock has no owner.
 local shields={}
 each(GameEvent.ChangeShield,function(e,d)
  if not d.prevented and d.num~=0 then
   local who=d.who;local src=skillOf(e)
   local queue=shields[who] or {};shields[who]=queue
   if d.num>0 then
    for n=1,d.num do table.insert(queue,src or false)end
   else
    local hit=e:findParent(GameEvent.ChangeHp)
    local absorbed=hit and hit.data.reason=="damage" and hit.data.who==who and hit.data.shield_lost or 0
    for n=1,-d.num do
     local provider=table.remove(queue,1)
     if provider and n<=absorbed then add("shield",e.id,provider,who,1) end
    end
   end
  end
 end)
 local groups={}
 each(GameEvent.MoveCards,function(e,moves)
  local owner,se=skillOf(e)
  local bucket
  if owner then
   bucket=groups[se.id] or {p=owner,n=0,draw={},id=se.id}
   groups[se.id]=bucket
  end
  for _,m in ipairs(moves)do
   local actor=m.proposer or owner
   local count=0
   for _,i in ipairs(m.moveInfo)do
    if i.fromArea==Card.PlayerHand or i.fromArea==Card.PlayerEquip then count=count+1 end
   end
   if m.from and actor and m.from~=actor and count>0 then
    if m.toArea==Card.DiscardPile and m.moveReason==fk.ReasonDiscard then add("strip",e.id,actor,m.from,count)
    elseif m.to==actor and m.toArea==Card.PlayerHand and m.moveReason==fk.ReasonPrey then add("steal",e.id,actor,m.from,count)end
   end
   if m.moveReason==fk.ReasonDraw and m.to and m.toArea==Card.PlayerHand then
    if m.skillName=="phase_draw" then
     add("draw",e.id,m.to,m.to,#m.moveInfo-2)
    elseif bucket and m.skillName and m.skillName~="" and m.skillName~="game_rule" then
     bucket.draw[m.to]=(bucket.draw[m.to]or 0)+#m.moveInfo
    end
   end
   if bucket and m.from and count>0 and m.from==owner and not (m.to==m.from and (m.toArea==Card.PlayerHand or m.toArea==Card.PlayerEquip)) then bucket.n=bucket.n+count end
  end
 end)
 for _,b in pairs(groups)do
  local total=0
  for _,n in pairs(b.draw)do total=total+n end
  if total>b.n then
   local order={b.p}
   for _,p in ipairs(self.players)do if p~=b.p then table.insert(order,p) end end
   for _,p in ipairs(order)do
    local n=b.draw[p] or 0
    local cost=math.min(b.n,n);b.n=b.n-cost
    add("draw",b.id,b.p,p,n-cost)
   end
  end
 end
 return summary
end
function olAIEvents()
 local a=json.decode(export());a.v6={ready=roomSeen,events=rows};return json.encode(a)
end
