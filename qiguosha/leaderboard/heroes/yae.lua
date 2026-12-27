local YaeHolderCap=3
local Q,P=MixedRules,PublicAI
local s=Q.skill("yae_sakura","野干役咒·杀生樱")
Q.general("yae","八重神子","qun",3,true,{s})
local kind="qc_sakura"
local base=Fk:cloneCard("indulgence")
local flower=base.class:new(kind)
flower.package=base.package
flower.skill=nil
Fk.all_card_types[kind]=flower
Fk:loadTranslationTable{[kind]="杀生樱"}
local old,events=playMatch,olAIEvents
local z,plants,pending,planted,used
function playMatch(...)
 z={turns=0,phases=0,placed={},finals={},club=true,cap=YaeHolderCap};plants={};pending=nil;planted,used=0,{}
 return old(...)
end
function olAIEvents()local r=json.decode(events());r.yae=z;return json.encode(r)end
local function live(x)
 local r=x.p.room
 return not x.closed and r:getCardArea(x.id)==Card.PlayerJudge and r:getCardOwner(x.id)==x.t
end
local function close(x,why)
 if x.closed then return end
 local still=live(x)
 x.closed=true;x.log.ended=why
 if still then x.p.room:moveCardTo(x.id,Card.DiscardPile,nil,fk.ReasonPutIntoDiscardPile,s.name,nil,true,x.p)end
end
function YaeMatch(c)
 return c.suit==Card.Club
end
local function final(p)
 local targets,groups={},{}
 for _,x in ipairs(plants) do
  if x.p==p and not x.t.dead and live(x) and x.log.turn<z.turns then
   if not groups[x.t] then table.insert(targets,x.t);groups[x.t]={} end
   table.insert(groups[x.t],x)
  end
 end
 if #targets==0 or p.dead then return end
 local r=p.room
 local j={who=p,reason=s.name,pattern=".|.|club"}
 r:judge(j)
 local row={hit=j.card and YaeMatch(j.card) or false,suit=j.card and j.card.suit or 0,turn=z.turns,groups={},reroll=j.qc_citlali~=nil}
 table.insert(z.finals,row)
 row.draw=0
 row.judged=j.card~=nil
 if j.card and not row.hit and not p.dead then
  row.draw=#p:drawCards(1,s.name)
 end
 for _,t in ipairs(targets) do
  local n=0
  for _,x in ipairs(groups[t]) do if live(x)then n=n+1 end end
  if not p.dead and not t.dead and n>0 then
   local ord={}
   for _,x in ipairs(groups[t])do if live(x) then table.insert(ord,x.log.ordinal)end end
   local rec={ord=ord,seat=t.seat,count=n,damage=0,chain=0}
   table.insert(row.groups,rec)
   if row.hit then
    pending=rec
    r:damage{from=p,to=t,damage=n,damageType=fk.ThunderDamage,skillName=s.name}
    pending=nil
   end
  end
 end
 for _,t in ipairs(targets)do for _,x in ipairs(groups[t])do close(x,"resolved")end end
end
local function resolve(x,key)
 local p,t,r=x.p,x.t,x.p.room
 if not live(x) or p.dead or t.dead or x.log[key] then return end
 local rec={damage=0,chain=0,hp=t.hp,turn=z.turns}
 x.log[key]=rec
 local j={who=t,reason=s.name,pattern=".|.|club"}
 r:judge(j)
 rec.black=j.card and j.card.color==Card.Black or false;rec.hit=j.card and YaeMatch(j.card) or false
 rec.suit=j.card and j.card.suit or 0
 rec.reroll=j.qc_citlali~=nil
 if rec.hit and not p.dead and not t.dead and live(x) then
  pending=rec
  r:damage{from=p,to=t,damage=1,damageType=fk.ThunderDamage,skillName=s.name}
  pending=nil
 end
 if rec.hit then close(x,"spent") end
end
local multiple=true

local function feeSize()return 1 end
local function legal(p,t)
 if not t or t.dead or p==t or t:isJudgeAreaSealed() then return false end
 local count=0
 for _,x in ipairs(plants) do
  if x.t==t and live(x) then
   count=count+1
   if count>=YaeHolderCap then return false end
  end
 end
 return true
