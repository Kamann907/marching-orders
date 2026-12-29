# Dev-only: which quest objectives lie under water. db.py (spawns of the old game) > parts.lua > depth.cpp (needs the unpacked walking map, tools/ways) > gen.py. Read by hand into ns.Underwater, Data/NoAutoAccept.lua.
import pickle, subprocess, collections
sp=pickle.load(open('spawns.pkl','rb'))
rows=[l.rstrip('\n').split('\t') for l in open('parts.tsv')]
ents=set(e for r in rows for e in r[9].split(',') if e)
q=[]
for e in ents:
    for i,(m,x,y,z) in enumerate(sp['gameobject' if e[0]=='g' else 'creature'].get(int(e[1:]),[])): q.append((e,i,m,x,y,z))
res=subprocess.run(['./depth'],input='\n'.join('%s:%d:%.1f %d %f %f %f'%(e,i,z,m,x,y,z) for e,i,m,x,y,z in q),capture_output=True,text=True).stdout.split('\n')
deep=collections.defaultdict(list)
for l in res:
    if not l: continue
    t,v,nz,d,wz=l.split(); e,i,z=t.split(':'); z=float(z); v=int(v); nz=int(nz); d=float(d); wz=int(wz)
    if v==2: dep=nz-z
    elif v==1 and d<=45 and nz-z>=5: dep=wz-z
    else: dep=0
    deep[e].append(dep)
pickle.dump(dict(deep),open('deep.pkl','wb'))
seen={}
for r in rows:
    side,id_,name,lvl,fl,n,kind,work,what,es,spots=r
    d=[x for e in es.split(',') if e for x in deep.get(e,[])]
    if not d: continue
    fr=sum(x>=5 for x in d)/len(d)
    if fr>=0.3: seen.setdefault((int(id_),name,lvl,int(n),kind,work,what),[set(),fr,len(d),sorted(d)[len(d)//2]])[0].add(side)
for k in sorted(seen,key=lambda k:(-seen[k][1],int(k[2]))): v=seen[k]; print(''.join(sorted(v[0])),k[0],k[1],k[2],k[3],k[4],k[5],k[6],'%.0f%% of %d, %.0f deep'%(v[1]*100,v[2],v[3]))
