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
tasks=[
 ('anonyme interdit de lire',lambda:get('articles?select=id,stock',None),lambda c,d:c in (401,403)),
 ('profil propriétaire',lambda:rpc('my_employee_profile',o),lambda c,d:c==200 and d[0]['role']=='admin'),
 ('profil Siham',lambda:rpc('my_employee_profile',s),lambda c,d:c==200 and d[0]['role']=='employe'),
 ('compte non lié sans profil',lambda:rpc('my_employee_profile',u),lambda c,d:c==200 and d==[]),
 ('compte non lié sans stock',lambda:get('articles?select=id,stock',u),lambda c,d:c==200 and d==[]),
 ('Siham ne peut lire le prix achat',lambda:get('articles?select=id,prix_achat',s),lambda c,d:c in (401,403)),
 ('Siham ne peut lire les charges',lambda:get('charges?select=*',s),lambda c,d:c in (401,403) or (c==200 and d==[])),
 ('Siham ne peut lire les coûts propriétaire',lambda:rpc('my_owner_articles',s),lambda c,d:c in (401,403) or (c==200 and d==[])),
 ('Amine peut lire ses coûts',lambda:rpc('my_owner_articles',o),lambda c,d:c==200 and any(float(x['prix_achat'])==30 for x in d)),
 ('Siham ne peut modifier coût historique',lambda:rpc('my_owner_set_article_cost',s,{'p_id':'00000000-0000-4000-8000-000000000000','p_pa':1,'p_cmup':1,'p_cout':1}),lambda c,d:c in (401,403) or (c==200 and d==False)),
]
def run_task(t):
 name,fn,check=t
 try:
  c,d=fn();ok=check(c,d);return(name,ok,(c,d.get('code') if isinstance(d,dict) else len(d) if isinstance(d,list) else str(d)[:60]))
 except Exception as e:return(name,False,str(e))
with cf.ThreadPoolExecutor(max_workers=4) as ex:
 for name,ok,detail in ex.map(run_task,tasks):exact(name,ok,detail)
c,d=get('articles?select=id,ref,stock,prix_vente&order=ref',s);exact('lecture opérationnelle Siham',c==200 and len(d)==2,c)
if c!=200 or len(d)!=2:raise SystemExit(1)
a,b=d
run_at=datetime.datetime.now(datetime.timezone.utc)
no='T-REST-'+run_at.strftime('%H%M%S')
lines=[{'article_id':a['id'],'quantite':2,'prix_unitaire':50,'remise':0,'total_ht':100},{'article_id':b['id'],'quantite':1,'prix_unitaire':70,'remise':0,'total_ht':70}]
invoice={'numero':no,'client_nom':'Client fictif REST','total_ht':170,'total_tva':0,'total_ttc':170,'statut':'Payée','livraison_statut':'En préparation','created_at':run_at.isoformat(),'remise_pourcentage':0,'remise_montant':0}
c,d=rpc('my_create_ticket_v2',s,{'p_invoice':invoice,'p_lines':lines})
ok=c==200 and d['facture']['numero']==no and len(d['lignes'])==2 and {x['id']:x['stock'] for x in d['stocks']}=={a['id']:a['stock']-2,b['id']:b['stock']-1}
exact('ticket réel API et sortie stock atomique',ok,(c,d.get('code') if isinstance(d,dict) else None))
if not ok: print('STOP invalid ticket response',repr(d)[:300]);raise SystemExit(1)
fid=d['facture']['id']
c,d=rpc('my_create_ticket_v2',s,{'p_invoice':{**invoice,'numero':no+'-INVALID','total_ttc':999},'p_lines':lines});exact('total incohérent refusé', c>=400,(c,d.get('code')))
c,d=req('/rest/v1/factures?id=eq.'+fid,'PATCH',{'total_ttc':1},s);exact('modification directe du total bloquée',c>=400,(c,d.get('code') if isinstance(d,dict) else None))
c,d=rpc('my_close_ticket_v2',s,{'p_id':fid,'p_action':'cancel'});exact('annulation transactionnelle REST',c==200 and d['facture']['statut']=='Annulée',(c,d.get('code') if isinstance(d,dict) else None))
c,d=get('articles?select=id,ref,stock&order=ref',s);exact('stock restauré après annulation',c==200 and [x['stock'] for x in d]==[a['stock'],b['stock']],c)
c,d=rpc('my_close_ticket_v2',s,{'p_id':fid,'p_action':'cancel'});exact('annulation répétée sans restitution supplémentaire',c==200 or c>=400,c)
c,d=get('articles?select=id,ref,stock&order=ref',s);exact('stock inchangé après annulation répétée',c==200 and [x['stock'] for x in d]==[a['stock'],b['stock']],c)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
