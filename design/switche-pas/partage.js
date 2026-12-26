// Redraws site/partage.png. Serve site/ on :8099, run draw.py OUT, then: node partage.js OUT/switch-body.svgfrag
const {chromium}=require('playwright');const fs=require('fs');
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:1200,height:630}});
const body=fs.readFileSync(process.argv[2],'utf8');
await p.goto('http://localhost:8099/404.html');
await p.setContent(`<!doctype html><html data-l="fr"><head><base href="http://localhost:8099/"><link rel=stylesheet href=sp.css><style>body{width:1200px;height:630px;overflow:hidden;position:relative}h1{position:absolute;left:62px;top:74px;font-size:112px;line-height:.95;letter-spacing:-.045em;width:660px;text-wrap:wrap}p{position:absolute;left:68px;bottom:58px;font-size:33px;font-weight:700}.plaque{position:absolute;width:540px;right:14px;top:78px}.bande{position:absolute;inset:auto 0 0 0;height:26px;background:#15473A;border-top:8px solid #0C2E25}</style></head><body><h1>Fais ton<br>épicerie<br>en français.</h1><p>Do your groceries in French.<br>Saturdays, Boyce Market, Fredericton</p><div class=plaque data-f=on><svg viewBox="0 88 460 360">${body}</svg></div><div class=bande></div></body></html>`);
await p.waitForTimeout(300);await p.evaluate(()=>document.fonts.ready);await p.screenshot({path:'/home/user/Bilingua-App/site/partage.png'});
await b.close()})()
