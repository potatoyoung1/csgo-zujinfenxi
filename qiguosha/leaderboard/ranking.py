# coding: utf-8
"""七国杀云端双榜。仅处理显式提供的模拟赛程与逐席分，不依赖游戏客户端。"""
import argparse, csv, gzip, hashlib, json, os, re, sqlite3, sys
import tempfile, shutil, zlib, random, itertools
from pathlib import Path
from bisect import bisect_left,bisect_right
from collections import Counter,defaultdict
from functools import lru_cache
from fractions import Fraction as F
from statistics import median
if not __debug__:
    raise RuntimeError("必须开启断言，禁止 python -O")
import numpy as np
sc=sys.modules[__name__]
ALL=['native','fixed','live']
ROLES=['lord','loyalist','rebel','renegade']
MODE_WEIGHTS={'duel':10,'identity-5':50,'identity-8':40}
ROLE_WEIGHTS={'identity-5':dict(zip(ROLES,[27,23,20,30])),'identity-8':dict(zip(ROLES,[30,23,15,32]))}
MODES=list(MODE_WEIGHTS)
ANCHOR_SCORE=60
FIELDS='win late2 enemyKills damage damaged kill healing alive late turns'.split()
ST={}
NAMES={}
def load(p):return json.loads(Path(p).read_text(encoding='utf-8-sig'))
def write(p,x):
    p.parent.mkdir(exist_ok=True,parents=True)
    p.write_text(x,encoding='utf8')
def dump(p,v):write(p,json.dumps(v,indent=2,ensure_ascii=False,allow_nan=False)+'\n')
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def lines(p):
    with (gzip.open if str(p).endswith('.gz') else open)(p,'rt',encoding='utf-8')as f:
        for l in f:yield json.loads(l)
def zseed(*a):return int(hashlib.sha256(json.dumps(a,ensure_ascii=False).encode()).hexdigest()[:14],16)
def label(h,names):return ("★ " if h.startswith("genshin/") else "")+names[h]
def fmt(v):return f"{float(v):.1%}"
def weighted_win_rate(win_rates):return sum(weight * win_rates[mode] for mode, weight in MODE_WEIGHTS.items()) / 100
VERSION='v4-80-10-10'
RULES=('胜负 80%，末段存活 10%，实战贡献 10%。单挑、五人、八人在胜负和贡献中占 10%、50%、40%。'
       '胜负按主、忠、反、内加权，五人局为 27%、23%、20%、30%，八人局为 30%、23%、15%、32%。'
       '末段存活只统计五人和八人局的非主公场次，按 5∶4 合并。落败内奸存活至末段计半。')
METHOD=('存活至终局或在最后三个角色回合内阵亡，算进入末段。主公从存活项的分子和分母同时移除。'
        '同一模式内每场非主公出场等权。败局内奸进入末段得 0.5，其余进入末段得 1，早出局得 0。'
        '贡献按每局的伤害、本人提供的治疗和有效击杀各计 1 点，按整局时长折算为每桌轮产出。'
        '用 57 原将同模式、同身份的出场记录计算百分位，单挑按先后手分组，同值取中间位置。'
        '同阵营击杀和自杀不计奖励，内奸击杀主公只有获胜时才计。'
        '历史记录只提供伤害和治疗的合计，无法剔除友伤和对敌治疗。暂未计入闪避、控制和保护。')
def role_at(g,i):
    if g['mode']=='duel':return 'first' if i==0 else 'second'
    return g['roles'][i]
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
def production(g,i,kills):
    a=g['summary'][i];size=len(g['summary'])
    return F((a['damage']+a['recoverBy']+kills)*size,max(size,g['turn_count']))
def percentile(values,y):
    # Midrank on [0,1]. A record of zero remains a tie with the zero-output cohort.
    return F(bisect_left(values,y)+bisect_right(values,y),2*len(values))
def late_credit(g,i):
    role=role_at(g,i)
    if role in ('first','second','lord'):return None
    end=g['ending'][i];death=end.get('death_turn')
    if not end['alive'] and (death is None or death<=g['turn_count']-3):return F(0)
    return F(1,2) if role=='renegade' and g['summary'][i]['win']=='Game Lose' else F(1)
