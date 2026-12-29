# Shortest Path Forever's walking maps (GPL-3.0-or-later, Cillian Berragan), read as text: no code of theirs runs here.
import re,sys,base64,zlib,glob,struct
root,out=sys.argv[1],sys.argv[2]
for m in (0,1,2991):
    head=open(f'{root}/Nav/Nav{m}.lua').read()
    meta={k:float(re.search(r'\b%s = (-?[\d.]+)'%k,head).group(1)) for k in ('cx0','cy0','nx','ny','cells','swim','zstep','format','graphFormat','floorFormat')}
    data={}
    for f in [f'{root}/Nav/Nav{m}.lua']+glob.glob(f'{root}/Nav/Nav{m}_*.lua'):
        for g in re.finditer(r'data\.packed\.(\w+)\[(\d+)\] = \{([^}]*)\}',open(f).read()):
            raw=b''.join(zlib.decompress(base64.b64decode(b)) for b in re.findall(r'"([^"]*)"',g.group(3)))
            data[(g.group(1),int(g.group(2))-1)]=raw
    n=int(meta['nx']*meta['ny'])
    with open(f'{out}/nav{m}.bin','wb') as fo:
        fo.write(struct.pack('<5i2f',int(meta['cx0']),int(meta['cy0']),int(meta['nx']),int(meta['ny']),int(meta['cells']),meta['swim'],meta['zstep']))
        for k in range(n):
            for field in ('grid','height','floor','terrain'):
                r=data.get((field,k),b''); fo.write(struct.pack('<i',len(r))); fo.write(r)
    print(m,meta,{f:sum(1 for a in data if a[0]==f) for f in ('grid','floor','graph')})
