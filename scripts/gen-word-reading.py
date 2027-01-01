#!/usr/bin/env python3
"""Kelime okunuşları: learn-quran-words.json -> learn-word-reading.json (iOS ve Android aynı dosya).
Okunuş, hece ve çeldirici harekelerden KURALLA üretilir; anlam içermez. Ayet sonu kelimesi durarak okunur.
--check: namaz surelerinde Diyanet okunuşuyla karşılaştırır."""
import json, re, sys, os
R=os.path.join(os.path.dirname(__file__),'..','Salah','Resources')
load=lambda n: json.load(open(os.path.join(R,n),encoding='utf-8'))
FA,KE,DA,SU,SH='\u064e','\u0650','\u064f','\u0652','\u0651'
TAN={'\u064b':FA,'\u064d':KE,'\u064c':DA,'\u08f0':FA,'\u08f2':KE,'\u08f1':DA}
DAG,MAD,SW,SY='\u0670','\u0653','\u06e5','\u06e6'
WAS,ALF,YA,MAQ,WAW,TEH='ٱ','ا','ي','ى','و','ة'
HAMZA='ءأإؤئ'
TR=dict(zip('بتثجحخدذرزسشصضطظغفقكلمنهوي',['b','t','s','c','h','h','d','z','r','z','s','ş','s','d','t','z','ğ','f','k','k','l','m','n','h','v','y']))
LA=dict(zip('بتثجحخدذرزسشصضطظغفقكلمنهوي',['b','t','th','j','ḥ','kh','d','dh','r','z','s','sh','ṣ','ḍ','ṭ','ẓ','gh','f','q','k','l','m','n','h','w','y']))
HARF=dict(zip('المصركهيعطسحقن',zip('elif lâm mîm sâd râ kâf hâ yâ ayn tâ sîn hâ kâf nûn'.split(),'alif lām mīm ṣād rā kāf hā yā ʿayn ṭā sīn ḥā qāf nūn'.split())))
BACK='خصضطظغق'
def vowel(c,v,long,la,nx=None):
  # Kapalı hecede kalın harf, ayn ve ha önceki harekeyi kalınlaştırır: na’büdü, mağdûb, halak
  thick=nx is not None and (nx['v'] is None or nx.get('sh')) and nx['c'] in BACK+'عح'
  if la: return {FA:'aā',KE:'iī',DA:'uū'}[v][long]
  if long: return {FA:'â',KE:'î',DA:'û'}[v]
  if v==FA: return 'a' if thick or c in BACK+'رحع' else 'e'
  if v==DA: return 'u' if thick or c in BACK+'رحع' else 'ü'
  return 'ı' if c in BACK else 'i'
def split(w):
  """harf + işaretler"""
  w=re.sub('[اوي][\u06df\u06e0]','',w)   # okunmayan harf: ene, ülâike
  w=re.sub('(?<=\u064e)آ|(?<=\u064e\u0651)آ|(?<=\u0651\u064e)آ','ا',w)   # inna + uzatma: inneâ değil innâ
  w=re.sub('ل\u0650ل[\u0651\u064e]{2}(?=ه)','ل\u0650ل\u0651\u064e\u0670',w)   # lillâhi
  w=re.sub('[\u0640اىيو]([\u064b-\u0652]*)[\u0654\u0655]',r'ء\1',w)   # taşıyıcısız hemze: el-âhireti
  w=re.sub('[\u06d6-\u06dc\u06de-\u06e4\u06e7-\u06ed\u0640\u200c-\u200f ]','',w) .replace('آ','أ'+FA+ALF)
  out=[]
  for ch in w:
    if ch in (SW,SY): out.append([ch,''])
    elif '\u064b'<=ch<='\u065f' or ch==DAG or '\u08f0'<=ch<='\u08f2':
      if out: out[-1][1]+=ch
    else: out.append([ch,''])
  return out