def score_components(groups):
    duel=groups['duel']['all']
    rates={'duel':F(duel['wins'],duel['valid'])}
    late=F(0)
    for m,weights in ROLE_WEIGHTS.items():
        allrow=groups[m]['all']
        rates[m]=sum(F(w,100)*F(groups[m][r]['wins'],groups[m][r]['valid'])for r,w in weights.items())
        if allrow['late_eligible']!=allrow['valid']-groups[m]['lord']['valid']:
            raise ValueError('incorrect number of non-lord seats')
        late+=F(MODE_WEIGHTS[m],90)*F(allrow['late_half_units'],2*allrow['late_eligible'])
    return rates,late
def contribution(groups):
    return sum(F(w,100)*F(groups[m]['all']['contribution_total'])/groups[m]['all']['valid']
               for m,w in MODE_WEIGHTS.items())
def composite_score(win,late,impact):return 80*win+10*late+10*impact
def score(groups):
    rates,late=score_components(groups);win=weighted_win_rate(rates)
    return composite_score(win,late,contribution(groups)),win,late
def median_calibration(heroes,source):
    components=[score_components(row)for row in heroes.values()]
    wins={m:median(r[m]for r,l in components)for m in MODE_WEIGHTS}
    late=median(l for r,l in components)
    credit=median(contribution(row)for row in heroes.values())
    win=weighted_win_rate(wins)
    return dict(version=VERSION,source=source,hero_count=len(heroes),anchor_score=ANCHOR_SCORE,
                mode_win_medians={m:str(x)for m,x in wins.items()},weighted_win=str(win),
                late_survival_median=str(late),contribution_median=str(credit),
                raw_anchor=str(composite_score(win,late,credit)),weights=[80,10,10])
def raw_ranking(stats):
    values={h:score(g)for h,g in stats.items()}
    rows={}
    for i,h in enumerate(sorted(values,key=lambda h:(-values[h][0],-values[h][1],h)),1):
        rates,late=score_components(stats[h]);raw,win,_=values[h]
        rows[h]=dict(hero=h,rank=i,raw=float(raw),weighted_win=float(win),weighted_late=float(late),
                     contribution=float(contribution(stats[h])),rates={m:float(v)for m,v in rates.items()},
                     n={m:stats[h][m]['all']['valid']for m in MODE_WEIGHTS})
    return rows
def compute(st,cal):
    if cal.get('version')!=VERSION:raise ValueError('Cannot mix scoring versions')
    rows=raw_ranking(st)
    scale=F(cal['anchor_score'])/F(cal['raw_anchor'])
    for h,x in rows.items():
        points,win,late=score(st[h])
        x.update(points=float(points*scale),win_points=float(80*win*scale),
                 survival_points=float(10*late*scale),contribution_points=float(10*contribution(st[h])*scale))
    if any(not h.startswith('genshin/')for h in rows):
        for h,x in rows.items():x['vs_original']=1+sum(not k.startswith('genshin/')and y['points']>x['points']for k,y in rows.items())
    return rows
def medtext(cal):
    show=lambda x:f"{float(F(x)):.3%}"
    return '、'.join(show(cal['mode_win_medians'][m])for m in MODE_WEIGHTS)+'，末段存活项为 '+show(cal['late_survival_median'])+'，贡献项为 '+show(cal['contribution_median'])
def displayrow(x):
    return f"{x['points']:.2f} | "+' | '.join(fmt(x['rates'][m])for m in MODE_WEIGHTS)+' | '+fmt(x['weighted_late'])+' | '+fmt(x['contribution'])
def csvfile(file,stats,scores,names):
    with file.open('w',encoding='utf-8-sig',newline='')as f:
        w=csv.writer(f)
        w.writerow(['名次','武将','分数','模式','身份或位置','局数','胜','负','和','胜率','场均伤害','场均承伤','场均治疗','场均击杀','终局存活率','原始末段存活率','末段计分样本','末段存活项','有效击杀总数','实战贡献项'])
        for h,entry in sorted(scores.items(),key=lambda i:i[1]['rank']):
            for m in MODE_WEIGHTS:
                for role,v in stats[h][m].items():
                    w.writerow([entry['rank'],label(h,names),round(entry['points'],3),m,role,v['valid'],v['wins'],v['losses'],v['draws'],v['win_rate'],v['damage'],v['damaged'],v['healing'],v['kill'],v['alive'],v['late'],v['late_eligible'],v['survival_credit'],v['effective_kills'],v['contribution']])

