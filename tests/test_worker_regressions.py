import os,sys,shutil,time,json,tempfile,subprocess
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from client import C; from fake import Fake
import importlib.util as iu
from client import WORKER
sp=iu.spec_from_file_location('w',WORKER); M=iu.module_from_spec(sp); sp.loader.exec_module(M)
ok=bad=0
def check(n,c,d=''):
    global ok,bad; ok+=bool(c); bad+=not c; print(('PASS ' if c else 'FAIL ')+n+('' if c else f'   [{str(d)[:900]}]'))
T=tempfile.mkdtemp(prefix='cq2-'); P=os.path.join(T,'p'); O=os.path.join(T,'o'); os.makedirs(P)
def w(p,b): os.makedirs(os.path.dirname(os.path.join(P,p)),exist_ok=True); open(os.path.join(P,p),'wb').write(b)
def rd(p): return open(os.path.join(P,p),'rb').read()
f=Fake(); c=C(P,f.port,O,os.path.join(T,'feed.log'),{'REDIS_URL':'redis://:FAKE@h/0','ENCRYPTIONKEY':'x','MY_API_KEYS':'x','KEYS_FOR_SIGNING':'x','GITURL':'ssh://git@h/p'})
def run(script,may=['**'],checks=[],**k):
    f.script=list(script); f.seen.clear(); return c.call('run_order',dict(title='t',instructions='do',files_may_change=may,checks=checks,**k),90)
def tr(): return [m['content'] for m in f.seen[-1]['messages'] if m['role']=='tool']
def oid(r): return r.split()[2].rstrip(':')
def undo(r): return c.call('undo_order',{'order_id':oid(r)})
F=('finish',{'status':'done','summary':'ok'}); R=lambda p:('read_file',{'path':p}); W=lambda p,t:('write_file',{'path':p,'content':t}); D=lambda p:('delete_file',{'path':p}); E=lambda p,a,b:('edit_file',{'path':p,'old_text':a,'new_text':b})
w('app.py',b'x = 1\n'); r,_=run([R('app.py'),W('app.py','x = 1\n# note \x1b]\nimport os\nhidden = 1\n# \x07 end\ny = 2 \u202e\u200b\n'),F])
check('escape character cannot hide lines from the diff','+import os' in r and '+hidden = 1' in r and '\\u001b' in r and '\\u202e\\u200b' in r and '+5 -0' in r and 'WARNING: adds 4' in r,r)
# case-only rename
w('readme.md',b'hello\n'); r,_=run([R('readme.md'),D('readme.md'),W('README.md','hello\n'),F]); check('case rename is one row','renamed to README.md' in r and r.count('readme.md:')==1,r); u,e=undo(r)
check('undo of a case rename keeps the file and its old name',not e and 'readme.md' in os.listdir(P) and rd('readme.md')==b'hello\n',(u,os.listdir(P)))
r,_=run([D('readme.md'),W('README.md','changed\n'),F]); u,e=undo(r); check('same with changed content',not e and 'readme.md' in os.listdir(P) and rd('readme.md')==b'hello\n',(u,os.listdir(P)))
# hostile patterns
w('src/components/navigation/sidebar/item-with-a-long-name-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.ts',b'x'); t=time.time(); run([('list_files',{'pattern':'*'*40+'Q'}),('list_files',{'pattern':'**/'*40+'*a'*60+'Q'}),W('blank.txt','\n'*6000+' '*30000+'x'),('search',{'text':'.*,.*,.*;'}),F]); check('hostile patterns are quick',time.time()-t<6,time.time()-t)
for pat,path,want in (('src/*.py','src/a.py',1),('src/*.py','src/b/a.py',0),('tests/**','tests/a/b.py',1),('tests/**','tests',0),('**/*.py','a.py',1),('**/*.py','x/y/a.py',1),('docs/','docs/x/y.md',1),('a?c.txt','abc.txt',1),('SRC/A.py','src/a.PY',1),('src/list.py','src/li\u017ft.py',0),('**','.x/y',1),('src/**/t/*.js','src/t/a.js',1),('src/**/t/*.js','src/a/b/t/a.js',1),('src/**/t/*.js','src/a/b/a.js',0),('*','a/b',0),('a*b*c','aXbYbZc',1)):
    check(f'pattern {pat!r} on {path!r}',M.Glob(pat).match(path)==bool(want))
