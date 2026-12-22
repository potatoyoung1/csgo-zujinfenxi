# coding: utf-8
"""Create a union of every affected fixture, then run it once per original index."""
import argparse, hashlib, json, sys, multiprocessing as mp, sqlite3
from pathlib import Path
from ranking import load,lines,base_plan,sha,write,dump,check_entry
HERE=Path(__file__).resolve().parent
TARGETS={'genshin/菲林斯','genshin/伊安珊'}

def select(cfg):
    plan,_=base_plan(Path(cfg['plans']))
    sizes={i:34 for i in plan}
    for item in cfg['updates']:
        if item['kind']=='replace':continue
        folder=Path(item['input']);manifest=load(folder/'manifest.json')
        size=len(load(folder/'config.json')['pools']['live'])
        assert sha(folder/'schedule.jsonl')==manifest['files']['schedule.jsonl']
        assert sha(folder/'seat-swaps.jsonl')==manifest['files']['seat-swaps.jsonl']
        n=len(plan)
        for i,s,b,p,mask in lines(folder/'schedule.jsonl'):
            assert i==len(plan)
            plan[i]=[s,b,p,mask];sizes[i]=size
        for i,j,k,t in lines(folder/'seat-swaps.jsonl'):
            assert i<n<=k and t in plan[k][3]
            a=plan[i][2]['seats'][j];b=plan[k][2]['seats'][t]
            assert a['hero']==b['hero'] and a['role']==b['role']
            plan[i][3].remove(j)
    todo=[];mapping=[]
    for i,(s,b,p,mask)in sorted(plan.items()):
        hits=TARGETS.intersection(t['hero'] for t in p['seats'])
        if hits:
            check_entry(plan[i],None)
            mapping.append([len(todo),i,sizes[i]])
            todo.append([len(todo),s,b,p,mask])
    assert len(set(v[1]for v in mapping))==len(todo)>0
    return todo,mapping

def init(engine,sizes):
    global w,POOL_SIZE
    POOL_SIZE=sizes
    sys.path.insert(0,str(engine))
    import worker as w
    assert Path(w.__file__).resolve().parent==engine
    w.worker_init()
def play(rec):
    i,s,b,p,mask=rec
    if s=='live':w.CONFIG['pools']['live']=w.CONFIG['pools']['live'+str(POOL_SIZE[i])]
    row=w.play(rec)
    g=row[2];events=g['ol_ai_events']
    assert all(a.get('paid')and 'reduce'in a for a in events['iansan']['calls'])
    assert events['flins']['finish']==0
    assert g['roles']==[x['role']for x in p['seats']]
    return row

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('config',type=Path,help='Prior ranking config, through Lyney only')
    ap.add_argument('--work',required=True,type=Path,help='Dedicated new directory')
    ap.add_argument('--engine',required=True,type=Path,help='Independent copy of deployed 40-hero Lyney worker')
    ap.add_argument('--workers',type=int,default=4)
    ap.add_argument('--limit',type=int)
    ap.add_argument('--prepare',action='store_true')
    opts=ap.parse_args()
    work=opts.work.resolve();engine=opts.engine.resolve()
    assert work!=engine and 1<=opts.workers<=128
    work.mkdir(parents=True,exist_ok=True)
    cfg=load(opts.config)
    jobs,idx=select(cfg)
    sizes=[l[2]for l in idx]
    c=load(engine/'config.json')
    assert len(c['pools']['live'])==40 and 'lyney.lua'in c['conf'][2]
    assert all('live'+str(k)in c['pools'] for k in set(sizes))
    rules={f:sha(engine/f)for f in c['conf'][2]}
    for f in ('flins.lua','iansan.lua'):
        assert rules[f]==sha(HERE/'heroes'/f),f
    for name,values in [('schedule.jsonl',jobs),('original-indices.jsonl',idx)]:
        contents=''.join(json.dumps(v,separators=(',',':'),ensure_ascii=False)+'\n'for v in values)
        f=work/name
        if f.exists():assert f.read_text(encoding='utf8')==contents
        else:write(f,contents)
    stamp={'total':len(jobs),'rules':rules,'worker':sha(engine/'worker.py'),'config':sha(engine/'config.json'),
           'schedule':sha(work/'schedule.jsonl'),'mapping':sha(work/'original-indices.jsonl')}
    if (work/'run.json').exists():assert load(work/'run.json')==stamp
    else:dump(work/'run.json',stamp)
    print('unique matches',len(jobs),'heroes',sorted(TARGETS),flush=True)
    if opts.prepare:return
    sys.path.insert(0,str(engine))
    import fetch
    assert Path(fetch.__file__).resolve().parent==engine
    fetch.dbpath=lambda:work/'matches.db'
    db=fetch.openstore()
    done={r[0]for r in db.execute('SELECT idx FROM played')}
    assert done<=set(range(len(jobs)))
    todo=[r for r in jobs if r[0]not in done][:opts.limit]
    if todo:
        with mp.get_context('spawn').Pool(opts.workers,init,(engine,sizes))as pool:
            for n,row in enumerate(pool.imap_unordered(play,todo,1),1):
                fetch.insert(db,jobs[row[0]],row)
                if n%100==0 or n==len(todo):print(n,len(todo),flush=True)
    print(db.execute('SELECT status,count(*) FROM played GROUP BY status').fetchall())
    db.close()
if __name__=='__main__':main()
