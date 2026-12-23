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

c,previous=get('factures?numero=like.FIN-*&select=id,statut',s)
assert c==200
for f in previous:
 if f['statut']!='Annulée':
  c,d=rpc('my_close_ticket_v2',s,{'p_id':f['id'],'p_action':'cancel'});assert c==200
stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%H%M%S'); prefix='FIN-'+stamp+'-'
c,arts=get('articles?ref=eq.TEST-01&select=id,stock',s);assert c==200 and arts[0]['stock']>=6
aid=arts[0]['id']; initial=arts[0]['stock']
def make(t):
 name,price,mode,status,ptype,ship,fee=t
 inv={'numero':prefix+name,'client_nom':'Client fictif '+name,'total_ht':price,'total_tva':fee,'total_ttc':price+fee,'statut':status,'mode_paiement':mode,'paiement_type':ptype,'date_paiement':str(datetime.date.today()) if status=='Payée' else None,'livraison_statut':ship,'transporteur':'NHANIK EXPRESS' if mode=='transporteur' else '', 'remise_pourcentage':0,'remise_montant':0}
 lines=[{'article_id':aid,'quantite':1,'prix_unitaire':price,'remise':0,'total_ht':price}]
 c,d=rpc('my_create_ticket_v2',s,{'p_invoice':inv,'p_lines':lines})
 if c!=200:raise RuntimeError((name,c,d))
 return name,d['facture']
spec=[('cash',100,'surplace','Payée','Espèces','En préparation',0),('bank',150,'avance','Payée','Virement','En préparation',0),('credit',200,'credit','En attente',None,'En préparation',0),('carrier',250,'transporteur','En attente',None,'A ramasser',20),('delete',80,'surplace','Payée','Espèces','En préparation',0),('cancel',70,'credit','En attente',None,'En préparation',0)]
with cf.ThreadPoolExecutor(max_workers=3) as e: fs=dict(e.map(make,spec))
exact('6 tickets de modes distincts créés',len(fs)==6)
c,d=req('/rest/v1/factures?id=eq.'+fs['carrier']['id'],'PATCH',{'livraison_statut':'Ramassée'},s);exact('ramassage transporteur',c in (200,204))
def export(stage):
 c,d=get('factures?numero=like.'+prefix+'*&select=*',s);assert c==200
 Path.write_text(Path('/tmp/maison-yassine-fin-'+stage+'.json'),json.dumps(d))
 return d
from pathlib import Path
export('before')
cash=fs['cash'];c,d=rpc('my_edit_ticket_v2',s,{'p_id':cash['id'],'p_patch':{'total_ht':120,'total_ttc':120},'p_expected_status':'Payée','p_lines':[{'article_id':aid,'quantite':1,'prix_unitaire':120,'remise':0,'total_ht':120}]})
exact('correction ticket caisse 100 → 120',c==200 and d['facture']['total_ht']==120,c)
c,d=rpc('my_close_ticket_v2',s,{'p_id':fs['delete']['id'],'p_action':'delete'});exact('suppression ticket payé',c==200 and d['deleted']==True,c)
c,d=rpc('my_close_ticket_v2',s,{'p_id':fs['cancel']['id'],'p_action':'cancel'});exact('annulation de créance',c==200 and d['facture']['statut']=='Annulée',c)
export('after')
# After collecting pending view, pay carrier by bank; pay credit in cash.
def pay(f,ptype):
 c,d=req('/rest/v1/factures?id=eq.'+f['id'],'PATCH',{'statut':'Payée','paiement_type':ptype,'date_paiement':str(datetime.date.today()),'paiement_ref':'FICTIF'},s);return c
exact('transporteur règlement banque',pay(fs['carrier'],'Virement') in (200,204))
exact('créance réglée en caisse',pay(fs['credit'],'Espèces') in (200,204))
export('paid')
# Cleanup via explicit cancellation, test audit records remain, all stock returns.
for k in ('cash','bank','credit','carrier'):
 c,d=rpc('my_close_ticket_v2',s,{'p_id':fs[k]['id'],'p_action':'cancel'})
 exact('annulation finale '+k,c==200 and d['facture']['statut']=='Annulée',c)
export('cleanup')
c,d=get('articles?ref=eq.TEST-01&select=stock',s);exact('stock initial restauré',c==200 and d[0]['stock']==initial,c)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
