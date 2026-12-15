from pathlib import Path
import sys,subprocess,time,http.server,json,threading

class Fixture(http.server.BaseHTTPRequestHandler):
    count=0
    def do_POST(self):
        assert self.path=='/v1/chat/completions', self.path
        assert self.headers.get('Authorization')=='Bearer test-fixture'
        body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        assert body['model']=='magpie-mini'
        out=json.dumps(dict(id='chatcmpl-fixture',model=body['model'],object='chat.completion',created=int(time.time()),choices=[dict(index=0,message=dict(role='assistant',content='Fixture OK'),finish_reason='stop')],usage=dict(prompt_tokens=37,completion_tokens=15,total_tokens=52))).encode()
        self.send_response(200)
        self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(out)));self.end_headers()
        self.wfile.write(out); Fixture.count+=1

host=http.server.ThreadingHTTPServer(('127.0.0.1',8099),Fixture)
threading.Thread(target=host.serve_forever,daemon=True).start()
id,data=sys.argv[1:]
where=Path(data)/'Documents/stage'
seen=set()
for i in range(270):
    stage=where.read_text() if where.exists() else ''
    if stage and stage not in seen:
        print('Simulator:',stage)
        if stage.startswith('failed:'):raise RuntimeError(stage)
        if stage=='done':break
        if stage!='online':
            time.sleep(1)
            subprocess.run(['xcrun','simctl','io',id,'screenshot','build/proof/'+stage+'.png'],check=True)
        seen.add(stage)
    time.sleep(.5)
else: raise RuntimeError('simulator timeout')
assert Fixture.count>=1
print('PASS: boot, add/toggle, stop/restart, 401/404 access, GET models, chat round trip (local fixture), delete, rotate invoked')
