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

checks=[
 ('anonymous table denied',lambda:get('articles?select=id,stock',None),lambda c,d:c in (401,403)),
 ('anonymous RPC denied',lambda:rpc('my_employee_profile',None),lambda c,d:c in (401,403)),
 ('owner profile',lambda:rpc('my_employee_profile',o),lambda c,d:c==200 and d[0]['role']=='admin'),
 ('staff profile',lambda:rpc('my_employee_profile',s),lambda c,d:c==200 and d[0]['role']=='employe'),
 ('unlinked account no profile',lambda:rpc('my_employee_profile',u),lambda c,d:c==200 and d==[]),
 ('staff cost direct denied',lambda:get('articles?select=id,prix_achat',s),lambda c,d:c in (401,403)),
 ('staff owner RPC no costs',lambda:rpc('my_owner_articles',s),lambda c,d:c==200 and d==[]),
 ('owner RPC works',lambda:req('/rest/v1/rpc/my_owner_articles?select=id,ref,prix_achat&limit=2','POST',{},o),lambda c,d:c==200 and len(d)==2 and 'prix_achat' in d[0]),
 ('staff financial charges hidden',lambda:get('charges?select=*',s),lambda c,d:c==200 and d==[]),
 ('owner charge visible',lambda:get('charges?select=*',o),lambda c,d:c==200 and len(d)>0),
 ('private schema unavailable REST',lambda:req('/rest/v1/rpc/employee_role','POST',{},s),lambda c,d:c>=400),
 ('old test ticket endpoint unavailable',lambda:rpc('my_create_ticket_lab',s,{'p_numero':'NO','p_client':'NO','p_lines':[]}),lambda c,d:c>=400),
 ('staff owner mutation denied',lambda:rpc('my_owner_mutate',s,{'p_table':'articles','p_action':'update','p_payload':{'prix_achat':99},'p_filter':'id','p_ids':['00000000-0000-0000-0000-000000000000']}),lambda c,d:c>=400),
 ('unlinked stock no data',lambda:get('articles?select=id,stock',u),lambda c,d:c==200 and d==[])]
def test(t):
 name,fn,check=t
 try:c,d=fn();return name,check(c,d),c
 except Exception as e:return name,False,str(e)[:100]
with cf.ThreadPoolExecutor(max_workers=4) as ex:
 for name,ok,detail in ex.map(test,checks):exact(name,ok,detail)
print('RESULT',json.dumps({'passed':sum(ok for _,ok in results),'failed':sum(not ok for _,ok in results)},ensure_ascii=False),flush=True)
