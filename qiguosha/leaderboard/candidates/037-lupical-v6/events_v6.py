"""事件计分。各项按实际产出累加，不按拥有的特性个数取均值。"""
from fractions import Fraction as F
from collections import Counter,defaultdict

SIDE={"lord":0,"loyalist":0,"rebel":1,"renegade":2}
VERSION='v6-events-duel-ban6'
DEFAULT=(70,10,20)
CONTROL=(80,10,10)
UNITS={'damage':F(1),'kill':F(1),'friendly':F(-1),'self_heal':F(3,4),'ally_heal':F(1),
       'rescue':F(1,2),'self_prevent':F(3,4),'ally_prevent':F(1),'assist':F(1,2),
       'deny_dodge':F(1,2),'combined':F(3,4),'self_draw':F(1,4),'ally_draw':F(3,10),
       'strip':F(3,10),'steal':F(1,2),'skip_draw':F(1,2),'skip_play':F(3,4)}
def units(roles,events):
    """从已结算事件生成分项，座位号从 1 开始。助攻按根事件、出手人和受击人去重。"""
    if events is None:raise ValueError('需要已核对的事件记录')
    n=len(roles);score=[Counter() for _ in roles];assists=defaultdict(dict);seen=set()
    def seat(i):
        if type(i)!=int or not 1<=i<=n:raise ValueError('座次非法')
        return SIDE[roles[i-1]]
    for x in events:
        a,t,e,k,m=(x[q]for q in ('actor','target','event','kind','amount'))
        same=seat(a)==seat(t)
        if type(e)!=int or e<1 or type(m)!=int or m<0:raise ValueError(x)
        if m==0:continue
        def grant(key,count=m):score[a-1][key]+=UNITS[key]*count
        if k=='damage':
            if a!=t:grant('friendly' if same else 'damage')
        elif k=='heal':
            if same:grant('self_heal' if a==t else 'ally_heal')
        elif k=='rescue':
            if same and a!=t and (e,t,k)not in seen:
                grant(k,1);seen.add((e,t,k))
        elif k in ('prevent','shield'):
            if same:grant('self_prevent' if a==t else 'ally_prevent')
        elif k=='draw':
            if same:grant('self_draw' if a==t else 'ally_draw')
        elif k in ('strip','steal','skip_draw','skip_play'):
            if not same:
                if k.startswith('skip_'):
                    if (e,t,k)not in seen:grant(k,1);seen.add((e,t,k))
                else:grant(k)
        elif k in ('assist_damage','deny_dodge'):
            ally=x['ally']
            if seat(ally)!=seat(a) or a==ally or same:continue
            claim=assists[e,ally,t].setdefault(a,{})
            claim[k]=max(claim.get(k,0),m if k=='assist_damage' else 1)
        else:raise ValueError('未知事件 '+str(k))
    for by_actor in assists.values():
        parts={}
        for a,claims in by_actor.items():
            m=claims.get('assist_damage',0);block=bool(claims.get('deny_dodge'))
            if m and block:parts[a]=('combined',UNITS['combined']+UNITS['assist']*(m-1))
            elif m:parts[a]=('assist',UNITS['assist']*m)
            else:parts[a]=('deny_dodge',UNITS['deny_dodge'])
        # 一次命中的不同证据合计最多 0.75，额外伤害每点另计 0.5。
        total=sum(x[1]for x in parts.values())
        cap=UNITS['combined']+UNITS['assist']*(max(1,max(c.get('assist_damage',0)for c in by_actor.values()))-1)
        for a,(k,x)in parts.items():score[a-1][k]+=x*min(total,cap)/total
    return score
def details(g,events):
    rows=units(g['roles'],events)
    for i,r in enumerate(rows):
        r['kill']=enemy_kills(g,i)*UNITS['kill']
    return rows
def per_seat(g,events):
    rows=details(g,events);n=len(rows)
    return [sum(r.values())*F(n,max(n,g['turn_count']))for r in rows]

def enemy_kills(g,i):
    """The summary contains numeric victim IDs and the players' numeric screen names."""
    a=g['summary'][i]
    by_id={int(x['scname']):n for n,x in enumerate(g['summary'])}
    if len(by_id)!=len(g['summary']) or len(a['killList'])!=a['kill']:
        raise ValueError('invalid seat or kill list: '+g['match'])
    n=0
    camp={'lord':0,'loyalist':0,'rebel':1,'renegade':2}
    r=g['roles'][i]
    for ident in a['killList']:
        j=by_id[int(ident)];victim=g['roles'][j]
        if i==j or camp[r]==camp[victim]:continue
        if r=='renegade' and victim=='lord' and a['win']!='Game Win':continue
        n+=1
    return n

def weighted(values,weights):
    if len(weights)!=3 or sum(weights)!=100 or any(w<0 for w in weights):raise ValueError('非法权重')
    return sum(F(t)*w for t,w in zip(values,weights))

def points(triple,medians,weights=DEFAULT):
    return 60*weighted(triple,weights)/weighted(medians,weights)
def collect(g):
    p=g['ol_ai_events']['v6']
    if not p['ready'] or not p['assists']:raise ValueError('缺少 V6 事件')
    events=p['events']
    for i,x in enumerate(g['summary'],1):
        if sum(t['amount'] for t in events if t['actor']==i and t['kind']=='damage')!=x['damage']:raise ValueError('伤害校验失败')
    return per_seat(g,events)