def parse(w,final):
  """ses birimleri: c ünsüz, v hareke ya da None (sakin), long, tan, sh, pre (önek ayrımı)"""
  L=split(w);U=[]
  while final and L and L[-1][0] in (SW,SY): L.pop()   # durakta: zekerah
  i=0;n=len(L)
  def after(j):
    """L[j] ünsüzünün harekesinden sonra uzatma harfi var mı"""
    return j<n and L[j]
  while i<n:
    c,m=L[i];v=next((x for x in m if x in (FA,KE,DA)),None);tan=next((TAN[x] for x in m if x in TAN),None);sh=SH in m
    if c in HAMZA: c='ء'
    if c==WAS:
      nx=L[i+1] if i+1<n else None
      if nx and nx[0]=='ل':
        pre=bool(U)
        if i+2<n and L[i+2][0]=='ل' and i+3<n and L[i+3][0]=='ه' and SH in L[i+2][1]:
          if not pre: U.append(dict(c='ء',v=FA,long=0,name=1))
          U.append(dict(c='ل',v=FA,long=1,sh=1,lafz=1));
          i+=3;continue
        if SH in nx[1]:   # ٱلَّذِينَ
          if not pre: U.append(dict(c='ء',v=FA,long=0))
          i+=1;continue
        if not pre: U.append(dict(c='ء',v=FA,long=0))
        if SU in nx[1]: U.append(dict(c='ل',v=None,art=1));i+=2
        else:
          if i+2<n and SH in L[i+2][1]: U[-1]['sun']=1;i+=2
          else: U.append(dict(c='ل',v=None,art=1));i+=2
        continue
      if not U:
        v3=L[i+2][1] if i+2<n else ''
        U.append(dict(c='ء',v=DA if DA in v3 else KE,long=0))
      i+=1;continue
    if c==SW or c==SY:
      if U and U[-1]['v']: U[-1]['long']=1
      i+=1;continue
    if c==MAQ and not v and not tan and not sh and SU not in m and DAG not in m and U and U[-1]['v']==KE: U[-1]['long']=1;i+=1;continue   # ellezî, fî, ebî
    if c in (ALF,MAQ) and not v and not tan and not sh and SU not in m:
      if U and U[-1]['v']==FA and not U[-1].get('tan'): U[-1]['long']=1
      i+=1;continue
    if c==MAQ: c=YA
    if c==WAW and not v and not tan and not sh and (DAG in m) and U and U[-1]['v']==FA: U[-1]['long']=1;i+=1;continue
    if c==YA and not v and not tan and not sh and (DAG in m) and U and U[-1]['v']==FA: U[-1]['long']=1;i+=1;continue
    if c in (WAW,YA) and not v and not tan and not sh and SU not in m:
      if U and U[-1]['v']==(DA if c==WAW else KE): U[-1]['long']=1;i+=1;continue
      if U and U[-1]['v'] is None: i+=1;continue
    if c==TEH: c='ة'
    u=dict(c=c,v=tan or v,long=int(DAG in m and v is not None),sh=sh)
    if tan: u['tan']=1
    U.append(u);i+=1
  if final and U:
    u=U[-1]
    if u.get('tan'):
      if u['v']==FA and u['c']!='ة': u['tan']=0;u['long']=1
      else: u['v']=None;u['tan']=0
    elif u['v'] and not u['long']: u['v']=None
  return U
def base(c): return 'ت' if c=='ة' else c
def render(U,la=False):
  M=LA if la else TR;s=''
  for i,u in enumerate(U):
    c=u['c'];last=i==len(U)-1
    if c in 'ءع':
      k='' if i==0 or U[i-1].get('art') else '’'
      if la and c=='ع': k='ʿ'
    elif c=='ة': k='h' if u['v'] is None else 't'
    else: k=M[c]
    sh=u.get('sh')
    prev=U[i-1] if i else None
    if prev is not None and prev.get('sun') : s+=k+'-'+k
    elif sh and i: s+=k+k if not(prev['v'] is None and not prev.get('art')) else k
    elif i==1 and c=='ء' and U[0]['c']=='و' and U[0]['v']==FA and not U[0]['long']: s+=' '
    else: s+=k
    if u['v']:
      col=c if c!='ة' else 'ت'
      if u.get('sh') and c=='ل' and prev and prev.get('name'): pass
      if prev is None and u.get('name') and not la: s+='a'
      elif prev is None and c=='ء' and u['v']==FA and not la and u_art(U,0): s+='e'   # es-salâte, ed-dâllîn
      elif prev and prev.get('lafz') and u['v']==DA and not la: s+='u'
      else: s+=vowel(col,u['v'],u['long'],la,U[i+1] if not last else None)
      if u.get('tan'): s+='n'
    elif u.get('art') : s+='-'
  return s.replace('’’','’')
def chunks(U):
  """heceler: [(arapça, birimler, kural)]"""
  S=[];cur=None
  for i,u in enumerate(U):
    c=u['c']
    if u['v']:
      if u.get('sh') and cur: cur[0]+=base(c)+SU;cur[1].append(dict(c=c,v=None,long=0));cur[2]='sedde'
      if cur: S.append(cur)
      a=('أ' if u['v']!=KE else 'إ') if c=='ء' and i==0 else c
      tn={FA:'\u064b',KE:'\u064d',DA:'\u064c'}
      a+=(tn if u.get('tan') else {x:x for x in(FA,KE,DA)})[u['v']]
      if u['long']: a+={FA:ALF,KE:YA,DA:WAW}[u['v']]
      cur=[a,[dict(u,sh=0)],'tenvin' if u.get('tan') else 'med' if u['long'] else {FA:'ustun',KE:'esre',DA:'otre'}[u['v']]]
    else:
      if not cur: return None
      cur[0]+=('ه' if c=='ة' else c)+SU;cur[1].append(u);cur[2]='cezm'
  if cur: S.append(cur)
  return S
