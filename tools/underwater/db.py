import gzip, re, pickle, collections
out={'creature':collections.defaultdict(list),'gameobject':collections.defaultdict(list)}
row=re.compile(rb'\((\d+),(\d+),(\d+),(\d+),(-?[\d.]+(?:e-?\d+)?),(-?[\d.]+(?:e-?\d+)?),(-?[\d.]+(?:e-?\d+)?),')
for line in gzip.open('/home/claude/ref/classicdb/classic.sql.gz','rb'):
    for t in ('creature','gameobject'):
        if line.startswith(b'INSERT INTO `'+t.encode()+b'` VALUES'):
            for m in row.finditer(line):
                g,i,mp,sm,x,y,z=m.groups()
                if mp in (b'0',b'1'): out[t][int(i)].append((int(mp),float(x),float(y),float(z)))
pickle.dump({k:dict(v) for k,v in out.items()},open('spawns.pkl','wb'))
print({k:(len(v),sum(map(len,v.values()))) for k,v in out.items()})
print(out['gameobject'].get(2712,[])[:4], out['gameobject'].get(2707), out['creature'].get(2595,[])[:4])