def aggregate(obs,r):
 n=len(obs);wins=sum(x[0]for x in obs);credit=sum(x[2]for x in obs);u=sum(x[1]for x in obs)
 eligible=n if r not in ('lord','first','second','duel')else 0
 sums=[sum(x[j]for x in obs) for j in range(4,10)]
 return dict(recorded=n,valid=n,wins=wins,draws=0,losses=n-wins,win_rate=round(wins/n,6),
  **dict(zip(['damage','damaged','kill','healing','alive','late'],[round(a/n,4)for a in sums])),
  late_eligible=eligible,late_half_units=u,survival_credit=u/(2*eligible) if eligible else None,
  effective_kills=sum(x[3]for x in obs),contribution_total=str(credit),contribution=float(credit/n))
def stats(a):
 groups={}
 for m in MODES:
  sets={r:rows for (mode,r),rows in a.items()if m==mode}
  groups[m]={r:aggregate(rows,r)for r,rows in sets.items()}
  total=aggregate([x for rows in sets.values()for x in rows],m)
  if m!='duel':
   total['late_eligible']-=len(sets['lord']);total['survival_credit']=total['late_half_units']/(2*total['late_eligible'])
  groups[m]['all']=total
 return groups
def independent(a,scale,rng=None):
 # Rebuild the weighted estimate by seat. Bootstrap the complete win/late/production tuple together.
 score=0.;boot=np.zeros(2000)
 for m,wm in zip(MODES,[.1,.5,.4]):
  roles=['first','second']if m=='duel'else ROLES
  n=sum(len(a[m,r])for r in roles)
  weights=[len(a[m,r])/n for r in roles]if m=='duel'else ([.27,.23,.20,.30]if m=='identity-5'else [.30,.23,.15,.32])
  for r,w in zip(roles,weights):
   o=a[m,r];c=80*wm*w/len(o);d=10*wm/n
   e=0 if m=='duel'or r=='lord'else 5*wm/.9/(n-len(a[m,'lord']))
   values=np.array([scale*(x[0]*c+x[1]*e+float(x[2])*d) for x in o])
   score+=values.sum()
   if rng is not None:boot+=values[rng.integers(0,len(o),size=(2000,len(o)))].sum(axis=1)
 return float(score),[float(v)for v in np.quantile(boot,[.025,.975])]
def results(rows,dist,smoke=False):
 @lru_cache(None)
 def mid(m,r,x):return sc.percentile(dist[m,r],x)
 groups={s:{}for s in ALL};cal={};scores={}
 for (s,h),a in rows.items():
  for (m,r),obs in a.items():
   a[m,r]=sorted([(x[0],x[1],mid(m,r,x[2]),*x[3:])for x in obs])
  groups[s][h]=stats(a)
 cal['native']=cal['fixed']=sc.median_calibration(groups['native'],'57 原将独立扩样 · 固定基准')
 cal['live']=sc.median_calibration(groups['live'],'自制武将互打 · 当期中位数')
 for s in ALL:
  scores[s]=sc.compute(groups[s],cal[s])
  scale=float(F(60)/F(cal[s]['raw_anchor']))
  for h,z in scores[s].items():
   a=rows[s,h];value,ci=independent(a,scale,None if smoke else np.random.default_rng(zseed(s,h,'bootstrap')))
   assert abs(value-z['points'])<1e-8,(s,h,value,z)
   if smoke:continue
   measures=[]
   for batch in range(1,6):
    aa={k:[x for x in o if x[-1]==batch] for k,o in a.items()}
    est=sc.compute({h:stats(aa)},cal[s])[h]['points'];measures.append(est)
   z.update(ci95=ci,halfwidth=(ci[1]-ci[0])/2,batches=measures,extra=sum(x[-1]==6 for o in a.values()for x in o))
   if s=='fixed':z['vs_original']=1+sum(y['points']>z['points']for y in scores['native'].values())
 return groups,cal,scores

