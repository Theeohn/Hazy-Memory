#!/usr/bin/env python3
"""Works out lib/landmark_data.lua: which tiles of each outdoor tileset are buildings.

Reads the tile numbers of the games' own maps, one text file per game, as
tools/dump_maps.lua writes them from a game you have imported yourself.
Run from the mod's folder:  python3 tools/learn_landmarks.py DUMP_DIR
"""
import sys,collections
def load(f):
    maps=[];cur=None
    for l in open(f):
        p=l.split()
        if p[0]=='MAP': cur=dict(id=p[1],w=int(p[2]),h=int(p[3]),ts=p[4],env=p[5],W=[],R=[]);maps.append(cur)
        elif p[0]=='W': cur['W'].append((int(p[1]),int(p[2])))
        else: cur['R'].append(p[1:])
    return maps
G1OUT={'OVERWORLD','PLATEAU'}
def outdoor(g,m):
    if g==1: return m['ts'] in G1OUT
    if g==2: return m['env'] in('TOWN','ROUTE')
    return m['env'] in('1','2','3')
def learn(g,files,thr=.6,npri=512):
    maps=[]
    for f in files:maps+= [m for m in load(f) if outdoor(g,m)]
    def units(m,x,y):
        c=m['R'][y][x].rstrip('#')
        if g==3:
            mid=int(c);pri,sec=m['ts'].split('__',1)
            return [(pri if mid<npri else sec,mid)]
        return [(m['ts'],int(t)) for t in c.split(',') if t!='nil']
    for m in maps:
        m['S']=[[c.endswith('#') for c in r] for r in m['R']]
        m['U']=[[units(m,x,y) for x in range(m['w'])] for y in range(m['h'])]
        m['D']=set(m['W'])
    bld=None
    for it in range(6):
        inn=collections.Counter();tot=collections.Counter()
        for m in maps:
            w,h=m['w'],m['h'];inside=set()
            def ok(x,y):
                if not(0<=x<w and 0<=y<h) or not m['S'][y][x] or (x,y) in m['D']:return False
                if bld is None:return True
                u=m['U'][y][x];return sum(k in bld for k in u)*2>=len(u)
            for (dx,dy) in m['D']:
                if not (0<=dx<w and 0<dy<h) or not m['S'][dy-1][dx]:continue
                R,Up=(4,5) if bld is None else (9,12)
                seen={(dx,dy)};q=[(dx,dy)]
                while q:
                    x,y=q.pop()
                    for nx,ny in((x+1,y),(x-1,y),(x,y-1),(x,y+1)):
                        if (nx,ny) in seen or abs(nx-dx)>R or not(dy-Up<=ny<=dy):continue
                        if ok(nx,ny):seen.add((nx,ny));q.append((nx,ny))
                if len(seen)>=5: inside|=seen
            m['in']=inside
            for y in range(h):
                for x in range(w):
                    for u in m['U'][y][x]:
                        tot[u]+=1
                        if (x,y) in inside:inn[u]+=1
        bld={u for u in tot if inn[u]/tot[u]>=thr}
    return maps,bld,inn,tot

D=sys.argv[1].rstrip('/')+'/'
import re
raw=load
def named(f):
    ms=raw(f)
    for m in ms:
        t=m['ts']
        if t.endswith('_outdoor'): m['ts']='general__'+t[:-8]
    return ms
load=named
def rng(xs):
    out=[];xs=sorted(xs);i=0
    while i<len(xs):
        j=i
        while j+1<len(xs) and xs[j+1]==xs[j]+1:j+=1
        out.append(str(xs[i]) if i==j else f'{xs[i]}-{xs[j]}');i=j+1
    return ' '.join(out)
def wrap(s,ind):
    out=[];line=''
    for w in s.split():
        if len(line)+len(w)>88: out.append(line);line=''
        line+=(' ' if line else '')+w
    out.append(line)
    return ('\n'+ind+'.. ').join('"'+l+(' ' if i<len(out)-1 else '')+'"' for i,l in enumerate(out))
o=open('lib/landmark_data.lua','w')
o.write('''-- HAZY MEMORY / landmark_data: which pieces of each outdoor tileset are buildings.
--
-- Numbers only, no game art: 8x8 tile ids for Gen 1 and 2, metatile ids for
-- Gen 3, written as ranges ("4-7 12"). Worked out by tools/learn_landmarks.py
-- from where each piece stands on the games' own maps: a piece is part of a
-- building when at least 6 in 10 of the places it is used are joined to a
-- door, wall by wall. A tileset with no list here (a mod's own) is read from
-- its doors instead: see lib/landmarks.lua.

local D = {}
''')
for name,g,fs,n in(('gen1',1,['red','yellow'],0),('gen2',2,['gold','crystal'],0),('rs',3,['ruby'],512),('emerald',3,['emerald'],512),('frlg',3,['firered'],640)):
    maps,b,inn,tot=learn(g,[D+f+'.txt' for f in fs],npri=n)
    by=collections.defaultdict(list)
    for m in maps:
        for t in (m['ts'].split('__',1) if g==3 else [m['ts']]): by[t]
    for t,u in b: by[t].append(u)
    if name=='frlg': by['saffron_city']=[*range(641,736),774,775,*range(811,836)] # joined houses: listed by hand
    o.write(f'\nD.{name} = {{\n')
    for t in sorted(by): o.write(f'  {t} = {wrap(rng(by[t]),"    ")},\n')
    o.write('}\n')
    print(name,{t:len(v) for t,v in by.items()})
o.write('''
-- FireRed and LeafGreen again, picked by eye: buildings no door leads to, upper
-- floors, and the roofs one can walk behind. These count wherever they are, solid
-- or not.
D.frlg_more = {
  celadon_city = "641-643 645-647 649-651 653-655 657-659 661-663 669-671 736-740 744-748 751-756 "
    .. "759-766 768-771 776-779 784-787 792-793 797-798 861-862",
  cinnabar_island = "672-674 683-684 701-702",
  fuchsia_city = "701",
  general = "40-47 68-70 76-78 92-94 100-102 313-315 387-389 437-439",
  indigo_plateau = "752-754 760-762 768 770 776 778 783-784 786",
  lavender_town = "682-686 688-719 721-727 758-759",
  pewter = "648 651-652 656 664 672 680 686",
  saffron_city = "641-646 709-711 742-743 750-751 760-763 768-771",
  sevii = "641-642 646-647 670-671 680-682 688-690 752-762 768-770",
  sevii_islands45 = "715-717 723-725 731-733 739-743",
  sevii_islands67 = "672-678 680-686 689-693 744-754 760-762",
  vermilion_city = "677-678 683-686 697 712-714",
  viridian = "685-687",
}

-- Buildings drawn in the pieces of the cliffs round them: { x0, y0, x1, y1 } in cells.
D.places = {
  INDIGO_PLATEAU = { 6, 0, 13, 5 }, -- the Pokemon League, Red / Blue / Yellow
}

return D
''');o.close()
