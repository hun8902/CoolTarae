'use strict';
const el = selector => document.querySelector(selector);
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
const strand = el('#spin use');
for (let i=1; i<=16; i++) {
  const line = strand.cloneNode();
  line.setAttribute('transform','translate('+(-5*i)+' '+(i*5)+') rotate('+(.45*i)+' 1050 420)');
  line.setAttribute('stroke-width',String(.9 + i%3*.26));
  line.setAttribute('opacity',String(.8-i*.035));
  el('#spin').append(line);
}
function progress(){
  const range = document.documentElement.scrollHeight - innerHeight;
  el('.ruler').style.transform = 'scaleX('+ Math.min(1,Math.max(0,scrollY/Math.max(1,range)))+')';
}
addEventListener('scroll',progress,{passive:true});
addEventListener('resize',progress);
progress();

let platform = 'mac';
function showImage(target, name, alt){
  target.alt = alt;
  target.src = 'assets/' + (platform==='windows'?'windows-':'') + name + '.png';
  if (!reduce.matches && target.animate) target.animate([{opacity:.6,transform:'scale(1.012)'},{opacity:1,transform:'scale(1)'}],{duration:320,easing:'ease-out'});
}
function choose(selector,action) {
  const buttons = Array.from(document.querySelectorAll(selector));
  function pick(button) {
    buttons.forEach(b => b.setAttribute('aria-pressed',String(b===button)));
    action(button);
  }
  buttons.forEach((button,i)=>{
    button.addEventListener('click',()=>pick(button));
    button.addEventListener('keydown',e=>{
      const dir = {ArrowDown:1, ArrowRight:1, ArrowLeft:-1, ArrowUp:-1}[e.key];
      if (!dir) return;
      e.preventDefault();
      const next=buttons[(i+dir+buttons.length)%buttons.length];
      next.focus();
      pick(next);
    });
  });
}
choose('[data-screen]',b=>showImage(el('#heroImg'),b.dataset.screen,'CoolTarae 기록 화면 · '+b.textContent+' 모드'));
el('.chapters').dataset.caption=el('.chapters span').textContent;
choose('[data-view]',b=>{
  el('.chapters').dataset.caption=b.querySelector('span').textContent;
  showImage(el('#current'),b.dataset.view,b.querySelector('b').textContent+' 화면');
});
function switchPlatform(os){
  platform=os;
  document.querySelectorAll('[data-os]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.os===os)));
  const theme=el('[data-screen][aria-pressed=true]');
  const chapter=el('[data-view][aria-pressed=true]');
  showImage(el('#heroImg'),theme.dataset.screen,'CoolTarae 기록 화면 · '+theme.textContent+' 모드');
  showImage(el('#current'),chapter.dataset.view,chapter.querySelector('b').textContent+' 화면');
}
document.querySelectorAll('.systems').forEach(group=>{
  group.addEventListener('click',e=>{
    const b=e.target.closest('button');
    if (b) switchPlatform(b.dataset.os);
  });
  group.addEventListener('keydown',e=>{
    if (!['ArrowLeft','ArrowRight'].includes(e.key)) return;
    e.preventDefault();
    switchPlatform(platform==='mac'?'windows':'mac');
    group.querySelector('[aria-pressed=true]').focus();
  });
});
if (location.hash==='#windows' || /Windows/.test(navigator.userAgent)) switchPlatform('windows');
const modal=el('dialog');
el('.enlarge').addEventListener('click',()=>{
  const stage = el('#current');
  el('dialog img').src = stage.src;
  el('dialog img').alt = stage.alt;
  modal.showModal();
  modal.scrollLeft = 0;
});
modal.addEventListener('click',e=>{if(e.target!==el('dialog img'))modal.close()});
el('#menubtn').addEventListener('click',e=>{
  const menu = el('#sample-menu');
  menu.hidden = !menu.hidden;
  e.currentTarget.setAttribute('aria-expanded',String(!menu.hidden));
});
const clip = el('video');
let paused=reduce.matches;
const play = () => clip.play().catch(()=>{el('#play').textContent='영상 재생'});
el('#play').addEventListener('click',()=>{
  paused=!clip.paused;
  if (paused) clip.pause();
  else play();
});
clip.addEventListener('play',()=>{el('#play').textContent='일시 정지'});
clip.addEventListener('pause',()=>{el('#play').textContent='영상 재생'});
if ('IntersectionObserver' in window) new IntersectionObserver(([entry])=>{
  if (!entry.isIntersecting) clip.pause();
  else if (!paused) play();
},{threshold:0.25}).observe(clip);