LABELS=dict(native='57 原将基准',fixed='自制武将固定分',live='自制互打浮动分')
DIRS=dict(native='fixed',fixed='tests',live='live')
def show(h):return sc.label(h,NAMES)
def ci(z):return '–'.join(f"{v:.2f}" for v in z['ci95'])
def rates(z):return '|'.join(f'{z["rates"][m]:.1%}'for m in MODES)
def nstr(z):return ' / '.join(str(z['n'][m])for m in MODES)
def group(x):return sorted(x,key=lambda h:x[h]['rank'])
def tables(path,groups,cal,scores,counts,errors,previous):
 prior={z['hero']:z for z in previous};rank0={h:i for i,h in enumerate(sorted(prior,key=lambda h:-prior[h]['score']),1)}
 output=[];changes={};rows=[['池','武将','排名','局数','胜负分','末段分','贡献分','合计','下界','上界','半宽','追加局','第一批','第二批','第三批','第四批','第五批']]
 board=['# 七国杀强度总榜','',counts['heading'],'','固定分按 57 位原将的独立对局校准，原将基准状态见本页顶部。互打名次和浮动分只反映自制武将之间的对局。','',
  '[原将基准榜](fixed/强度总榜.md) · [互打榜](live/强度总榜.md) · [计分细则](评分细则.md) · [分批结果](计分拆解.csv) · [新旧对比](新旧对比.md) · [未决局](未决局.md)','',
  '|固定排名|自制武将|固定分|95% 区间|放入原将池 / 58|单挑|五人|八人|固定样本|互打排名|浮动分|95% 区间|互打样本|','|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|']
 diff=['# 与前次生成结果对比','','按上次发布结果对比，浮动分会受到对手池和基准变化的影响。无历史时将显示新增。','','|武将|前次固定分|新固定分|固定排名|互打排名|浮动分|','|---|---:|---:|---:|---:|---:|']
 for s in ALL:
  sub=path/DIRS[s];sub.mkdir(exist_ok=True)
  ss=scores[s];arr=[];md=['# '+LABELS[s],'','[返回总榜](../强度榜.md) · [分身份表现](分身份表现.csv)','','|排名|武将|分数|95% 区间|单挑|五人|八人|样本量（单 / 五 / 八）|','|---:|---|---:|---:|---:|---:|---:|---:|']
  for h in group(ss):
   z=ss[h];q=dict(z)
   if s=='live':q['floating_score']=q.pop('points')
   arr.append(q)
   rows.append([LABELS[s],show(h),z['rank'],sum(z['n'].values()),z['win_points'],z['survival_points'],z['contribution_points'],z['points'],*z['ci95'],z['halfwidth'],z['extra'],*z['batches']])
   md.append(f"|{z['rank']}|{show(h)}|{z['points']:.2f}|{ci(z)}|{rates(z)}|{nstr(z)}|")
  dump(sub/('standings.json'if s=='live'else 'scores.json'),arr)
  if s!='fixed':dump(sub/('浮动基准.json'if s=='live'else '计分基准.json'),cal[s])
  dump(sub/'summary.json',groups[s]);sc.csvfile(sub/'分身份表现.csv',groups[s],ss,NAMES)
  if s!='fixed':write(sub/'强度总榜.md','\n'.join(md)+'\n')
 for h in group(scores['fixed']):
  a=scores['fixed'][h];l=scores['live'][h];name=NAMES[h];f='tests/'+name+'.md'
  row=dict(hero=h,score=a['points'],position_of_58=a['vs_original'],rank_in_league=l['rank'],floating_score=l['points'],report=f,ci95=a['ci95'],floating_ci95=l['ci95'],fixed_rank=a['rank'])
  row.update(fixed_n=a['n'],live_n=l['n'],provisional=counts['provisional']);output.append(row);p=prior.get(h);changes[h]=dict(old=p,new=row,previous_fixed_rank=rank0.get(h),fixed_rank=a['rank'])
  if not p:diff.append(f"|{show(h)}|新增|{a['points']:.2f}|{a['rank']}|{l['rank']}|{l['points']:.2f}|")
  else:diff.append(f"|{show(h)}|{p['score']:.2f}|{a['points']:.2f}|{rank0[h]} → {a['rank']}|{p['rank_in_league']} → {l['rank']}|{p['floating_score']:.2f} → {l['points']:.2f}|")
  board.append(f"|{a['rank']}|[{show(h)}]({f})|**{a['points']:.2f}**|{ci(a)}|{a['vs_original']}|{rates(a)}|{sum(a['n'].values())}|{l['rank']}|{l['points']:.2f}|{ci(l)}|{sum(l['n'].values())}|")
  lines=['# '+show(h),'',counts['heading'],'',f"固定分 **{a['points']:.2f}**，单独加入原将池排第 {a['vs_original']} / 58。互打第 {l['rank']}，浮动分 **{l['points']:.2f}**。",'','|环境|95% 区间|单挑|五人|八人|有效局（单 / 五 / 八）|补样|','|---|---:|---:|---:|---:|---:|---:|']
  for s,z in [('fixed',a),('live',l)]:lines.append(f"|{LABELS[s]}|{ci(z)}|{rates(z)}|{nstr(z)}|{z['extra']}|")
  lines+=['','|环境|第一批|第二批|第三批|第四批|第五批|','|---|---:|---:|---:|---:|---:|']
  for s,z in [('fixed',a),('live',l)]:lines.append('|'+LABELS[s]+'|'+'|'.join(f'{v:.2f}' for v in z['batches'])+'|')
  lines+=['','|对手池|模式|身份|有效局|胜率|场均伤害|场均承伤|场均治疗|场均击杀|终局存活|','|---|---|---|---:|---:|---:|---:|---:|---:|---:|']
  for s in ['fixed','live']:
   for m,mode in zip(MODES,['单挑','五人','八人']):
    for r,title in zip(['first','second'],['先手','后手']) if m=='duel'else zip(ROLES,['主公','忠臣','反贼','内奸']):
     v=groups[s][h][m][r]
     lines.append(f"|{LABELS[s]}|{mode}|{title}|{v['valid']}|{v['win_rate']:.1%}|{v['damage']:.2f}|{v['damaged']:.2f}|{v['healing']:.2f}|{v['kill']:.2f}|{v['alive']:.1%}|")
  write(path/f,'\n'.join(lines+['','[返回总榜](../强度榜.md) · [计分细则](../评分细则.md)','']))
 with (path/'计分拆解.csv').open('w',encoding='utf-8-sig',newline='')as fp:csv.writer(fp).writerows(rows)
 board+=['','五人、八人胜率按身份加权。区间按本次基准固定后估计，临近名次可能互换。单将页列出五批结果、补样和各身份表现。','']
 write(path/'强度榜.md','\n'.join(board));write(path/'新旧对比.md','\n'.join(diff)+'\n')
 dump(path/'results.json',output);dump(path/'changes.json',changes)
 md=['# 计分细则','',sc.RULES,'',sc.METHOD,'',
 '每对单挑三场，双方各先手一场，第三场按原赛程轮换。五人目标为每将每身份 250 场，八人 200 场。开局前按身份配额指定计分席位，同桌其他人完整参战。复用旧局时根据阵容和历史赛程分配席位，不按胜负筛选。三种模式的计划均须覆盖全部同池对手。','',
 '五批单独展示，均按同一最终标尺计算，不含后续补样。按模式与身份分层，单挑按先后手分层，每层按局对胜负、末段存活和贡献联合有放回抽取 2,000 次。取第 2.5 和 97.5 百分位。区间以本次 AI、固定标尺和对手池为条件，不包含 AI 偏差、基准重估和同桌名次相关性。','',
 '基础样本区间半宽大于 3 分时，该池该将列入追加计划，最多追加一轮，五人每身份 50 局，八人每身份 40 局。达到上限后如实保留误差。采用自适应补样，区间为近似估计。超限和异常不计分。补局须保留原座位、身份和对手，并使用预定后备种子。','',
 '57 位原将互打后，以各模式胜率、末段项和贡献项各自的中位数合成 60 分基准，是否锁定见总榜。自制固定分仅计该将对原将的成绩。自制互打单独取当期中位数，贡献百分位仍参照原将。','',
 f"基准原始值 {float(F(cal['native']['raw_anchor'])):.6f}，浮动原始值 {float(F(cal['live']['raw_anchor'])):.6f}。",'','[返回总榜](强度榜.md)','']
 write(path/'评分细则.md','\n'.join(md))
 err=['# 排除的对局','',f'共 {len(errors)} 局，全部保留编号和种子，不计入正常胜负。','','|环境|批次|场次|种子|模式|原因|','|---|---:|---|---:|---|---|']
 for s,b,k,seed,m,t in errors:err.append(f'|{LABELS[s]}|{b}|{k}|{seed}|{m}|{t}|')
 write(path/'未决局.md','\n'.join(err)+'\n')
 return output

