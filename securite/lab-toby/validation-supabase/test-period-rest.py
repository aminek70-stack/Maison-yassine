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

from pathlib import Path
stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%H%M%S')
num='PERIOD-'+stamp
c,d=get('articles?ref=eq.TEST-01&select=id,stock',s);assert c==200 and d[0]['stock']>=1;aid=d[0]['id'];initial=d[0]['stock']
invoice={'numero':num,'client_nom':'Créance fictive novembre','total_ht':300,'total_tva':0,'total_ttc':300,'statut':'En attente','mode_paiement':'credit','livraison_statut':'En préparation','created_at':'2026-11-18T12:00:00Z','remise_pourcentage':0,'remise_montant':0}
c,d=rpc('my_create_ticket_v2',s,{'p_invoice':invoice,'p_lines':[{'article_id':aid,'quantite':1,'prix_unitaire':300,'remise':0,'total_ht':300}]})
exact('créance de novembre créée sur TEST',c==200 and d['facture']['created_at'].startswith('2026-11-18'),c)
if c!=200:raise SystemExit(1)
fid=d['facture']['id']
def snapshot(tag):
 c,d=get('factures?id=eq.'+fid+'&select=*',s);assert c==200 and len(d)==1
 Path('/tmp/maison-yassine-period-'+tag+'.json').write_text(json.dumps(d))
 return d[0]
before=snapshot('before')
c,d=req('/rest/v1/factures?id=eq.'+fid,'PATCH',{'statut':'Payée','paiement_type':'Espèces','date_paiement':'2026-12-23','paiement_ref':'TEST-PERIOD'},s)
exact('règlement décembre effectué',c in (200,204),c)
after=snapshot('after')
exact('date de facturation novembre inchangée',before['created_at']==after['created_at'] and after['date_paiement']=='2026-12-23')
exact('montant facturé identique',before['total_ht']==after['total_ht']==300)
c,d=rpc('my_close_ticket_v2',s,{'p_id':fid,'p_action':'cancel'});exact('nettoyage fictif',c==200,c)
c,d=get('articles?ref=eq.TEST-01&select=stock',s);exact('stock restauré après test',c==200 and d[0]['stock']==initial,c)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
