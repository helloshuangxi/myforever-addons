from pathlib import Path
import hashlib,json,sys,subprocess,urllib.request,time
work=Path(__file__).resolve().parent;site=work.parent/'navigator-0.7.1-site'
sys.path.insert(0,str(site/'ops'));from deploy import SSH
from static_reuse import static_tree
def get(url):
 with urllib.request.urlopen(url,timeout=25) as f:return f.read()
base='https://afabiaoge.xyz/'
for i in range(100):
 try:
  nav=json.loads(get(base+'navigator/latest.json'))
  if nav['version']=='0.7.1':break
 except OSError:pass
 time.sleep(6)
else:raise RuntimeError('Public release not yet active')
manager=json.loads(get(base+'manager/latest.json'));assert manager['version']=='0.6.2'
print('Public versions confirmed.',flush=True)
src="""from pathlib import Path
import json,hashlib
p=Path('/var/www/myforeverchat/current').resolve()
print(json.dumps({'release':p.name,'files':{f.relative_to(p).as_posix():hashlib.sha256(f.read_bytes()).hexdigest() for f in p.rglob('*') if f.is_file()}}))
"""
after=json.loads(subprocess.check_output(SSH+['python3 -'],input=src,text=True));prev=json.loads((work/'production-before.json').read_text());tree=static_tree(site/'public');assert tree==after['files']
old={k:v for k,v in prev['files'].items() if k.endswith(('.exe','.zip','.dmg','.nupkg'))}
assert all(tree[k]==v for k,v in old.items())
record=nav['download'];assert hashlib.sha256(get(record['url'])).hexdigest()==record['sha256']
for f in manager['self_update']['feeds']:
 feed=json.loads(get(f['feed_url']));assert feed['Assets'][0]['Version']=='0.6.2'
for slug,version in [('navigator','0.7.1'),('manager','0.6.2')]:
 assert json.loads(get(base+slug+'/releases.json'))['latest']==version
 assert version.encode() in get(base+slug+'/')
assert hashlib.sha256(get(base+'assets/manager-navigation-0.6.2.png')).hexdigest()==tree['assets/manager-navigation-0.6.2.png']
(site/'ops/production-after.json').write_text(json.dumps(after,indent=2)+'\n')
print(json.dumps({'release':after['release'],'matched_files':len(tree),'historical_packages_unchanged':len(old),'addon_sha256':record['sha256']},indent=2),flush=True)
with (work/'remote-live-verification.json').open('w') as result:
 subprocess.run(SSH+['python3 - --public /var/www/myforeverchat/current --output -'],input=(site/'ops/verify_live.py').read_text(),text=True,stdout=result,check=True)
checks=json.loads((work/'remote-live-verification.json').read_text());assert checks['status']=='passed'
print('Full public HTTPS verification:',len(checks['files']),flush=True)