# Cloud input adapters. Original results are not embedded in this program.
def base_plan(folder):
    from rebuild_base import records
    plan={};cloud=set()
    for (i,s,b,p,mask),sent in records(folder):
        assert i not in plan
        plan[i]=[s,b,p,mask]
        if sent:cloud.add(i)
    assert len(cloud)==82257 and set(plan)==set(range(114437))
    return plan,cloud

def check_entry(row,a):
    s,b,p,mask=row;m=p['mode'];seats=p['seats'];n=len(seats)
    assert s in ALL and b in range(1,7) and n=={'duel':2,'identity-5':5,'identity-8':8}[m]
    assert len(set(t['hero']for t in seats))==n and seats[0]['role']=='lord'
    assert Counter(t['role']for t in seats)==Counter({k:v for k,v in zip(ROLES,{2:[1,0,1,0],5:[1,1,2,1],8:[1,2,4,1]}[n]) if v})
    custom=[i for i,t in enumerate(seats)if t['hero'].startswith('genshin/')]
    assert len(custom)==dict(native=0,fixed=1,live=n)[s]
    if s=='fixed':assert mask==custom
    assert len(set(mask))==len(mask) and all(0<=j<n for j in mask)
    if a is None:return
    assert set(a)=={str(j)for j in mask}
    for j in mask:
        w,u,k,d,dm,kill,heal,alive,late,t=a[str(j)]
        r=seats[j]['role']
        assert all(isinstance(v,int) and v>=0 for v in a[str(j)])
        assert w in (0,1)and alive in (0,1)and late in (0,1)and k<=kill and t>0
        assert u==(0 if n==2 or r=='lord'else (1 if r=='renegade'and not w else 2)*late)
    assert len({v[-1]for v in a.values()})<=1

