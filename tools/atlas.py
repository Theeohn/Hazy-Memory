"""Works out lib/atlas_data.lua: which tiles of which maps a player can get to.

  python3 tools/atlas.py DUMP_DIR lib/atlas_data.lua

DUMP_DIR holds what tools/dump_atlas.lua wrote for red, yellow, gold, crystal,
ruby, emerald and firered (their sister versions have the same maps).
"""
import re
import collections,sys
def load(f):
    M={};m=None
    for l in open(f):
        p=l.rstrip('\n').split(' ')
        if p[0]=='MAP': m=dict(id=p[1],w=int(p[2]),h=int(p[3]),env=p[4],W=[],C=[],D=[],R=[],E=[],J=[],V=set());M[p[1]]=m
        elif p[0]=='W': m['W'].append((int(p[1]),int(p[2]),p[3],int(float(p[4])) if p[4] not in('nil','') else 0))
        elif p[0]=='C': m['C'].append((p[1],p[2],int(float(p[3]))))
        elif p[0]=='D': m['D'].append(p[1])
        elif p[0]=='V': m['V'].add((int(p[1]),int(p[2])))
        elif p[0]=='J': m['J'].append(tuple(map(int,p[1:5])))
        elif p[0] in 'RE' and len(p)>1: m[p[0]].append(p[1])
    return M
def step(m,x,y,a,b):
    """may one walk or surf between two neighbouring cells?"""
    if m['R'][b][a] in'#T':return False
    if not m['E']:return True
    p,q=m['E'][y][x],m['E'][b][a]
    return p==q or p in'0f' or q in'0f' or (m['R'][y][x]!=m['R'][b][a] and {p,q}=={'1','3'})
def comps(m):
    c={};size=[]
    for y in range(m['h']):
        for x in range(m['w']):
            if m['R'][y][x] not in'#T' and (x,y) not in c:
                n=len(size);size.append(0);q=[(x,y)];c[(x,y)]=n
                while q:
                    a,b=q.pop();size[n]+=1
                    for s,t in((a+1,b),(a-1,b),(a,b+1),(a,b-1)):
                        if 0<=s<m['w'] and 0<=t<m['h'] and (s,t) not in c and step(m,a,b,s,t):c[(s,t)]=n;q.append((s,t))
    m['c'],m['size']=c,size
def at_warp(m,i):
    x,y=m['W'][i][:2];c=m['c']
    if (x,y) in c:return c[(x,y)]
    for t in((x,y+1),(x,y-1),(x-1,y),(x+1,y)):
        if t in c:return c[t]
def solve(M,gen,starts,big=()):
    for m in M.values():comps(m)
    into=collections.defaultdict(set);reach=set();q=[]
    last=collections.defaultdict(set)
    def add(i,k,frm=None):
        if k is None:return
        if (i,k) not in reach:reach.add((i,k));q.append((i,k))
    edges=collections.defaultdict(list)
    for m in M.values():
        for i,(x,y,d,dw) in enumerate(m['W']):
            k=at_warp(m,i)
            if k is not None:edges[(m['id'],k)].append((d,dw-1))
        for x,y,a,b in m['J']:
            if (x,y) in m['c'] and (a,b) in m['c']:edges[(m['id'],m['c'][(x,y)])].append((m['id'],(a,b)))
        for y,row in enumerate(m['R']):
            for x,ch in enumerate(row):
                if ch=='T':
                    n=[t for t in((x+1,y),(x-1,y),(x,y+1),(x,y-1)) if t in m['c']]
                    for s in n:
                        for t in n:edges[(m['id'],m['c'][s])].append((m['id'],t))
        for d,o,off in m['C']:
            o=M.get(o)
            if not o:continue
            off*=2 if gen<3 else 1
            for i in range(m['w'] if d in('north','south') else m['h']):
                a={'north':(i,0),'south':(i,m['h']-1),'west':(0,i),'east':(m['w']-1,i)}[d]
                b={'north':(i-off,o['h']-1),'south':(i-off,0),'west':(o['w']-1,i-off),'east':(0,i-off)}[d]
                if a in m['c'] and b in o['c']:edges[(m['id'],m['c'][a])].append((o['id'],b))
        for o in m['D']:
            o=M[o]
            for t,k in m['c'].items():
                if t in m['V'] and t in o['c']:edges[(m['id'],k)].append((o['id'],t))
    for i,x,y in starts:
        m=M[i];k=m['c'].get((x,y))
        assert k is not None,(i,x,y);add(i,k)
    for i in big:
        m=M[i];add(i,max(range(len(m['size'])),key=lambda k:m['size'][k]))
    OUT={'OVERWORLD','PLATEAU','TOWN','ROUTE','1','2','3','6'}
    while True:
        while q:
            i,k=q.pop();outside=M[i]['env'] in OUT
            for d,t in edges[(i,k)]:
                if isinstance(t,tuple):
                    add(d,M[d]['c'][t])
                    continue
                ds=[d]
                if d not in M:ds=[z for z in last[i]]
                for z in ds:
                    if z in M and 0<=t<len(M[z]['W']):
                        add(z,at_warp(M[z],t))
                        src={i} if outside else last[i]
                        if M[z]['env'] not in OUT and not src<=last[z]:
                            last[z]|=src;q.extend((z,kk) for zz,kk in reach if zz==z)
        break
    return reach
