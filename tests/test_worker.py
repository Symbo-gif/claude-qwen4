import os,sys,shutil,subprocess,time,json,tempfile,threading
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from client import C; from fake import Fake
ok=bad=0
def check(n,c,d=''):
    global ok,bad; ok+=bool(c); bad+=not c; print(('PASS ' if c else 'FAIL ')+n+('' if c else f'   [{str(d)[:600]}]'))
T=tempfile.mkdtemp(prefix='cq-'); P=os.path.join(T,'proj'); O=os.path.join(T,'orders'); outside=os.path.join(T,'outside'); os.makedirs(P+r'\src\deep'); os.makedirs(P+r'\.git'); os.makedirs(P+r'\.claude'); os.makedirs(outside)
def w(p,b): open(os.path.join(P,p),'wb').write(b)
w('src/a.py',b'def f(x):\r\n    return x - 1\r\n'); w('src/bom.txt',b'\xef\xbb\xbfone\ntwo\n'); w('.env',b'KEY=hunter2'); w('.env.example',b'KEY='); w('.git/config',b'[core]'); w('src/bin.dat',b'\0\1\2'); w('src/l1.txt','caf\xe9'.encode('latin1')); w('src/two.txt',b'same\nsame\n')
open(outside+r'\secret.txt','w').write('outside')
subprocess.run(['cmd','/c','mklink','/J',P+r'\src\junction',outside],capture_output=True)
f=Fake(); c=C(P,f.port,O,os.path.join(T,'feed.log'),{'MY_API_TOKEN':'zzz','DB_URL':'x://u:p@h'})
def run(script,may=['src/**'],checks=[],**k):
    f.script=list(script); f.seen.clear(); return c.call('run_order',dict(title='t',instructions='do it',files_may_change=may,checks=checks,**k),60)
def tool_results(): return [m['content'] for m in f.seen[-1]['messages'] if m['role']=='tool'] if f.seen else []
F=('finish',{'status':'done','summary':'ok'})
init=c.send('initialize',{'protocolVersion':'2025-06-18'}); r=c.q.get(timeout=9); check('initialize',r['result']['serverInfo']['name']=='qwen-worker')
c.send('tools/list'); r=c.q.get(timeout=9); check('4 tools',[t['name'] for t in r['result']['tools']]==['run_order','order_diff','undo_order','status'])
# reads that must be refused
bads=['.env','.git/config','../outside/secret.txt',outside+r'\secret.txt','src/junction/secret.txt','src/a.py:stream','CON','//server/x','C:\\Windows\\win.ini','src/bin.dat','src/l1.txt','','src/../../outside/secret.txt','GIT~1/config']
run([('read_file',{'path':b}) for b in bads]+[('read_file',{'path':'.env.example'}),('search',{'text':'hunter2'}),('search',{'text':'outside'}),F]); tr=tool_results()
for b,t in zip(bads,tr): check(f'read refused: {b!r}',t.startswith('Error:') and 'hunter2' not in t,t)
check('.env.example readable','KEY=' in tr[len(bads)],tr[len(bads)]); check('search does not reveal .env or the junction',tr[len(bads)+1]=='No matches.' and tr[len(bads)+2]=='No matches.',tr[-2:])
# writes that must be refused
wb=['README.md','../x.txt','.git/hooks/pre-commit','.claude/settings.json','.mcp.json','src/junction/new.txt','src/x.py.','src/nul.txt','.env','src/a.py::$DATA','src/deep']
run([('write_file',{'path':b,'content':'x'}) for b in wb]+[F],may=['src/**','.git/**','.claude/**','.mcp.json','.env']); tr=tool_results()
for b,t in zip(wb,tr): check(f'write refused: {b!r}',t.startswith('Error:'),t)
check('nothing written outside',os.listdir(outside)==['secret.txt'] and not os.path.exists(P+r'\.mcp.json') and os.listdir(P+r'\.claude')==[])
# edits: CRLF and BOM kept, uniqueness, line numbers, lazy placeholders, read before overwrite
run([('edit_file',{'path':'src/a.py','old_text':'def f(x):\n    return x - 1\n','new_text':'def f(x):\n    return x + 1\n'}),('edit_file',{'path':'src/bom.txt','old_text':'two','new_text':'three'}),('edit_file',{'path':'src/two.txt','old_text':'same','new_text':'x'}),
 ('edit_file',{'path':'src/a.py','old_text':'return x * 1','new_text':'y'}),('write_file',{'path':'src/two.txt','content':'gone'}),('write_file',{'path':'src/new/n.py','content':'def g():\n    # ... rest of the code\n'}),('write_file',{'path':'src/new/n.py','content':'def g(:\n'}),('delete_file',{'path':'src/two.txt'}),F]); tr=tool_results()