def from_db(path,plan,expected,allow_missing,check_base=None):
    out={}
    with sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True)as db:
        db.execute('BEGIN')
        if check_base:
            assert db.execute('SELECT base FROM roster_replay').fetchall()==[(check_base,)]
        for i,b,s,m,st in db.execute('select idx,batch,scope,mode,status from played'):
            assert i in expected and i not in out
            a=plan[i];assert (s,b,m)==(a[0],a[1],a[2]['mode'])
            out[i]={} if st=='decided'else None
        for i,h,j,flag,feat in db.execute('select idx,hero,seat,scored,features from seats'):
            row=plan[i]
            assert h==row[2]['seats'][j]['hero']and flag==int(j in row[3])
            if flag and out[i] is not None:
                assert str(j)not in out[i]
                out[i][str(j)]=json.loads(feat)
    assert set(out)==expected-set(allow_missing),(path,len(out),len(expected),sorted(expected-set(out))[:8])
    for i,v in out.items():check_entry(plan[i],v)
    return {i:v for i,v in out.items()if v is not None}

def from_catalog(spec,plan,expected,allow_missing,root):
    path=Path(spec['catalog']);c=load(path)
    if 'catalog_sha256'in spec:assert sha(path)==spec['catalog_sha256']
    if 'id'in spec:assert c['batch_id']==spec['id']
    if 'input_commit'in spec:assert c['input_commit']==spec['input_commit']
    if 'input'in spec:
        assert c['schedule_sha256']==sha(Path(spec['input'])/'schedule.jsonl')
        if 'checks'in c:
            cfg=load(Path(spec.get('config',Path(spec['input'])/'config.json')))
            assert c['checks']=={str(r[0]):v for r,v in cfg['checks']}
    assert c['planned']==len(expected) and c['recorded']==len(expected)-len(allow_missing)
    seen=set();out={}
    for part in c['parts']:
        ids=set(part['indices'])
        assert len(ids)==part['recorded']==len(part['indices'])and not seen&ids and ids<=expected
        assert all(plan[i][1]==part['batch']for i in ids)
        seen.update(ids)
        code=part['sha256']['scores.jsonl.gz']
        assert re.fullmatch('[0-9a-f]{64}',code)
        file=(root/part['path']/'scores.jsonl.gz').resolve()
        assert root.resolve() in file.parents
        if not file.exists()and 'cache'in spec:file=Path(spec['cache'])/(code+'.gz')
        assert sha(file)==code,file
        items=iter(lines(file));hdr=next(items)
        assert hdr['fields']==FIELDS and hdr['version']==c['version']==part.get('version',c['version'])
        count=0
        for i,values in items:
            assert i in ids and i not in out
            check_entry(plan[i],values);out[i]=values;count+=1
        assert count==part['decided']
    assert seen==expected-set(allow_missing)and len(out)==c['status_counts']['decided']
    return out

def take(spec,plan,ids,root):
    exceptions=spec.get('missing',[])
    assert len(exceptions)==len(set(exceptions))and set(exceptions)<=ids
    if 'catalog'in spec:return from_catalog(spec,plan,ids,exceptions,root)
    return from_db(Path(spec['db']),plan,ids,exceptions)

