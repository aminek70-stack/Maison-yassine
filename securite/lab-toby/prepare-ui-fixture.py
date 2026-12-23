"""Create a local read-only browser fixture. Never connect to Supabase."""
from pathlib import Path
import re, shutil, sys
lab=Path(__file__).resolve().parent
repo=lab.parent.parent
if len(sys.argv)!=2: raise SystemExit('Usage: python prepare-ui-fixture.py /path/to/new-preview')
dest=Path(sys.argv[1]).resolve()
dest.mkdir(parents=True,exist_ok=True)
for name in ['app.html','siham.html']:
 s=(repo/name).read_text()
 s=re.sub(r'(?m)^(const SURL).*?;\s*$',r'\1 = "https://example.invalid";',s)
 s=re.sub(r'(?m)^(const SKEY).*?;\s*$',r'\1 = "synthetic-not-a-key";',s)
 s=re.sub(r'<script src="https?://[^"]*supabase[^"]*"></script>','<script src="./fake-db.js"></script>',s)
 s=re.sub(r'<script src="https?://[^"]*xlsx[^"]*"></script>','',s)
 s=s.replace("navigator.serviceWorker.register('./sw.js')","Promise.resolve({})")
 assert './fake-db.js' in s and 'https://example.invalid' in s and 'synthetic-not-a-key' in s
 (dest/name).write_text(s)
for n in ['auth.js','secure-client.js','data-access.js','prestige-shell.css']:
 shutil.copyfile(repo/n,dest/n)
shutil.copyfile(lab/'fake-db.js',dest/'fake-db.js')
(dest/'index.html').write_text('<!doctype html><html lang="fr"><meta charset="utf-8"><p>Fixture fictive — écritures désactivées</p><a href="app.html">Amine</a> <a href="siham.html">Siham</a></html>')
print(dest)