CONF={'red':(1,[('PALLET_TOWN',10,12)]),'yellow':(1,[('PALLET_TOWN',10,12)]),
 'gold':(2,[('NEW_BARK_TOWN',13,8)]),'crystal':(2,[('NEW_BARK_TOWN',13,8)]),
 'ruby':(3,[('RU_LITTLEROOT_TOWN',10,12)]),'emerald':(3,[('EM_LITTLEROOT_TOWN',10,12)]),'firered':(3,[('FR_PALLET_TOWN',12,14)])}
# places reached by a ferry, a cable car, a script: from their biggest part
BIG={'red':['ROUTE_23'],'yellow':['ROUTE_23'],'gold':[],'crystal':[],
 'ruby':['RU_MT_CHIMNEY','RU_SOOTOPOLIS_CITY','RU_UNDERWATER_ROUTE134','RU_UNDERWATER_SOOTOPOLIS_CITY','RU_SKY_PILLAR_OUTSIDE','RU_SKY_PILLAR_TOP','RU_BATTLE_TOWER_OUTSIDE','RU_ABANDONED_SHIP_UNDERWATER1','RU_ABANDONED_SHIP_UNDERWATER2','RU_ABANDONED_SHIP_HIDDEN_FLOOR_CORRIDORS'],
 'firered':['SEVII_ONE_ISLAND','FR_TWO_ISLAND','FR_THREE_ISLAND','FR_FOUR_ISLAND','FR_FIVE_ISLAND','FR_SIX_ISLAND','FR_SEVEN_ISLAND']}
BIG['emerald']=[x.replace('RU_','EM_') for x in BIG['ruby'] if 'BATTLE' not in x]+['EM_BATTLE_FRONTIER_OUTSIDE_WEST','EM_BATTLE_FRONTIER_OUTSIDE_EAST']

OUT={'OVERWORLD','PLATEAU','TOWN','ROUTE','1','2','3','6'}
PICK=('VIRIDIAN_FOREST$|SEAFOAM_ISLANDS_|SAFARI_ZONE_(CENTER|EAST|NORTH|WEST)$|CERULEAN_CAVE_|POWER_PLANT$|RUINS_OF_ALPH_(INNER|KABUTO|OMANYTE|HO_OH|AERO)|ILEX_FOREST$|ICE_PATH_|ABANDONED_SHIP_|UNDERWATER\\d$|UNDERWATER_ROUTE1(24|26|27|28|34)$|LOST_CAVE_ROOM')
HEAD="""-- HAZY MEMORY / atlas_data: how much there is to clear, map by map.
--
-- Worked out offline (tools/atlas.py): every tile a player can walk, surf or
-- dive to from home, by doors, map edges, ledges and cut trees. Per map:
--   { tiles to clear, 1 on the overworld or 0 indoors, start, start, ... }
-- A start is one tile (y * width + x) of each separate part of the map that
-- can be reached; lib/atlas finds the rest of the part from the game itself.

local D = {}
"""
NAME={'ruby':'rs','red':'rb','gold':'gs','firered':'frlg'}
def main(dumps,target):
    o=[HEAD]
    for g,(gen,st) in CONF.items():
        M=load(f'{dumps}/{g}.txt');got={}
        for i,k in solve(M,gen,st,BIG[g]):got.setdefault(i,[]).append(k)
        o.append(f'D.{NAME.get(g,g)} = {{')
        for i in sorted(got):
            m=M[i];out=m['env'] in OUT
            if not(out or re.search(PICK,i)):continue
            first={}
            for t,k in m['c'].items():first.setdefault(k,t)
            seeds=[first[k][1]*m['w']+first[k][0] for k in sorted(got[i],key=lambda k:(-m['size'][k],k))]
            name=re.sub('^(FR|EM|RU)_','',i)
            l=f"  {name} = {{ {sum(m['size'][k] for k in got[i])}, {int(out)}, {', '.join(map(str,seeds))} }},"
            while len(l)>118:
                c=l.rfind(', ',0,116)+1;o.append(l[:c]);l='    '+l[c+1:]
            o.append(l)
        o.append('}')
    open(target,'w').write('\n'.join(o+['','return D','']))
if __name__=='__main__':main(sys.argv[1],sys.argv[2])