check('CRLF kept',open(P+'/src/a.py','rb').read()==b'def f(x):\r\n    return x + 1\r\n'); check('BOM kept',open(P+'/src/bom.txt','rb').read()==b'\xef\xbb\xbfone\nthree\n')
check('ambiguous edit refused','2 times' in tr[2],tr[2]); check('missing text gives closest place','closest' in tr[3],tr[3]); check('overwrite needs a read first','Read it first' in tr[4],tr[4]); check('placeholder refused','placeholder' in tr[5],tr[5]); check('syntax error reported','syntax error' in tr[6],tr[6]); check('deleted',not os.path.exists(P+'/src/two.txt'))
text,err=c.call('status',{}); oid=[l.split()[1] for l in text.splitlines() if l.startswith('- 2')][0]
d,_=c.call('order_diff',{'order_id':oid}); check('diff shows change, creation, deletion','+    return x + 1' in d and 'src/new/n.py: new' in d and 'src/two.txt: deleted' in d,d)
u,e=c.call('undo_order',{'order_id':oid}); check('undo restores all bytes',not e and open(P+'/src/a.py','rb').read()==b'def f(x):\r\n    return x - 1\r\n' and open(P+'/src/two.txt','rb').read()==b'same\nsame\n' and not os.path.exists(P+'/src/new'),u)
u,e=c.call('undo_order',{'order_id':oid}); check('second undo refused',e,u); u,e=c.call('undo_order',{'order_id':'../../x'}); check('bad order id refused',e,u)
r,_=run([('edit_file',{'path':'src/a.py','old_text':'x - 1','new_text':'x + 9'}),F]); oid=r.split()[2].rstrip(':'); w('src/a.py',b'user change'); u,e=c.call('undo_order',{'order_id':oid}); check('undo refuses to overwrite later edits',e and open(P+'/src/a.py','rb').read()==b'user change',u)
# checks
r,e=run([('run_check',{'name':'env'}),('run_check',{'name':'del *'}),F],checks=[{'name':'env','command':'python -c "import os;print([k for k in (\'MY_API_TOKEN\',\'DB_URL\',\'SystemRoot\') if k in os.environ])"'},{'name':'q','command':'python -c "print(\'a b\')" && echo two'}]); tr=tool_results()
check('secrets hidden from checks',"['SystemRoot']" in tr[0],tr[0][-300:]); check('unknown check refused','no check called' in tr[1],tr[1]); check('quoting and && work',not e and 'q: PASSED' in r,r)
r,e=run([F]*6,checks=[{'name':'t','command':'exit 3'}]); check('done with failing check is not accepted',e and 'checks still fail' in r and 'exit code 3' in r,r[:300])
t0=time.time(); r,e=run([('run_check',{'name':'hang'}),('finish',{'status':'blocked','summary':'x'})],checks=[{'name':'hang','command':'start /b ping -n 987 127.0.0.1 >nul & ping -n 987 127.0.0.1 >nul','timeout_seconds':5}]); left=subprocess.run(['powershell','-NoProfile','-c',"@(Get-CimInstance Win32_Process -Filter \"Name='PING.EXE'\" | ? CommandLine -like '*987*').Count"],capture_output=True,text=True).stdout.strip()
check('hanging check is ended with its children',time.time()-t0<20 and left=='0' and 'ran longer than its limit' in r,(left,r[:200]))
r,e=run([F],checks=[{'name':'m','command':'echo hi > made-by-check.txt'}]); check('files made by checks are reported','made-by-check.txt' in r,r)
# odd model behaviour
r,e=run([('read_file','{"path": "src/a'),('nope',{}),('edit_file',{'path':'src/a.py'}),('read_file',{'path':'src/bom.txt','start_line':'2'}),F]); tr=tool_results(); check('broken JSON, unknown tool, missing argument survive',all(x.startswith('Error') for x in tr[:3]) and 'two' in tr[3],tr)
r,e=run(['text']*5); check('silent model stops',e and 'stopped using its tools' in r,r[:200]); r,e=run([('read_file',{'path':'src/bom.txt'})]*8); check('repeating model stops',e and 'repeated' in r,r[:200])
for a in (dict(title='x'),dict(title='t',instructions='i',files_may_change=['../**']),dict(title='t',instructions='i',files_may_change=[]),dict(title='t',instructions='i',files_may_change=['a'],checks=[{'name':'x','command':'a\nb'}]),dict(title='t',instructions='i',files_may_change=['a'],read_first=['.env'])):
    r,e=c.call('run_order',a); check(f'bad order refused: {list(a.values())[-1]}',e and r.startswith('Refused'),r)
# cancel, and busy
f.script=['slow']; i=c.send('tools/call',{'name':'run_order','arguments':dict(title='c',instructions='i',files_may_change=['a'],checks=[])}); time.sleep(1.5)
r,e=c.call('run_order',dict(title='t',instructions='i',files_may_change=['a'],checks=[])); check('second order at the same time is refused',e and 'busy' in r,r)
c.send('notifications/cancelled',{'requestId':i},note=True); time.sleep(1); r,e=run([F]); check('cancel frees the model at once',not e,r[:200]); check('cancelled order recorded','cancelled: c' in c.call('status',{})[0]); check('progress was sent',any('step 1' in x for x in c.progress))
feedtext=open(os.path.join(T,'feed.log'),encoding='utf-8').read(); check('no escape codes in the live feed','\x1b' not in feedtext)
# closing Claude in the middle of an order
f.script=['slow']; c.send('tools/call',{'name':'run_order','arguments':dict(title='c',instructions='i',files_may_change=['a'],checks=[])}); time.sleep(1); t0=time.time(); err=c.close(); check('worker exits when Claude goes away',time.time()-t0<8 and not err,err)
subprocess.run(['cmd','/c','rmdir',P+r'\src\junction']); shutil.rmtree(T,ignore_errors=True); print(f'\n{ok} passed, {bad} failed'); sys.exit(1 if bad else 0)
