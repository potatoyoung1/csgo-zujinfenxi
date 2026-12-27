-- Independent 086 candidate for the frozen public-information simulation.
local Q,P=MixedRules,PublicAI
local s=Q.skill("lyney_magic","大魔术")
Q.general("lyney","林尼","qun",3,false,{s})
local spent="qc_lyney_spent-turn"
local exposed,exposedTurn,failedRescue

local budget,fakeJ,bluffSeed,recent,testRoll,threats
local old,events=playMatch,olAIEvents
local z,tick,seed,probeTurn,reason,kind
function playMatch(names,roles,n,...)
 budget=0;fakeJ=false;bluffSeed=(n*101+457)%2147483646+1;recent={};threats=0
 exposed=nil;exposedTurn=-1;failedRescue=nil
 z={calls={},turns=0,own=0,stopped=0};tick=0;probeTurn=-1;reason=nil;kind=nil;seed=n%2147483646+1
 return old(names,roles,n,...)
end
function olAIEvents()local r=json.decode(events());r.lyney=z;return json.encode(r)end
local function own(p)return p and p.general=="qc_lyney"end
local function card(i)return Fk:getCardById(i)end
local function available(p)return p:hasSkill(s.name)and not p.dead and not p:isKongcheng()end
local function eligible(c)return c.type==Card.TypeBasic or c:isCommonTrick()end
local function draw()
 seed=seed*48271%2147483647
 return seed/2147483647
end
local function question(v,src,name,target,h,roll)
 -- The declaration, the public hand count and the viewer's own inference are all that enter.
 if P.friend(v,src)or v.hp<=1 then return false end
 local high=name=="peach"or name=="ex_nihilo"or name=="nullification"
 local threat=target==v or (target and P.friend(v,target)and target.hp<=1)
 local rate=high and .59 or threat and .29 or .11
 if name=="jink"or name=="slash"then rate=threat and .22 or .13 end
 if h<=1 then rate=rate+.15 elseif h>=5 then rate=rate-.07 end
 if not P.enemy(v,src)then rate=rate*.42 end
 if v.hp==2 then rate=rate*.55 end
 return roll<rate
