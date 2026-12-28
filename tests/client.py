import json,subprocess,threading,queue,os,sys,time
WORKER=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),'claude-qwen','qwen-worker.py')
class C:
    def __init__(s,project,port=9931,orders=None,feed=None,extra={}):
        env=dict(os.environ,QWEN_WORKER_PROJECT=project,QWEN_WORKER_PORT=str(port),**extra)
        if orders: env['QWEN_WORKER_ORDERS']=orders
        if feed: env['QWEN_WORKER_FEED']=feed
        s.p=subprocess.Popen([sys.executable,'-I','-B','-X','utf8',WORKER],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=env)
        s.q=queue.Queue(); s.n=0; s.progress=[]
        threading.Thread(target=s.rd,daemon=True).start()
    def rd(s):
        for l in s.p.stdout:
            j=json.loads(l)
            if j.get('method')=='notifications/progress': s.progress.append(j['params']['message'])
            else: s.q.put(j)
    def send(s,m,p=None,note=False):
        s.n+=1; d={'jsonrpc':'2.0','method':m,'params':p or {}}
        if not note: d['id']=s.n
        s.p.stdin.write(json.dumps(d).encode()+b'\n'); s.p.stdin.flush(); return s.n
    def call(s,name,args,t=900):
        s.send('tools/call',{'name':name,'arguments':args,'_meta':{'progressToken':'t'}}); r=s.q.get(timeout=t)['result']; return r['content'][0]['text'],r['isError']
    def close(s): s.p.stdin.close(); s.p.wait(20); return s.p.stderr.read().decode()