end
s:addEffect("active",{
 min_card_num=1,max_card_num=1,target_num=1,
 can_use=function(_,p)return p.phase==Player.Play and p:getHandcardNum()>=feeSize() and table.find(p.room.alive_players,function(t)return legal(p,t)end)~=nil end,
 card_filter=function(_,p,i,a)return #a<feeSize() and not table.contains(a,i) and table.contains(p:getCardIds("h"),i) and (#a==0 or not p:prohibitDiscard(i)) end,
 target_filter=function(_,p,t,a,ids)return #a==0 and #ids==feeSize() and legal(p,t)end,
 feasible=function(_,p,ts,ids)return #ts==1 and #ids==feeSize() and legal(p,ts[1])end,
 on_use=function(_,r,e)
  local p,t,i=e.from,e.tos[1],e.cards[1]
  if p.phase~=Player.Play or not legal(p,t) or not table.contains(p:getCardIds("h"),i) then return end
  if #e.cards~=feeSize() then return end
  local fee,seen={},{[i]=true}
  for n=2,#e.cards do
   local id=e.cards[n]
   if seen[id] or p:prohibitDiscard(id) or not table.contains(p:getCardIds("h"),id) then return end
   seen[id]=true;table.insert(fee,id)
  end
  planted=planted+1;used[t.id]=true
  local v=Fk:cloneCard(kind)
  v:addSubcard(i);v.skillName=s.name
  local present=0
  for _,x in ipairs(plants)do if x.t==t and live(x) then present=present+1 end end
  assert(present<YaeHolderCap)
  local entry={empty=p:getHandcardNum()==1,payment=fee,ordinal=planted,phase=z.phases,stack=present+1,turn=z.turns,seat=t.seat,card=Fk:getCardById(i).name,material=i,ally=p:isFriend(t),target_hp=t.hp}
  table.insert(z.placed,entry)
  local x={p=p,t=t,id=i,log=entry}
  table.insert(plants,x)
  local put={from=p,to=t,ids={i},toArea=Card.PlayerJudge,moveReason=fk.ReasonPut,skillName=s.name,proposer=p,moveVisible=true,virtualEquip=v}
  if #fee==0 then r:moveCards(put)
  else r:moveCards(put,{from=p,ids=fee,toArea=Card.DiscardPile,moveReason=fk.ReasonDiscard,skillName=s.name,proposer=p,moveVisible=true}) end
 end,
})
local function owner(p)return p and p.general=="qc_yae"end
s:addEffect(fk.EventPhaseStart,{
 global=true,
 can_refresh=function(_,_,t,p)return p==t and (p.phase==Player.Judge or (owner(p) and p.phase==Player.Play))end,
 on_refresh=function(_,_,t,p)
  if p.phase==Player.Play then z.phases=z.phases+1;return end
  if owner(p)then final(p)end
  for _,x in ipairs(plants)do if x.t==p then resolve(x,"first")end end
 end,
})
s:addEffect(fk.TurnStart,{
 global=true,
 can_refresh=function(_,_,t,p)return t==p and owner(p)end,
 on_refresh=function(_,_,t,p)
  z.turns=z.turns+1;planted,used=0,{}

 end,
})
s:addEffect(fk.AfterCardsMove,{
 global=true,
 can_refresh=function(_,_,_,p)return owner(p) and #plants>0 end,
 on_refresh=function(_,_,_,p,moves)
  for _,x in ipairs(plants)do
   if not x.closed then
    for _,m in ipairs(moves)do
     if m.from==x.t and table.find(m.moveInfo,function(info)return info.fromArea==Card.PlayerJudge and info.cardId==x.id end)then
      x.closed=true;x.log.ended=x.t.dead and "target_dead" or "removed";x.log.removal=m.skillName
      if m.toArea==Card.PlayerJudge and m.to then m.to:removeVirtualEquip(x.id) end
      break
     end
    end
   end
  end
 end,
})
s:addEffect(fk.Death,{
 global=true,
 can_refresh=function(_,_,t,p)return t==p and owner(p)end,
 on_refresh=function(_,_,_,p)for _,x in ipairs(plants)do if x.p==p then close(x,"owner_dead")end end end,
})
s:addEffect(fk.HpChanged,{
 global=true,
 can_refresh=function(_,_,t,p,d)return p==t and pending and d.num<0 and d.damageEvent and d.damageEvent.skillName==s.name end,
 on_refresh=function(_,_,_,p,d)
  local key=d.damageEvent.chain and "chain" or "damage"
  pending[key]=pending[key]-d.num
 end,
})
local function choose(p)
 if p.phase~=Player.Play or p:getHandcardNum()<feeSize() then return end
 local to,value=nil,0
 for _,t in ipairs(p.room:getOtherPlayers(p,false))do
  if legal(p,t) and P.enemy(p,t) and Coach90.chain(p,t,1) then
   local u=5+P.priority(p,t)
   if t.chained then
    for _,a in ipairs(p.room:getOtherPlayers(t,false))do
     if a.chained then u=u+(P.friend(p,a) and -5 or P.enemy(p,a) and 3 or 0) end
    end
   end
   if t:hasSkill("qc__citlali_shield") and #t:getPile("qc_citlali_obsidian")<3 then u=u-2 end
   if u>value then to,value=t,u end
  end
 end
 if not to then return end
 local picks={}
 local dodge,slash=0,0
 for _,i in ipairs(p:getCardIds("h"))do
  local c=Fk:getCardById(i)
  if c.name=="jink" then dodge=dodge+1 elseif c.trueName=="slash" then slash=slash+1 end
 end
 for _,i in ipairs(p:getCardIds("h"))do
  local c=Fk:getCardById(i);local cost=Q.cost(p,i)
  if c.name=="jink" then cost=dodge==1 and 13 or 4
  elseif c.trueName=="slash" then cost=slash>1 and 3 or 6
  elseif c.name=="lightning" then cost=1
  elseif c.type==Card.TypeEquip then cost=p:getEquipment(c.sub_type) and 2 or c.sub_type==Card.SubtypeArmor and 10 or 5
  elseif c.name=="nullification" then cost=10 end
  cost=Coach90.yaeCost(p,c,cost,slash,to)
  if cost<=7 or (cost<=10 and (to.hp==1 or p:getHandcardNum()>p.hp)) then
   table.insert(picks,{i=i,cost=cost,seq=#picks+1,jink=c.name=="jink"})
  end
 end
 table.sort(picks,function(a,b)return a.cost<b.cost or (a.cost==b.cost and a.seq<b.seq)end)
 local ids={}
 for _,a in ipairs(picks)do
  if (#ids==0 or not p:prohibitDiscard(a.i)) and (not a.jink or dodge>1) then
   ids[#ids+1]=a.i
   if a.jink then dodge=dodge-1 end
   if #ids==feeSize() then return {card={skill=s.name,subcards=ids},targets={to.id}} end
  end
 end
end
local prior=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if owner(p) and p:hasSkill(s.name) then
  local ans=choose(p)
  if ans then return ans end
 end
 return prior(self)
end
Q.yae={stats=function()return z end,choose=choose}