def read_inputs(cfg):
    root=Path(cfg.get('root','.')).absolute();folder=Path(cfg['plans'])
    plan,cloud=base_plan(folder)
    data=take(cfg['base'],plan,cloud,root)
    data.update(from_db(Path(cfg['rebuild_db']),plan,set(plan)-cloud,cfg.get('isolated_rebuild',[]),sha(folder/'index.json')))
    history=[];used=set()
    for spec in cfg['updates']:
        key=spec['id'];assert key not in used;used.add(key)
        inp=Path(spec['input']);path=inp/'schedule.jsonl'
        if 'schedule_sha256'in spec:assert sha(path)==spec['schedule_sha256']
        block={}
        for i,s,b,p,mask in lines(path):
            assert i not in block;block[i]=[s,b,p,mask]
            check_entry(block[i],None)
        assert block
        scores=take(spec,block,set(block),root)
        kind=spec['kind']
        audit=dict(batch=key,kind=kind,total=len(block),decided=len(scores),schedule=sha(path))
        if 'catalog'in spec:audit['catalog_sha256']=sha(Path(spec['catalog']))
        if kind=='append':
            start=len(plan);assert set(block)==set(range(start,start+len(block)))
            assert all(r[0]!='native'for r in block.values())
            plan.update(block);data.update(scores)
            slots=set();swaps=inp/'seat-swaps.jsonl'
            if 'swaps_sha256'in spec:assert sha(swaps)==spec['swaps_sha256']
            for i,j,k,t in lines(swaps):
                assert i<start and k in block and (k,t)not in slots
                a,v=plan[i],plan[k]
                assert a[:2]==v[:2]and a[0]=='live'and a[2]['mode']==v[2]['mode']!='duel'
                assert all(a[2]['seats'][j][x]==v[2]['seats'][t][x]for x in ['hero','role'])
                assert j in a[3]and t in v[3]
                a[3].remove(j);slots.add((k,t))
                if i in data:del data[i][str(j)]
            audit.update(swaps=len(slots),swaps_sha256=sha(swaps))
        elif kind=='replace':
            mapping=inp/'original-indices.jsonl'
            want={i for i,(_,_,p,_)in plan.items()if any(x['hero']in spec['heroes']for x in p['seats'])}
            seen=set();covered=set()
            for j,i,*other in lines(mapping):
                assert j in block and j not in seen and i not in covered and i in want
                a,v=plan[i],block[j]
                assert a[:2]==v[:2]and sorted(a[3])==sorted(v[3])
                assert a[2]['mode']==v[2]['mode']and a[2]['seed']==v[2]['seed']
                assert [(x['hero'],x['role'])for x in a[2]['seats']]==[(x['hero'],x['role'])for x in v[2]['seats']]
                assert a[0]!='native'
                seen.add(j);covered.add(i)
                data.pop(i,None)
                if j in scores:data[i]=scores[j]
            assert seen==set(block)and covered==want
            audit.update(mapping_sha256=sha(mapping))
        else:raise ValueError(kind)
        history.append(audit)
    return plan,data,history

