from pathlib import Path
import re
lab=Path(__file__).resolve().parent.parent
s=(lab/'fixture-schema.sql').read_text()
s=s[s.index('create table public."articles"'):s.index('alter table public."articles" enable row level security;')]
print('-- STAGING SYNTHETIC ONLY. Requires an empty public schema and original Supabase Auth.')
print(s)
for f in ['policy-lab.sql','client-integration.sql','ticket-transaction.sql','ticket-lifecycle.sql','inventory-consignment.sql','consignment-edit.sql','import-transaction.sql','private-rpc.sql']:
    print(re.sub(r'(?im)^\s*(begin|commit);\s*$', '', (lab/f).read_text()))
print('revoke all on function public.my_create_ticket_lab(text,text,jsonb,text) from public,anon,authenticated;')
