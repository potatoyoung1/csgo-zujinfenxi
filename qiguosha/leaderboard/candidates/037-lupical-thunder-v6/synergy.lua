-- Link consumed Lupical cards and Fang holds to the actual use event. No AI input.
local play,export=playMatch,olAIEvents
local given,claims
function playMatch(...)
 given={};claims={}
 return play(...)
end
local function claim(k,src,ev,victim)
 if not victim or not src or not ev or not ev.data.from or ev.data.from==src then return end
 table.insert(claims,{kind=k,a=src,b=ev.data.from,t=victim,ev=ev})
end
local function drop(p)
 for id,g in pairs(given)do if g.src==p then given[id]=nil end end
end
local set=Room.setPlayerMark
function Room:setPlayerMark(p,mark,value,...)
 if mark=="qc_lupical_mate" and value==0 then drop(p)end
 return set(self,p,mark,value,...)
end
local move=GameEvent.MoveCards.main
function GameEvent.MoveCards:main()
 local ev=self:findParent(GameEvent.UseCard)
 local count={}
 for _,m in ipairs(self.data)do
  if m.skillName=="qc__razor_fang" and m.toArea==Card.PlayerSpecial and m.from then
   local j=0
   for _,id in ipairs(m.from:getCardIds("h"))do if Fk:getCardById(id).trueName=="jink" then j=j+1 end end
   count[m.from]=j
  end
 end
 local result=move(self)
 for _,m in ipairs(self.data)do
  for _,i in ipairs(m.moveInfo)do
   local id=i.cardId
   if m.from and i.fromArea==Card.PlayerHand and given[id] and given[id].to==m.from then
    local a=given[id].src
    if m.toArea==Card.Processing and m.moveReason==fk.ReasonUse and a:getMark("qc_lupical_mate")==m.from.id and ev and ev.data.from==m.from and ev.data.card and ev.data.card.trueName=="slash" and ev.data.card:getEffectiveId()==id and #ev.data.tos==1 then
     claim("assist_damage",a,ev,ev.data.tos[1])
    end
    given[id]=nil
   end
   if m.skillName=="qc__razor_lupical" and m.moveReason==fk.ReasonGive and m.toArea==Card.PlayerHand and m.from and m.to then
    drop(m.from);given[id]={src=m.from,to=m.to}
   end
   if m.skillName=="qc__razor_fang" and m.toArea==Card.PlayerSpecial and m.from and count[m.from]==1 and Fk:getCardById(id).trueName=="jink" then
    claim("deny_dodge",m.proposer,ev,m.from)
   end
  end
 end
 return result
end
function olAIEvents()
 local a=json.decode(export())
 for _,x in ipairs(claims)do
  local dealt=x.ev.data.damageDealt
  local hit=dealt and dealt[x.t] or 0
  if hit>0 then
   table.insert(a.v6.events,{kind=x.kind,event=x.ev.id,actor=x.a.seat,ally=x.b.seat,target=x.t.seat,amount=x.kind=="deny_dodge" and 1 or hit})
  end
 end
 a.v6.assists=true
 return json.encode(a)
end
