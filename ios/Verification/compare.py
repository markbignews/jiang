"""Generate the offline web/iOS comparison from exported XCTest attachments.
Run with the directory that contains the unmodified screenshot attachments.
"""
from pathlib import Path
from base64 import b64encode
from concurrent.futures import ThreadPoolExecutor
from tempfile import TemporaryDirectory
import sys,subprocess,json
root=Path(__file__).resolve().parent
refs=root.parent.parent/'docs/ref'
source=Path(sys.argv[1])
# xcresulttool names files by UUID. Resolve the original attachment labels.
attachments={}
if (source/'manifest.json').exists():
 for suite in json.loads((source/'manifest.json').read_text()):
  for item in suite['attachments']:
   name=item['suggestedHumanReadableName']
   key=name.split('_')[0]
   if Path(name).suffix[1:].isdigit(): key+=Path(name).suffix
   attachments[key]=source/item['exportedFileName']
def find(name):
 if name in attachments: return attachments[name]
 candidates=list(source.glob(name+'_*.png')) or list(source.glob(name+'.png'))
 assert len(candidates)==1,(name,candidates)
 return candidates[0]
def preview(pair):
 path,out=pair
 subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','92','--resampleWidth','402',str(path),'--out',str(out)],check=True,stdout=subprocess.DEVNULL)
 return 'data:image/jpeg;base64,'+b64encode(out.read_bytes()).decode()
def appimage(key):
 return find(key)
titles="起名 说一句 正在听 纸条 起飞 还在路上 到达提醒 靠近奖牌 空中送奖 领取奖章 我的奖项 奖章详情 有人说 颁奖 送出奖章 已颁奖 设置".split()
rows=[]
files=[]
def sample(group,n,label,ref,app,frame=None):
 i=len(files)
 files.append(app)
 if frame is None: files.append(ref)
 rows.append([group,n,label,frame,i])
for g,key in enumerate(['light','dark']):
 pages=sorted((refs/'screens').glob(key+'-*.png'))
 assert len(pages)==17
 for i,p in enumerate(pages):
  a=appimage(p.stem)
  sample(g,i+1,titles[i],p,a)
motion=['takeoff','deliver','pickup']
timings=[[0,.25,.5,.7,.84,1,1.3,1.6,1.9,2.2,2.5,2.8],[0,.4,.8,1,1.2,1.4,1.65,1.9,2.6,2.9,3.3,4.2],[0,.8,1.5,2.1,2.4,2.9,3.2,3.4,3.6,3.9,4.2,4.6]]
for g,key in enumerate(motion):
 for i,t in enumerate(timings[g]):
  a=find(f'{key}-{i:02}-{t:.2f}') if attachments else next(source.glob(f'{key}-{i:02}-*'))
  sample(g+2,i+1,f'{t:.2f} 秒',None,a,i)
def refresh(path):
 name = next((k for k,v in attachments.items() if v==path),path.name.split('_')[0].removesuffix('.png'))
 subprocess.run(['sips','-s','format','png','--resampleWidth','402',str(path),'--out',str(root/(name+'.png'))],check=True,stdout=subprocess.DEVNULL)
assert len(rows)==70
with ThreadPoolExecutor(4) as pool:
 list(pool.map(refresh,files[:68:2]))
with TemporaryDirectory() as tmp:
 with ThreadPoolExecutor(5) as pool:
  images=list(pool.map(preview,[(p,Path(tmp)/f'{i}.jpg') for i,p in enumerate(files)]))
