# scripted stand-in for llama-server: replies come from a list
import json,threading,time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
class Fake:
    def __init__(s): 
        s.script=[]; s.seen=[]; s.delay=0; o=s
        class H(BaseHTTPRequestHandler):
            def log_message(*a): pass
            def do_GET(h): b=b'{"default_generation_settings":{"n_ctx":65536}}'; h.send_response(200); h.send_header('Content-Length',str(len(b))); h.end_headers(); h.wfile.write(b)
            def do_POST(h):
                o.seen.append(json.loads(h.rfile.read(int(h.headers['Content-Length'])))); h.send_response(200); h.end_headers()
                step=o.script.pop(0) if o.script else ('finish',{'status':'blocked','summary':'script over'})
                def ev(d,f=None): h.wfile.write(b'data: '+json.dumps({'choices':[{'delta':d,'finish_reason':f}]}).encode()+b'\n\n'); h.wfile.flush()
                try:
                    if step=='slow':
                        for i in range(300): ev({'content':'x'}); time.sleep(.1)
                    if step=='text': ev({'content':'hello \x1b[31mred'}); ev({},'stop')
                    else:
                        n,a=step; ev({'tool_calls':[{'index':0,'id':'c','function':{'name':n,'arguments':a if isinstance(a,str) else json.dumps(a)}}]}); ev({},'tool_calls')
                    h.wfile.write(b'data: {"choices":[],"usage":{"completion_tokens":5,"total_tokens":900}}\n\ndata: [DONE]\n\n')
                except OSError: o.dropped=True
        s.srv=ThreadingHTTPServer(('127.0.0.1',0),H); s.port=s.srv.server_port; threading.Thread(target=s.srv.serve_forever,daemon=True).start()