def spell(w,U):
  if WAS in w or 'ء' in [u['c'] for u in U[1:]] or not 2<=len(U): return None
  C=chunks(U)
  if not C or not 2<=len(C)<=4: return None
  out=[]
  for j,(a,us,rule) in enumerate(C):
    # ilk birim kelime başı gibi yazılır ki kesme işareti hece başına gelmesin
    out.append([a,render(us),render(us,True),rule])
  return out
MARK={FA:'ustun',KE:'esre',DA:'otre'}
def wrongs(U,final,la):
  right=render(U,la);res=[];tip=None
  idx=[i for i,u in enumerate(U) if u['v'] and not u.get('name')]
  if not idx: return None
  pos=[i for i in idx if not U[i]['long'] and not u_art(U,i)]
  order=([pos[-1]] if pos else [])+pos[:-1]
  def add(V):
    r=render(V,la)
    if r!=right and r not in res and len(res)<3: res.append(r);return True
  copy=lambda:[dict(u) for u in U]
  for p in order:
    for v in (KE,FA,DA):
      if v!=U[p]['v']:
        V=copy();V[p]['v']=v
        if add(V) and tip is None: tip=[MARK[U[p]['v']],'son' if p==len(U)-1 else 'bas' if p==0 else 'orta']
      if len(res)>=2: break
    if len(res)>=2: break
  for i in idx:   # üçüncü: uzatma farkı
    if len(res)<3 and not U[i].get('tan') and not u_art(U,i):
      V=copy();V[i]['long']=1-V[i]['long']
      if add(V) and tip is None: tip=['med' if U[i]['long'] else 'kisa','orta']
  for p in reversed(order):
    for v in (DA,KE,FA):
      if len(res)<3 and v!=U[p]['v']: V=copy();V[p]['v']=v;add(V)
  for i in idx:
    for v in (DA,KE,FA):
      if len(res)<3 and not u_art(U,i) and v!=U[i]['v']: V=copy();V[i]['v']=v;add(V)
  return (res,tip) if len(res)==3 else None
def u_art(U,i): return i+1<len(U) and U[i]['c']=='ء' and i==0 and (U[i+1].get('art') or U[i].get('sun') or U[i+1].get('sh'))
def main():
  Q=load('learn-quran-words.json')['verses'];W=load('learn-words.json')
  # İçeriğin bütün kelimeleri (namaz dersleri ayetin tamamını gösterir)
  out={};bad=[]
  for k,ws in Q.items():
    for w in ws:
      fin=w['position']==len(ws)
      harf=re.sub('[^\u0621-\u064a]','',w['text_uthmani'])
      if not re.search('[\u064b-\u0652\u0670\u0671]',w['text_uthmani']) and all(c in HARF for c in harf):   # elif lâm mîm
        out[f"{k}:{w['position']}"]={'r':[' '.join(HARF[c][t] for c in harf) for t in (0,1)]};continue
      try: U=parse(w['text_uthmani'],fin);tr=render(U);la=render(U,True)
      except Exception as e: bad.append((k,w['position'],w['text_uthmani'],repr(e)));continue
      if k=='7:196' and w['position']==2: out['7:196:2']={'r':['veliyyiye','waliyyiya']};continue   # kural dışı yazım
      e={'r':[tr,la]}
      a,b=wrongs(U,fin,False),wrongs(U,fin,True)
      if a and b: e['x']=[a[0],b[0]];e['t']=a[1]
      s=spell(w['text_uthmani'],U)
      if s: e['h']=s
      out[f"{k}:{w['position']}"]=e
  return out,bad,Q
if __name__=='__main__':
  out,bad,Q=main()
  if '--check' in sys.argv:
    norm=lambda s: re.sub("[^a-z]",'',s.lower().translate(str.maketrans('âîûıüöğşç','aiuiuogsc')).replace('ı','i').replace('ů','u'))
    for l in load('learn-memory-tr.json'):
      if not l.get('surah'): continue
      for i,x in enumerate(l['lines']):
        a=i+1; k=f"{l['surah']}:{a}"
        if k not in Q: continue
        mine=' '.join(out[f'{k}:{j+1}']['r'][0] for j in range(len(Q[k])))
        print(k,'\n  D:',x['reading'],'\n  B:',mine)
    print('hata',bad[:10],len(bad));sys.exit()
  json.dump({'version':1,'words':out},open(os.path.join(R,'learn-word-reading.json'),'w',encoding='utf-8'),ensure_ascii=False,separators=(',',':'))
  print(len(out),'kelime',len(bad),'hata', sum('x' in e for e in out.values()),'şıklı',sum('h' in e for e in out.values()),'heceli')
