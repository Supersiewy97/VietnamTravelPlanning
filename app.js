(function(){
  var boxes=document.querySelectorAll('input[type=checkbox][data-key]');
  function sync(key,val){boxes.forEach(function(b){if(b.dataset.key===key)b.checked=val;});}
  boxes.forEach(function(box){
    var k='hcm-trip-'+box.dataset.key, v=null;
    try{v=localStorage.getItem(k);}catch(e){}
    if(v!==null)box.checked=v==='1';
    box.addEventListener('change',function(){
      try{localStorage.setItem(k,box.checked?'1':'0');}catch(e){}
      sync(box.dataset.key,box.checked);
    });
  });
  // Re-read ticks when coming back to a page (bfcache) or another tab changes them
  function reload(){boxes.forEach(function(b){var v=null;try{v=localStorage.getItem('hcm-trip-'+b.dataset.key);}catch(e){}if(v!==null)b.checked=v==='1';});}
  window.addEventListener('pageshow',function(e){if(e.persisted){reload();document.documentElement.classList.remove('back');}});
  window.addEventListener('storage',reload);
  // Page turning: swipe left/right on phones, arrow keys on desktop
  var prev=document.querySelector('.pager a[rel=prev]'), next=document.querySelector('.pager a[rel=next]');
  function go(a,back){if(!a)return;document.documentElement.classList.toggle('back',!!back);try{sessionStorage.setItem('hcm-back',back?'1':'0');}catch(e){}location.href=a.href;}
  try{if(sessionStorage.getItem('hcm-back')==='1')document.documentElement.classList.add('back');sessionStorage.removeItem('hcm-back');}catch(e){}
  if(prev)prev.addEventListener('click',function(){document.documentElement.classList.add('back');try{sessionStorage.setItem('hcm-back','1');}catch(e){}});
  document.addEventListener('keydown',function(e){if(e.altKey||e.ctrlKey||e.metaKey||/INPUT|TEXTAREA/.test(e.target.tagName))return;if(e.key==='ArrowRight')go(next);if(e.key==='ArrowLeft')go(prev,true);});
  var sx=0,sy=0,st=0,ok=false;
  document.addEventListener('touchstart',function(e){if(e.touches.length!==1){ok=false;return;}var t=e.touches[0];sx=t.clientX;sy=t.clientY;st=Date.now();ok=!e.target.closest('.topnav');},{passive:true});
  document.addEventListener('touchend',function(e){if(!ok)return;ok=false;var t=e.changedTouches[0],dx=t.clientX-sx,dy=t.clientY-sy;if(Date.now()-st>600||Math.abs(dx)<70||Math.abs(dx)<Math.abs(dy)*2)return;if(dx<0)go(next);else go(prev,true);},{passive:true});
  // Opening a day from a link: open the target details if it is closed
  function openTarget(){var t=location.hash&&document.querySelector(location.hash);if(t&&t.tagName==='DETAILS')t.open=true;}
  window.addEventListener('hashchange',openTarget);openTarget();
  // Soft settle on chapter-opener photos
  if('IntersectionObserver' in window && !matchMedia('(prefers-reduced-motion: reduce)').matches){
    var els=document.querySelectorAll('.reveal');
    els.forEach(function(el){el.classList.add('pre');});
    var io=new IntersectionObserver(function(es){es.forEach(function(e){if(e.isIntersecting){e.target.classList.remove('pre');io.unobserve(e.target);}});},{threshold:.15});
    els.forEach(function(el){io.observe(el);});
  }
})();