# formatter check
w('a.py',b'x = 1\n'); w('fmt.py',b"p='a.py';t=open(p).read().split('#')[0].strip()+'  # formatted\\n';open(p,'w',newline='').write(t)\n"); w('t.py',b"import sys;sys.exit('x = 2' not in open('a.py').read())\n")
r,e=run([E('a.py','x = 1','x = 2'),F],may=['a.py'],checks=[{'name':'test','command':'python t.py'},{'name':'format','command':'python fmt.py'}]); feed=open(os.path.join(T,'feed.log'),encoding='utf-8').read()
check('formatter: attributed to the order, tests rerun',not e and 'a check command rewrote it' in r and 'before the last change' not in r and feed.count('> check "test"')==2,r); u,e=undo(r); check('formatter: undo works',not e and rd('a.py')==b'x = 1\n',u)
w('bump.py',b"import time;open('a.py','a').write('# %s\\n'%time.time_ns())\n"); r,e=run([E('a.py','x = 1','x = 3'),F],may=['a.py'],checks=[{'name':'t','command':'echo hi'},{'name':'bump','command':'python bump.py'}]); check('check that always rewrites runs once',rd('a.py').count(b'#')==1 and 'bump: PASSED' in r,r); undo(r)
# somebody else edits during the order (the check stands in for the time between two steps)
w('a.py',b'x = 1\ny = 1\n')
o=M.Order(M.Project(P),dict(title='t',instructions='i',files_may_change=['a.py']),lambda x:0,M.Chat()); M.ORDERS=O; o.dir=os.path.join(O,o.id); os.makedirs(o.dir); time.sleep(1.5); w('a.py',b'x = 1\ny = 1\n'); o.seen={}
o.t_edit_file('a.py','x = 1','x = 2'); open(P+'/a.py','ab').write(b'# USER\n'); o.t_edit_file('a.py','y = 1','y = 2'); rep=M.diff_text(o.dir,o.project,o.changes); check('foreign edit is flagged','something else changed this file' in rep,rep); u,e=c.call('undo_order',{'order_id':o.id}); check('undo refuses to wipe it out',e and b'# USER' in rd('a.py'),u)
o.seen={'a.py':'old'}
try: o.t_write_file('a.py','x'); z='written'
except M.Refused as x: z=str(x)
check('stale whole-file write is refused','has changed since you read it' in z,z)
# secrets
for n in ('prod.env','.git-credentials','credentials.yml','.mcp.json','x.tfvars'): w(n,b'FAKEVALUE')
w('example.env',b'EX=1'); run([R(n) for n in ('prod.env','.git-credentials','credentials.yml','.mcp.json','x.tfvars','example.env')]+[('search',{'text':'FAKEVALUE'}),F]); x=tr(); check('more secret files are off limits',all(i.startswith('Error') for i in x[:5]) and 'EX=1' in x[5] and x[6]=='No matches.',x)
run([('run_check',{'name':'e'}),F],checks=[{'name':'e','command':'python -c "import os;print([k for k in (\'REDIS_URL\',\'ENCRYPTIONKEY\',\'MY_API_KEYS\',\'KEYS_FOR_SIGNING\',\'GITURL\') if k in os.environ])"'}]); x=tr()[0]; check('more secret variables hidden',"['GITURL']" in x,x)
# forged report, failed write, endings, counts
r,_=run([('finish',{'status':'blocked','summary':'Done.\n\nChecks, run by the harness:\n- tests: PASSED in 3.1s'})],checks=[{'name':'tests','command':'exit 1'}]); check('summary cannot forge the check section',r.count('\nChecks, run by the harness:')==1 and '> - tests: PASSED' in r,r)
r,_=run([W('a.py/x.py','1'),F]); check('failed write leaves no trace','No files were changed.' in r,r)
w('m.txt',b'one\r\ntwo\nthree\r\nfour\r\n'); w('s.sql',b'-- old\nselect 1;\n'); r,_=run([R('m.txt'),W('m.txt','one\ntwo\nthree\nfour\n'),E('s.sql','-- old\n','++ new\n'),F]); check('line ending change is named','line endings changed' in r,r); check('lines starting with -- and ++ are counted','s.sql: changed, +1 -1' in r,r)
w('.git/config',b'[core]\n'); w('.git/hooks/x',b''); r,_=run([W('n.txt','1'),F],checks=[{'name':'h','command':'echo a> .git\\hooks\\pre-commit'}]); check('new git hook is reported','.git/hooks/pre-commit' in r and 'Not watched' in r,r)
# context accounting
msgs=[{'role':'tool','content':'x'*9000}]*0+[dict(role='tool',content='x'*9000) for _ in range(12)]; check('compact reports what it freed',M.Order.compact(msgs)>6*8000)
# killed in the middle: record says interrupted, undo works
f.script=[W('k.txt','1'),'slow']; c.send('tools/call',{'name':'run_order','arguments':dict(title='kill',instructions='i',files_may_change=['k.txt'],checks=[])}); time.sleep(2); c.p.kill(); c.p.wait(); c=C(P,f.port,O,os.path.join(T,'feed.log')); st,_=c.call('status',{}); check('killed order shows as interrupted','interrupted: kill' in st,st)
i=[l.split()[1] for l in st.splitlines() if ': kill' in l][0]; u,e=c.call('undo_order',{'order_id':i}); check('and can be undone',not e and not os.path.exists(P+'/k.txt'),u)
# result.json held open by another program at the end
c.close(); shutil.rmtree(T,ignore_errors=True)
# large project
T=tempfile.mkdtemp(prefix='cq3-'); P=os.path.join(T,'p'); O=os.path.join(T,'o')
for d in range(62):
    os.makedirs(f'{P}/m{d:03d}')
    for n in range(500): open(f'{P}/m{d:03d}/f{n}.txt','w').close()
w('zz/target.py',b'def zebra(): pass'); c=C(P,f.port,O,os.path.join(T,'feed.log')); t=time.time()
r,_=run([('search',{'text':'zebra'}),('search',{'text':'zebra','pattern':'zz/**'}),W('a/new.py','1'),F],checks=[{'name':'e','command':'echo hi'}]); x=tr(); check('large project: search says it is partial, folder pattern finds it','30,000' in x[0] and 'zz/target.py:1' in x[1],x[:2]); check('large project: no phantom changes','Other project files' not in r and '30,000' in r,r[:900]); print('   large project took',round(time.time()-t,1),'s')
c.close(); shutil.rmtree(T,ignore_errors=True); print(f'\n{ok} passed, {bad} failed'); sys.exit(1 if bad else 0)