def compile_scores(plan,data,history,cfg,path):
    agg=defaultdict(lambda:defaultdict(list));dist=defaultdict(list)
    quota=Counter();duels=Counter();coverage=defaultdict(set);exclusions=[]
    for i,(s,b,p,mask)in plan.items():
        m=p['mode'];n=len(p['seats']);v=data.get(i)
        check_entry(plan[i],v)
        if v is None:exclusions.append((s,b,str(i)+' · '+p['match'],p['seed'],m,'未决或隔离'))
        for j in mask:
            h=p['seats'][j]['hero'];role=('first'if not j else 'second')if n==2 else p['seats'][j]['role']
            assert re.fullmatch(r'[\w-]+/[\w· -]+',h) and not h.endswith(' ')
            NAMES[h]=('界'if h.startswith('boundary/')else '')+h.split('/')[1]
            if b<=5:
                quota[s,h,m,role,b]+=1
                peers={t['hero']for t in p['seats']}-{h}
                coverage[s,h,m].update(peers)
                if n==2:duels[s,h,next(iter(peers)),j]+=1
            if v is None:continue
            w,u,k,d,dm,kill,heal,alive,late,t=v[str(j)]
            value=F((d+heal+k)*n,max(n,t))
            if s=='native':dist[m,role].append(value)
            agg[s,h][m,role].append((w,u,value,k,d,dm,kill,heal,alive,late,b))
    for a in dist.values():a.sort()
    roster={s:{h for k,h in agg if k==s}for s in ALL}
    assert len(roster['native'])==57 and roster['fixed']==roster['live']and len(dist)==10
    assert len(set(NAMES.values()))==len(NAMES)
    for s in ALL:
        for h in roster[s]:
            peers=roster['native']if s=='fixed'else roster[s]-{h}
            for m in MODES:assert coverage[s,h,m]==peers,(s,h,m,len(coverage[s,h,m]),len(peers))
            for t in peers:assert sorted(duels[s,h,t,j]for j in (0,1))==[1,2],(s,h,t)
            for m,num in zip(MODES[1:],(50,40)):
                for r in ROLES:
                    for b in range(1,6):assert quota[s,h,m,r,b]==num,(s,h,m,r,b,quota[s,h,m,r,b])
    groups,cal,scores=results(agg,dist)
    native_hash=hashlib.sha256()
    for i in sorted(plan):
        if plan[i][0]=='native':
            native_hash.update(json.dumps([i,plan[i],data.get(i)],sort_keys=True,ensure_ascii=False,separators=(',',':')).encode())
    anchor=dict(native_sha256=native_hash.hexdigest(),raw_anchor=cal['native']['raw_anchor'],version=VERSION)
    if cfg.get('reference_lock'):
        assert load(cfg['reference_lock'])==anchor,'Original reference changed'
    dump(path/'reference.json',anchor)
    frozen=bool(cfg.get('reference_lock'))
    assert not frozen or not any(t[0]=='native'for t in exclusions)
    cal['native']['source']='57 原将独立样本中位数'+('（已冻结）'if frozen else '（本期，暂未锁定）')
    counts=dict(planned=len(plan),valid=len(data),scored=sum(bool(v)for v in data.values()),excluded=len(exclusions),
                provisional=bool(exclusions)or not frozen,roster=len(roster['fixed']),updates=history,
                samples=dict(Counter(plan[i][0]for i,v in data.items()if v)),version=VERSION,**anchor_without_version(anchor))
    counts['heading']='**云端 · %d 将**　计划 %s 局，正常完赛 %s 局，计分 %s 局，未决或隔离 %s 局。原将基准%s。'%(counts['roster'],format(len(plan),','),format(len(data),','),format(counts['scored'],','),len(exclusions),'已冻结' if frozen else '按本期已完成样本计算，暂未锁定')
    prev=load(cfg['previous'])if cfg.get('previous')else []
    out=tables(path,groups,cal,scores,counts,exclusions,prev)
    assert len(out)==counts['roster']
    assert [row['fixed_rank']for row in out]==list(range(1,len(out)+1))
    assert sorted(row['rank_in_league']for row in out)==list(range(1,len(out)+1))
    for row in out:
        assert row['position_of_58']==1+sum(y['points']>row['score']for y in scores['native'].values())
    dump(path/'独立验算.json',dict(counts,verified=len(agg),tolerance=1e-8))
    dump(path/'precision.json',{s:[h for h in group(scores[s]) if scores[s][h]['halfwidth']>3 and not scores[s][h]['extra']]for s in ALL})
    if 'compare'in cfg:
        old=load(cfg['compare']);assert len(old)==len(out)
        for x,y in zip(out,old):
            for k in ('hero','fixed_rank','position_of_58','rank_in_league','fixed_n','live_n'):assert x[k]==y[k],(k,x[k],y[k])
            for k in ('score','floating_score','ci95','floating_ci95'):
                assert np.allclose(x[k],y[k],rtol=0,atol=1e-8),(k,x[k],y[k])
        print('verified against prior board:',len(out))
    print(counts['heading'])
def anchor_without_version(x):return {k:v for k,v in x.items()if k!='version'}

def main():
    cli=argparse.ArgumentParser(description='七国杀完整双榜')
    cli.add_argument('config',type=Path)
    cli.add_argument('--out',required=True,type=Path)
    cli.add_argument('--check-input',action='store_true')
    opt=cli.parse_args();cfg=load(opt.config)
    plan,data,hist=read_inputs(cfg)
    print('schedule',len(plan),'decided',len(data),flush=True)
    if opt.check_input:return
    dst=opt.out.absolute()
    assert not dst.exists() or (dst/'独立验算.json').is_file() or not any(dst.iterdir()),'Use a dedicated output directory'
    dst.parent.mkdir(exist_ok=True,parents=True)
    with tempfile.TemporaryDirectory(dir=dst.parent)as tmp:
        stage=Path(tmp)/'board';stage.mkdir()
        compile_scores(plan,data,hist,cfg,stage)
        previous=Path(tmp)/'prior'
        if dst.exists():dst.rename(previous)
        try:stage.rename(dst)
        except Exception:
            if previous.exists():previous.rename(dst)
            raise
if __name__=='__main__':main()
