import urllib.request,urllib.error,json,concurrent.futures as cf,datetime,sys
if len(sys.argv)!=3 or sys.argv[2]!='--synthetic-staging-only': raise SystemExit('Usage: python script.py private-config.json --synthetic-staging-only')
C=json.load(open(sys.argv[1]))
if not C.get('synthetic_only') or not C['url'].startswith('https://') or 'vdiccfhvjgmpmjzpvmah' in C['url']: raise SystemExit('Refusing non-staging configuration')
if not all(u['email'].endswith('@example.invalid') for u in C['users']): raise SystemExit('Synthetic test accounts only')
def req(path,method='GET',body=None,token=None):
 h={'apikey':C['key'],'Content-Type':'application/json'}
 if token: h['Authorization']='Bearer '+token
 r=urllib.request.Request(C['url']+path,headers=h,data=json.dumps(body).encode() if body is not None else None,method=method)
 try:
  with urllib.request.urlopen(r,timeout=30) as f:
   x=f.read();return f.status,json.loads(x) if x else None
 except urllib.error.HTTPError as e:
  x=e.read()
  try: x=json.loads(x)
  except: x={'message':str(x[:100])}
  return e.code,x
def sign(u):
 s,r=req('/auth/v1/token?grant_type=password','POST',{'email':u['email'],'password':u['password']})
 assert s==200 and 'access_token' in r,(u['role'],s,r.get('error_code'),r.get('msg'))
 return u['role'],r['access_token']
def exact(name,ok,detail=None):
 print(('PASS' if ok else 'FAIL'),name,repr(detail)[:220] if detail is not None else '',flush=True)
 results.append((name,bool(ok)))
results=[]
with cf.ThreadPoolExecutor(max_workers=3) as ex: tokens=dict(ex.map(sign,C['users']))
o=tokens['admin'];s=tokens['employe'];u=tokens['unlinked']
exact('3 comptes Auth réels connectés',len(tokens)==3)
def rpc(n,t,b={}): return req('/rest/v1/rpc/'+n,'POST',b,t)
def get(p,t): return req('/rest/v1/'+p,token=t)

now=datetime.datetime.now(datetime.timezone.utc).strftime('%H%M%S')
c,d=get('charges?select=*',o);exact('charge fictive visible par Amine',c==200 and any(x['libelle']=='Charge fictive TEST' for x in d),c)
c,d=get('charges?select=*',s);exact('charge fictive cachée à Siham',c in (401,403) or (c==200 and d==[]),c)
c,d=rpc('my_staff_create_article',s,{'p_row':{'ref':'TEST-ARR-'+now,'nom':'Arrivage fictif','stock':0,'prix_achat':20,'prix_vente':50,'pv1':50}})
exact('création article Siham sans retour de coût',c==200 and isinstance(d,dict) and 'prix_achat' not in d,(c,d.get('code') if isinstance(d,dict) else None))
if c!=200: print(str(d)[:300]);raise SystemExit(1)
ids=[x['id'] for x in get('articles?select=id,ref',s)[1] if x['ref']=='TEST-ARR-'+now]
assert len(ids)==1
aid=ids[0]
c,d=rpc('my_receive_stock',s,{'p_article':aid,'p_qty':5,'p_unit_cost':25,'p_motif':'Arrivage fictif TEST'})
exact('entrée marchandise atomique',c==200 and int(d)==5,(c,d))
c,d=rpc('my_issue_stock',s,{'p_article':aid,'p_qty':2,'p_motif':'Sortie fictive TEST'})
exact('sortie marchandise atomique',c==200 and int(d)==3,(c,d))
c,d=rpc('my_issue_stock',s,{'p_article':aid,'p_qty':10,'p_motif':'Quantité invalide'})
exact('sortie supérieure au stock refusée',c>=400,(c,d.get('code') if isinstance(d,dict) else None))
c,d=get('articles?id=eq.'+aid+'&select=id,stock',s);exact('stock exact après rejet',c==200 and d[0]['stock']==3,c)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
