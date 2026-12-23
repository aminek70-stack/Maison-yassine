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

stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%H%M%S')
c,d=get('articles?ref=eq.TEST-XLS-01&select=id,stock',s);a=d[0];aid=a['id'];initial=a['stock']
c,d=rpc('my_consignation_create',s,{'p_numero':'CONS-NEW-'+stamp,'p_nom':'Fictif TEST atomic','p_tel':'','p_date':'2026-12-23','p_lines':[{'article_id':aid,'qte_sortie':2,'pv1':50}]})
exact('consignation API atomique',c==200 and d['stocks'][0]['stock']==initial-2,c)
if c!=200:raise SystemExit(1)
cid=d['id'];c,d=get('consignation_lignes?consignation_id=eq.'+cid+'&select=id,qte_sortie',s);lid=d[0]['id']
c,d=rpc('my_consignation_payment',s,{'p_id':cid,'p_lines':[{'id':lid,'qty':1}],'p_received':40,'p_notes':'Fictif'})
exact('règlement avec remise et quantité',c==200 and d['open_units']==1,c)
c,d=rpc('my_consignation_close',s,{'p_id':cid});exact('retour invendu atomique',c==200 and d['stocks'][0]['stock']==initial-1,c)
c,d=rpc('my_consignation_balances',s);exact('solde fermé égal à 0 DH',c==200 and next(x['remaining'] for x in d if x['id']==cid)==0,c)
c,d=rpc('my_consignation_close',s,{'p_id':cid});exact('aucun double retour',c==200 and d['stocks']==[],c)
c,d=rpc('my_owner_import',o,{'p_rows':[{'id':aid,'expected':initial-1,'qte':2,'cmup':10,'pv3':38,'pv4':30},{'ref':'TEST-BATCH-'+stamp,'nom':'Fictif batch','qte':2,'cmup':5,'pv3':25,'pv4':20}],'p_mode':'ajouter','p_tag':' · TEST'})
exact('import propriétaire lot atomique',c==200 and d['created']==1 and d['updated']==1 and len(d['mouvements'])==2,c)
c,d=rpc('my_staff_create_article',s,{'p_row':{'ref':'TEST-STAFF-XLS-'+stamp,'nom':'Fictif import','stock':2,'prix_achat':5,'prix_vente':20}})
exact('import Siham article sans coût retourné',c==200 and 'prix_achat' not in d,c)
if c==200:
 c,d=get('mouvements_stock?article_id=eq.'+d['id']+'&select=quantite,motif',s);exact('mouvement initial import Siham tracé',c==200 and d[0]['quantite']==2,c)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
