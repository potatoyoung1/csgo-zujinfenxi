local Q,P=MixedRules,PublicAI
local s=Q.skill("klee_bomb","蹦蹦炸弹")
Q.general("klee","可莉","wei",4,true,{s})
Q.nation.qc_klee="蒙德"
Coach90.profiles.qc_klee={style="engine"}
local play,events=playMatch,olAIEvents
local z,pending
function playMatch(...)
 z,pending={rows={},offered=0},nil
 return play(...)
end
function olAIEvents()
 local o=json.decode(events());o.klee=z;return json.encode(o)
end
Q.kleeStats=function()return z end
local function target(p)
 local best,val=nil,0
 for _,t in ipairs(p.room:getOtherPlayers(p,false))do
  if P.enemy(p,t) then
   local v=2+P.priority(p,t)
   local armor=Q.armor(t)
   if armor and Fk:getCardById(armor).name=="vine"then v=v+6 end
   if (t.shield or 0)>0 then v=v-5 end
   if t.chained then
    for _,a in ipairs(p.room.alive_players)do
     if t~=a and a.chained then
      v=v+((a==p or P.friend(p,a))and (a.hp==1 and -12 or -5)or P.enemy(p,a) and 4 or 0)
     end
    end
   end
   if v>val then best,val=t,v end
  end
 end
 return best
end
local function value(t,id,personal)
 local c=Fk:getCardById(id)
 local v=Q.cost(t,id)
 if c.name=="peach" then v=t:isWounded()and 14 or 10
 elseif c.name=="ex_nihilo" then v=13
 elseif c.name=="lightning"then v=2
 elseif c.name=="indulgence" or c.name=="supply_shortage"then v=9
 elseif c.type==Card.TypeEquip then v=t:getEquipment(c.sub_type) and 3 or 7
 elseif c.trueName=="slash" then v=6
 elseif c.name=="jink" then v=t.hp<=2 and 10 or 7 end
 if personal then
  local n=0
  for _,i in ipairs(t:getCardIds("h"))do
   if Fk:getCardById(i).trueName==c.trueName then n=n+1 end
  end
  if c.trueName=="slash" or c.name=="jink"then v=v+(n==0 and 2 or -2)end
 end
 return v
end
local function sample(w)
 local r=math.random()*(w[1]+w[2]+w[3])
 if r<w[1]then return 1 elseif r<w[1]+w[2]then return 2 else return 3 end
end
local function plant(t,ids)
 local w={}
 for j,id in ipairs(ids)do w[j]=math.exp(value(t,id,false)/3.5)end
 return sample(w)
end
local function pick(t,ids)
 local w={}
 for j,id in ipairs(ids)do
  local risk=t.hp<=1 and .96 or t.hp==2 and .68 or .37
  w[j]=math.exp((value(t,id,true)-risk*value(t,id,false))/2.4)
 end
 return sample(w)
end
s:addEffect(fk.DrawNCards,{
 can_trigger=function(_,_,t,p,d)return p==t and p:hasSkill(s.name)and d.n>0 end,
 on_cost=function(_,e,_,p,d)
  z.offered=z.offered+1
  if d.n>2 then return false end
  local t=P.scoped(p,target,p)
  if not t then return false end
  e:setCostData(s,t.id)
  return true
 end,
 on_use=function(_,e,_,p,d)
  local r=p.room
  local t=r:getPlayerById(e:getCostData(s))
  if not t or t.dead then return end
  local ids=r:getNCards(3)
  if #ids~=3 then return end
  d.n=0
  r:turnOverCardsFromDrawPile(p,ids,s.name,false)
  local bomb=P.scoped(p,plant,t,ids)
  local j=P.scoped(t,pick,t,ids)
  local x={cards=table.simpleClone(ids),bomb=bomb,pick=j,hit=bomb==j,seat=t.seat,hp=t.hp,damage=0,chain=0,friend=p:isFriend(t)}
  z.rows[#z.rows+1]=x
  local rest=table.simpleClone(ids)
  local id=table.remove(rest,j)
  if x.hit then
   r:moveCards{ids={id},toArea=Card.DiscardPile,moveReason=fk.ReasonPutIntoDiscardPile,skillName=s.name,moveVisible=true}
   pending=x
   r:damage{from=p,to=t,damage=1,damageType=fk.FireDamage,skillName=s.name}
   pending=nil
  else
   r:obtainCard(t,id,true,fk.ReasonPrey,t,s.name)
  end
  if not p.dead then
   r:obtainCard(p,rest,true,fk.ReasonPrey,p,s.name)
   x.taken=2
  else r:cleanProcessingArea(rest) end
 end,
})
s:addEffect(fk.HpChanged,{
 global=true,
 can_refresh=function(_,_,t,p,d)return p==t and pending and d.num<0 and d.damageEvent and d.damageEvent.skillName==s.name end,
 on_refresh=function(_,_,_,p,d)
  local k=d.damageEvent.chain and "chain" or "damage"
  pending[k]=pending[k]-d.num
 end,
})
