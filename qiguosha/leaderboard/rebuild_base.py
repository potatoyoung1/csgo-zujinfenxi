# coding: utf-8
"""Rebuild only the original base games absent from the first cloud run."""
import argparse, gzip, hashlib, json, multiprocessing as mp, sys
from pathlib import Path
if not __debug__:raise RuntimeError("Do not run with -O")
def digest(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def records(root):
    ix=json.loads((root/'index.json').read_bytes())
    roles={v:k for k,v in ix['roles'].items()}
    assert len(roles)==4 and ix['plans']==114437 and ix['local']==32180
    for meta in ix['files']:
        if not meta['file'].startswith('plan-b'):continue
        batch=int(meta['file'][6])
        assert meta['file']==f'plan-b{batch}.jsonl.gz'
        path=root/meta['file']
        assert digest(path)==meta['sha256']
        with gzip.open(path,'rt',encoding='utf8')as fp:
            for num,line in enumerate(fp,1):
                i,s,seed,x,mask,cloud=json.loads(line)
                scope=ix['scope'][s]
                seats=[dict(hero=ix['heroes'][h],role=roles[r],seat=j)for j,(h,r)in enumerate(x,1)]
                p=dict(match=f'base-{i}',mode={2:'duel',5:'identity-5',8:'identity-8'}[len(x)],seed=seed,seats=seats,block=batch,first_seat=1)
                if scope=='fixed':
                    assert len(mask)==1
                    p['tested']=seats[mask[0]]['hero']
                assert cloud in (0,1)
                yield [i,scope,batch,p,mask],cloud
        assert num==meta['rows']
def initialize(engine):
    sys.path.insert(0,str(engine))
    import worker
    worker.worker_init()
def play(rec):
    import worker
    return worker.play(rec)
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--plans',type=Path,required=True)
    parser.add_argument('--engine',type=Path,required=True)
    parser.add_argument('--db',type=Path,required=True)
    parser.add_argument('--workers',type=int,default=4)
    parser.add_argument('--limit',type=int)
    parser.add_argument('--dry-run',action='store_true')
    opt=parser.parse_args()
    folder,engine,dbfile=(p.resolve()for p in (opt.plans,opt.engine,opt.db))
    assert dbfile!=(engine/'results/matches.db').resolve()
    ix=json.loads((folder/'index.json').read_bytes())
    config=json.loads((engine/'config.json').read_bytes())
    assert ix['base_sha256']==config['base'] and len(config['pools']['live'])==34
    jobs={};cloud=set()
    for rec,original_cloud in records(folder):
        i=rec[0]
        assert i not in jobs and i not in cloud
        if original_cloud:cloud.add(i)
        else:jobs[i]=rec
    assert set(jobs)|cloud==set(range(ix['plans'])) and len(jobs)==ix['local']
    assert 1<=opt.workers<=128
    print('schedule verified',len(jobs),'jobs in new database',flush=True)
    if opt.dry_run:return
    dbfile.parent.mkdir(exist_ok=True,parents=True)
    sys.path.insert(0,str(engine))
    import worker,fetch
    assert Path(worker.__file__).parent==engine==Path(fetch.__file__).parent
    worker.test()
    fetch.dbpath=lambda:dbfile
    db=fetch.openstore()
    with db:
        db.execute('CREATE TABLE IF NOT EXISTS roster_replay(base TEXT PRIMARY KEY)')
        db.execute('INSERT OR IGNORE INTO roster_replay VALUES (?)',(digest(folder/'index.json'),))
        assert db.execute('SELECT * FROM roster_replay').fetchall()==[(digest(folder/'index.json'),)]
    for i,b,s,m,k in db.execute('SELECT idx,batch,scope,mode,key FROM played'):
        rec=jobs.pop(i);assert (rec[2],rec[1],rec[3]['mode'],rec[3]['match'])==(b,s,m,k)
    todo=list(jobs.values())[:opt.limit]
    print('pending',len(jobs),'this run',len(todo),flush=True)
    if todo:
        with mp.get_context('spawn').Pool(opt.workers,initialize,(engine,))as pool:
            for n,row in enumerate(pool.imap_unordered(play,todo,1),1):
                fetch.insert(db,jobs[row[0]],row)
                if n%100==0 or n==len(todo):print(n,len(todo),flush=True)
    print('database',db.execute('select status,count(*) from played group by status').fetchall())
    db.close()
if __name__=='__main__':main()