end
local function collect(p,name,t,h)
 local yes={}
 for _,v in ipairs(p.room:getOtherPlayers(p,true))do
  if not v.dead and P.scoped(v,question,v,p,name,t,h,draw())then yes[#yes+1]=v end
 end
 return yes
end
local function resolve(p,use)
 local r=p.room
 if p.dead then return "" end
 local c=use.card;local id=c.fake_subcards[1]
 if not id or not table.contains(p:getCardIds("h"),id) or not eligible(c) then return "" end
 local n=p:getHandcardNum()
 local t=(use.tos or {})[1]
 local original=card(id)
 local real=original.name==c.name
 local heart=original.suit==Card.Heart
 local mode=Fk.currentResponsePattern or ""
 local rec={turn=tick,own=r.current==p,name=c.name,mat=original.name,heart=heart,real=real,asked=0,lost=0,reward=0,
  self_save=c.name=="peach" and p.hp<=0, n=n,reason=reason or "fixture",reply=kind or mode,target=t and t.seat or 0,success=false,enemy=0,friends=0}
 budget=budget+1
 rec.index=budget
 if not real and c.name=="jink" then fakeJ=true end
 table.insert(z.calls,rec)
 r:moveCardTo(id,Card.Void,nil,fk.ReasonPut,s.name,nil,false)
 local yes=collect(p,c.name,t,n)
 rec.asked=#yes
 table.insert(recent,1,#yes==0 and "U" or real and "T" or "F")
 if #recent>4 then table.remove(recent)end
 if real then
  exposed=nil
 elseif #yes>0 then
  exposed=c.name;exposedTurn=tick
  if c.name=="peach" then failedRescue=Q.event(p,GameEvent.Dying)end
 end
 for _,other in ipairs(yes)do
  if p:isFriend(other)then rec.friends=rec.friends+1 else rec.enemy=rec.enemy+1 end
 end
 rec.success=(#yes==0) or (real and heart)
 if #yes>0 then
  p:showCards({id})
  for _,v in ipairs(yes)do
   if not v.dead then
    if real then
     rec.lost=rec.lost+1
     r:loseHp(v,1,s.name)
    else
     rec.reward=rec.reward+#v:drawCards(1,s.name)
    end
   end
  end
 end
 if not rec.success or p.dead then
  if r:getCardArea(id)==Card.Void then r:moveCardTo(id,Card.DiscardPile,nil,fk.ReasonPutIntoDiscardPile,s.name) end
  return ""
 end
 r:moveCardTo(id,Card.Processing,nil,fk.ReasonPut,s.name,nil,#yes>0)
 c.fake_subcards={};c:addSubcard(id)
end
s:addEffect("viewas",{
 pattern=".",
 interaction=function(self,p)
  local all=Fk:getAllCardNames("bt")
  local choices=p:getViewAsCardNames(s.name,all)
  if #choices>0 then return UI.CardNameBox{choices=choices,all_choices=all}end
 end,
 filter_pattern={min_num=1,max_num=1,pattern=".|.|.|hand"},
 view_as=function(self,p,ids)
  if not available(p)or #ids~=1 or not self.interaction.data or not table.contains(p:getCardIds("h"),ids[1])then return end
  local c=Fk:cloneCard(self.interaction.data)
  if not eligible(c)then return end
  c:addFakeSubcards(ids);c.skillName=s.name
  return c
 end,
 before_use=function(_,p,use)return resolve(p,use)end,
 enabled_at_play=function(_,p)return available(p)end,
 enabled_at_response=function(_,p)return available(p)end,
})
s:addEffect(fk.TurnStart,{
 global=true,can_refresh=function(_,_,t,p)return t==p end,
 on_refresh=function(_,_,t,p)budget=0;fakeJ=false;threats=0;tick=tick+1;z.turns=tick;if own(p)then z.own=z.own+1 end end
})
local function cast(id,name,targets,why,how)
 reason=why;kind=how
 return {card={skill=s.name,subcards={id}},targets=targets or {},interaction_data=name}
end
local function cheap(p,i)
 local c=card(i)
 if c.name=="lightning" or c.name=="amazing_grace" or c.name=="god_salvation" then return true end
 if c.type==Card.TypeEquip and p:getEquipment(c.sub_type) then return true end
 local copies=0
 for _,j in ipairs(p:getCardIds("h"))do if card(j).trueName==c.trueName then copies=copies+1 end end
 if c.trueName=="slash"then return copies>=2 and p:usedCardTimes("slash",Player.HistoryPhase)>0 end
 if c.name=="jink"then return copies>=3 end
 return copies>=2 and Q.cost(p,i)<=5
end
-- Use the ordinary AI's card and targets. Only a heart that matches the intended
-- action gets wrapped. No proactive conversion of random hearts to draw or heal.
local function truthful(p,ans,how)
 if type(ans)~="table"or type(ans.card)~="number"or ans.special_skill or ans.interaction_data then return ans end
 local i=ans.card
 if not table.contains(p:getCardIds("h"),i)then return ans end
 local c=card(i)
 if not eligible(c)then return ans end
 if c.suit~=Card.Heart then
  -- For equivalent basic actions, prefer a matching heart already in hand.
  if not (c.name=="peach"or c.name=="jink"or c.name=="ex_nihilo"or c.name=="slash")then return ans end
  local j=table.find(p:getCardIds("h"),function(a)return card(a).suit==Card.Heart and card(a).name==c.name end)
  if not j then return ans end
  if how=="play"then
   if not p:canUse(card(j))then return ans end
   for _,pid in ipairs(ans.targets or {}) do
    local t=p.room:getPlayerById(pid)
    if not t or not p:canUseTo(card(j),t)then return ans end
   end
  elseif #p:getViewAsCardNames(s.name,{c.name},{j})==0 then return ans end
  i=j;c=card(i)
 end
 return cast(i,c.name,ans.targets,"heart",how)
end
local function spare(p,urgent)
 local chosen,price=nil,999
 for _,i in ipairs(p:getCardIds("h"))do
  local c=card(i)
  if c.suit~=Card.Heart and (urgent or cheap(p,i))then
   local w=Q.cost(p,i)
   if cheap(p,i)then w=math.min(w,2)end
   if c.name~="peach" and w<price then chosen,price=i,w end
  end
 end
 return chosen
end
-- After a public failed bluff prefer the same face if it is a real heart.
-- Never reuse a prior target or make a response-only card a play.
local function follow(p)
 if not exposed or p.phase~=Player.Play or p.room.current~=p then return end
 local best,score
 for _,i in ipairs(p:getCardIds("h"))do
  local c=card(i)
  if c.suit==Card.Heart and eligible(c) and p:canUse(c) then
   local name=c.name
   local value,target
   if name=="ex_nihilo" then value,target=12,p
   elseif name=="peach"and p:isWounded() then value,target=p.hp==1 and 50 or 11,p
   elseif (name==exposed or name=="snatch" or name=="dismantlement") and
      (name=="duel"or name=="snatch"or name=="dismantlement"or c.trueName=="slash")then
    target=Q.bestEnemy(p,function(t)
     if name=="duel" and t:getHandcardNum()>1 then return false end
     if (name=="snatch" or name=="dismantlement")and t:isAllNude()then return false end
     return p:canUseTo(c,t)
    end)
    value=7
   end
   if target and p:canUseTo(c,target) then
    value=value+(name==exposed and 20 or 0)
    if not score or value>score then score=value;best={i,name,target.id}end
   end
  end
 end
 if best then return cast(best[1],best[2],{best[3]},"follow","play")end
end
local function pause(p,name)
 if exposedTurn==tick or (name=="peach"and failedRescue and failedRescue==Q.event(p,GameEvent.Dying)) then
  z.stopped=z.stopped+1;return true
 end
 return false
end

local function roll()
 if testRoll then return testRoll() end
 bluffSeed=bluffSeed*48271%2147483647
 return bluffSeed/2147483647
end
local function chance(p,i,name,benefit)
 local count,weak=0,0
 for _,v in ipairs(p.room.alive_players)do
  if v~=p and not P.friend(p,v)then
   if v.hp<=1 then weak=weak+1 else count=count+(v.hp==2 and .6 or 1) end
  end
 end
 local q=0
 for _,v in ipairs(recent)do if v~="U"then q=q+1 end end
 local suspect=(name=="ex_nihilo" or name=="peach") and .46 or .18
 local risk=1-(1-suspect)^count
 -- Discount the upside at low odds. Keep costs, candidate order and legal replies unchanged.
 local value=1
 if risk>.5 then
  value=math.max(.12,((1-risk)/.5)^(name=="peach" and 2 or 1))
 end
 local margin=(1-risk)*benefit-(cheap(p,i) and .38 or .88)-count*suspect*.68
 if name=="peach" and p.hp<=0 then
  -- Dying with no natural response: take the last chance in a duel.
  local base=budget==0 and .96 or .83
  return base*math.max(.55,1-.16*math.max(0,count-1))*value
 end
 if margin<=0 then return 0 end
 local rate=.21+.19*margin+.09*math.min(weak,2)-.035*q
 if recent[1]=="T" then rate=rate+.18 elseif recent[1]=="F" then rate=rate*.22 end
 if budget==1 then rate=rate*.58 end
 local normal=math.min(.89,math.max(.025,rate))*value
 if name=="peach" then return normal*(.7-.45*risk) end
 if name=="ex_nihilo" then return normal*(.8-.6*risk) end
 return normal
end
local function gamble(p,i,name,benefit)
 local rate=chance(p,i,name,benefit)
 z.consider=z.consider or {}
 local v=roll()
 table.insert(z.consider,{turn=tick,idx=budget+1,face=name,rate=rate,r=v})
 return v<rate
end
local function probe(p)
 if budget>=2 or probeTurn==tick*3+budget then return end
 local i=spare(p,false)
 if not i then return end
 probeTurn=tick*3+budget
 local choices=p:getHandcardNum()<=2 and {"ex_nihilo","snatch","duel"} or {"snatch","ex_nihilo","duel"}
 for _,name in ipairs(choices)do
  if card(i).name~=name then
   local c=Fk:cloneCard(name);c:addSubcard(i);c.skillName=s.name
   local t
   if name=="ex_nihilo"then
    if p:getHandcardNum()<=3 and p:canUseTo(c,p)then t=p end
   else
    t=Q.bestEnemy(p,function(v)
     return p:canUseTo(c,v) and (name=="snatch"and not v:isAllNude() or name=="duel"and v:getHandcardNum()<=1)
    end)
   end
   if t and chance(p,i,name,2)>0 then
    if gamble(p,i,name,2)then return cast(i,name,{t.id},"probe","play")end
    return
   end
  end
 end
end
local prior=SmartAI.handlePlayCard
function SmartAI:handlePlayCard()
 local p=self.player
 if not own(p) or budget>=2 or not available(p)or not table.contains(self:getEnabledSkills(),s.name)then return prior(self)end
 local counter=follow(p);if counter then return counter end
 local ans=prior(self)
 if ans and ans~=""and ans~="__cancel"then return truthful(p,ans,"play")end
 return probe(p) or ans
end
local function reply(ai,data,base,how)
 local p=ai.player
 if not own(p)then return base(ai,data)end
 local pattern,prompt=data[2]or "",data[3]or ""
 local u=Q.event(p,GameEvent.UseCard)
 local atk=pattern=="jink" and u and u.card and u.card.trueName=="slash"
 local rec
 if atk then
  z.defense=z.defense or {}
  if not u.lyney_attack_index then threats=threats+1;u.lyney_attack_index=threats end
  rec={tick=tick,attack=u.lyney_attack_index,hp=p.hp,left=2-budget,action="pass"}
  table.insert(z.defense,rec)
 end
 local enabled=budget<2 and available(p)and table.contains(ai:getEnabledSkills(),s.name)
 local ans=base(ai,data)
 local natural=type(ans)=="table"and type(ans.card)=="number"and card(ans.card)
 if rec and natural then rec.action="normal" end
 if not enabled or prompt:startsWith("#jijiang-ask:")or prompt:startsWith("#hujia-ask:")then return ans end
 local j
 if pattern=="jink"then
  for _,id in ipairs(p:getCardIds("h"))do
   if card(id).name=="jink" and (not j or card(id).suit==Card.Heart)then j=id end
  end
  if rec then rec.real=j and card(j).suit==Card.Heart and "heart"or j and "plain"or "none" end
 end
 if atk and j and card(j).suit==Card.Heart and budget==0 and not fakeJ and u.from and
   (u.from:hasSkill("#crossbow_skill")or u.from:hasSkill("paoxiao")or u.from:hasSkill("ex__paoxiao")or u.from:getHandcardNum()>=4) then
  local amount=1+(u.additionalDamage or 0)
  if p.hp>amount+1 and u.from:getHandcardNum()>0 then
   local id=spare(p,false)
   if id and card(id).name~="jink" and #p:getViewAsCardNames(s.name,{"jink"},{id})>0 and gamble(p,id,"jink",1.25)then
    rec.action="bait";return cast(id,"jink",{},"bait",how)
   end
  end
 end
 if ans and ans~=""and ans~="__cancel"then
  local a=truthful(p,ans,how)
  if rec and a~=ans then rec.action="heart" end
  return a
 end
 local name
 if pattern=="jink"or pattern=="slash"then name=pattern
 elseif pattern:startsWith("peach")then
  local dy=Q.event(p,GameEvent.Dying)
  if dy and P.friend(p,dy.who)then name="peach"end
 end
 if not name then return ans end
 local real=table.find(p:getCardIds("h"),function(i)return card(i).trueName==name and card(i).suit==Card.Heart end)
 if real and #p:getViewAsCardNames(s.name,{card(real).name},{real})>0 then
  if rec then rec.action="heart"end
  return cast(real,card(real).name,{},"heart",how)
 end
 if j and not p:prohibitUse(card(j))and not p:prohibitResponse(card(j))then
  if rec then rec.action="normal" end
  return {card=j,targets={}}
 end
 if name=="jink" and fakeJ then z.stopped=z.stopped+1;return ans end
 if name=="peach" and failedRescue and failedRescue==Q.event(p,GameEvent.Dying)then return ans end
 if table.find(p:getCardIds("h"),function(i)return card(i).trueName==name end)then return ans end
 local urgent=p.hp<=1 or name=="peach" or (atk and p.hp<=1+(u.additionalDamage or 0))
 local i=spare(p,urgent)
 if i and #p:getViewAsCardNames(s.name,{name},{i})>0 and gamble(p,i,name,urgent and 5 or 1.65)then
  if rec then rec.action="bluff"end
  return cast(i,name,{},urgent and "urgent"or "bluff",how)
 end
 return ans
end
local prevUse,prevResp=SmartAI.handleAskForUseCard,SmartAI.handleAskForResponseCard
function SmartAI:handleAskForUseCard(data)return reply(self,data,prevUse,"use")end
function SmartAI:handleAskForResponseCard(data)return reply(self,data,prevResp,"response")end
Q.magic={chance=chance,roll=function(fn)testRoll=fn end,follow=follow,pause=pause,name=s.name,mark=spent,stats=function()return z end,override=function(cb)collect=cb end,truthful=truthful,cheap=cheap,spare=spare,probe=probe,question=question}

