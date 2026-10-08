#!/bin/bash
cd "$(dirname "$0")"
LOG="$(pwd)/caplog_review_server.log"
: > "$LOG"
exec 2>>"$LOG"

log(){ echo "$@" >> "$LOG"; }
log "date: $(date)"

unset DEVELOPER_DIR
log "probe python3(no DEVELOPER_DIR): $(python3 -c 'print("PY_OK")' 2>&1 | tail -1)"
log "probe ruby: $(ruby -e 'puts "RB_OK"' 2>&1 | tail -1)"
log "probe node: $(node -e 'console.log("NODE_OK")' 2>&1 | tail -1)"
log "probe npx: $(command -v npx || echo none)"
log "probe dart: $(command -v dart || echo none)"
log "probe flutter: $(command -v flutter || echo none)"
log "PATH: $PATH"

MODE=""
python3 -c 'print(1)' >/dev/null 2>&1 && MODE=py
[ -z "$MODE" ] && node -e '1' >/dev/null 2>&1 && MODE=node
[ -z "$MODE" ] && ruby -e '1' >/dev/null 2>&1 && MODE=rb
log "MODE=$MODE"

cat > /tmp/caplog_static_server.js <<'JS'
const http=require('http'),fs=require('fs'),p=require('path');
const root=process.argv[2],port=parseInt(process.argv[3],10);
const T={'.html':'text/html','.js':'text/javascript','.mjs':'text/javascript','.css':'text/css','.json':'application/json','.png':'image/png','.jpg':'image/jpeg','.jpeg':'image/jpeg','.gif':'image/gif','.svg':'image/svg+xml','.wasm':'application/wasm','.ttf':'font/ttf','.otf':'font/otf','.woff':'font/woff','.woff2':'font/woff2','.ico':'image/x-icon','.bin':'application/octet-stream','.symbols':'text/plain','.map':'application/json','.mp3':'audio/mpeg','.txt':'text/plain'};
http.createServer((req,res)=>{
  let u=decodeURIComponent(req.url.split('?')[0]);
  if(u==='/')u='/index.html';
  let f=p.join(root,u);
  if(!f.startsWith(root)){res.writeHead(403);return res.end();}
  fs.stat(f,(e,s)=>{
    if(e||!s.isFile()){res.writeHead(404);return res.end('not found');}
    res.writeHead(200,{'Content-Type':T[p.extname(f).toLowerCase()]||'application/octet-stream','Cache-Control':'no-store','Cross-Origin-Opener-Policy':'same-origin','Cross-Origin-Embedder-Policy':'credentialless'});
    fs.createReadStream(f).pipe(res);
  });
}).listen(port,'127.0.0.1',()=>console.log('listening '+port));
JS

serve(){ # $1=port $2=dir
  case "$MODE" in
    py)   ( cd "$2" && nohup python3 -m http.server "$1" --bind 127.0.0.1 >>"$LOG" 2>&1 & ) ;;
    node) ( nohup node /tmp/caplog_static_server.js "$(cd "$2" && pwd)" "$1" >>"$LOG" 2>&1 & ) ;;
    rb)   ( cd "$2" && nohup ruby -run -e httpd -- -p "$1" -b 127.0.0.1 . >>"$LOG" 2>&1 & ) ;;
    *)    log "NO RUNTIME AVAILABLE" ;;
  esac
  log "started $1 <- $2"
}

serve 8801 apps/passenger_app/build/web
serve 8802 apps/merchant_app/build/web
serve 8803 apps/driver_app/build/web
sleep 4
for port in 8801 8802 8803; do
  log "curl $port -> $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:$port/index.html)"
done
log "--- listening ---"
lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | grep -E '880[123]' >> "$LOG"

echo "Caplog review servers: 8801 passenger / 8802 merchant / 8803 driver"
echo "Keep this window open during the review."
sleep 100000