sheets=['data:image/png;base64,'+b64encode((refs/'motion'/(k+'.png')).read_bytes()).decode() for k in motion]
html="""<!doctype html><html lang="zh-Hans"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>奖奖 · 网页与 iPhone Air 逐帧对照</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f7f5ef;color:#33291f;font:15px -apple-system,BlinkMacSystemFont,sans-serif}main{margin:auto;max-width:960px;padding:24px 16px 34px}header,nav,.controls{display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap}h1{font-size:23px;margin:0}small,footer{color:#756857}nav{margin:20px 0 10px;border-bottom:1px solid #dad3c7;justify-content:start;gap:4px;padding-bottom:10px}button{font:inherit;color:inherit;padding:8px 14px;border:1px solid #dcd5c8;background:#fffdf9;border-radius:8px;cursor:pointer}button[aria-pressed=true]{background:#473326;color:white;border-color:#473326}button:hover{border-color:#9c6741}button:disabled{opacity:.42;cursor:default}button:focus-visible{outline:3px solid #a96435}#screen{display:flex;justify-content:center;gap:clamp(10px,4vw,32px)}figure{margin:0;width:min(44vw,29vh,390px);text-align:center}figcaption{font-size:14px;letter-spacing:.5px;margin:12px 0 8px;color:#70533b}img{width:100%;display:block}#ref,#native{border-radius:12px;box-shadow:0 3px 14px #593a1716;overflow:hidden}#ref.sheet{aspect-ratio:268/562;background-size:600% 213.523%;background-repeat:no-repeat}#number{font-variant-numeric:tabular-nums;font-size:14px;color:#74624f}#label{font-size:19px;font-weight:600}input{width:100%;accent-color:#925f33;margin:18px 0 8px}footer{line-height:1.6;margin-top:12px;font-size:13px}#actions{display:flex;gap:6px}#actions button{font-size:14px} @media(max-width:650px){main{padding:14px 10px}button{font-size:13px;padding:7px 8px}figure{width:45vw}#label{font-size:16px}h1{font-size:20px}}
</style>
<main><header><h1>奖奖 · 画面对照</h1><small>34 组页面　／　36 组动画采样</small></header><nav id="nav"></nav>
<section class="controls"><strong id="label"></strong><span id="number"></span><div id="actions"><button id="prev">上一张</button><button id="play">自动看</button><button id="next">下一张</button></div></section>
<section id="screen"><figure><figcaption>网页参考</figcaption><div id="ref"></div></figure><figure><figcaption>iPhone Air 模拟器</figcaption><img id="native" alt="App 截图"></figure></section>
<input id="range" type="range" min="0" step="1" aria-label="切换对照图">
<footer>用左右方向键或拖动滑块切换。网页使用交接实录，iOS 使用模拟器截图，保留状态栏和安全区。日期、纸条内容及小猫的动作会有差异。动画按标注时间取样，自动查看按等间隔切图。</footer></main>
<script>
const rows=ROWS, images=IMAGES, sheets=SHEETS,groups=['浅色','深色','寄出','送奖','给陌生人颁奖'];
const el=id=>document.getElementById(id);let g=0,pos=0,items=[],timer;
function stop(){clearInterval(timer);timer=null;el('play').textContent='自动看'}
function show(n){pos=Math.max(0,Math.min(n,items.length-1));const [group,num,label,frame,i]=items[pos];el('range').value=pos;el('label').textContent=label;el('number').textContent=num+' / '+items.length;el('prev').disabled=!pos;el('next').disabled=pos===items.length-1;
el('native').src=images[i];const ref=el('ref');ref.replaceChildren();ref.className='';ref.removeAttribute('style');
if(frame===null){const web=new Image();web.alt='网页截图';web.src=images[i+1];ref.append(web)}
else{ref.className='sheet';ref.style.backgroundImage='url('+sheets[g-2]+')';ref.style.backgroundPosition=(frame%6)*20+'% '+(38+Math.floor(frame/6)*600)/638*100+'%'}}
function select(j){stop();g=j;items=rows.filter(r=>r[0]===g);el('range').max=items.length-1;Array.from(el('nav').children).forEach((b,k)=>b.setAttribute('aria-pressed',k===g));show(0)}
groups.forEach((name,k)=>{const b=document.createElement('button');b.textContent=name;b.onclick=()=>select(k);el('nav').append(b)});
el('play').onclick=()=>{if(timer){stop();return}if(pos===items.length-1)show(0);el('play').textContent='暂停';timer=setInterval(()=>{show(pos+1);if(pos===items.length-1)stop()},900)};
el('prev').onclick=()=>{stop();show(pos-1)};el('next').onclick=()=>{stop();show(pos+1)};el('range').oninput=e=>{stop();show(Number(e.target.value))};document.onkeydown=e=>{if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();stop();show(pos+(e.key==='ArrowLeft'?-1:1))}};select(0)
</script></html>"""
for k,v in [('ROWS',rows),('IMAGES',images),('SHEETS',sheets)]:html=html.replace(k,json.dumps(v,ensure_ascii=False),1)
(root/'Compare.html').write_text(html)
print('Verified',len(rows),'comparisons',len(images),'images',len(sheets),'sheets')
