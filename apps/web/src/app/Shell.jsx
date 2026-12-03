import React,{useState} from 'react';

// 로고 「픽셀 Q」: 글자 없이 아이콘만. 칸은 currentColor라 밝은 테마는 검정, 어두운 테마는 흰색이 된다.
const CELLS=[[2,2],[11.5,2],[21,2],[2,11.5],[21,11.5],[2,21],[11.5,21]];
export function Logo(){
 return <svg viewBox="0 0 32 32" aria-hidden="true">{CELLS.map(([x,y])=><rect key={x+'-'+y} x={x} y={y} width="8" height="8" rx="2.2" fill="currentColor"/>)}<rect x="22.5" y="22.5" width="8" height="8" rx="2.2" fill="var(--logo-tail)"/></svg>;
}

const MOON='M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z',SUN='M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4';
function initialTheme(){
 try{const saved=localStorage.getItem('qa-theme');if(saved==='light'||saved==='dark')return saved;}catch{}
 return window.matchMedia?.('(prefers-color-scheme: dark)').matches?'dark':'light';
}
function applyTheme(theme){document.documentElement.dataset.theme=theme;try{localStorage.setItem('qa-theme',theme);}catch{}}

const TABS=[['/qa/blueprints','XML·Blueprint'],['/qa/shared','공용 시나리오·실행']];
export function Shell({path,navigate,children}){
 const [theme,setTheme]=useState(()=>{const t=initialTheme();applyTheme(t);return t;});
 const toggle=()=>{const next=theme==='dark'?'light':'dark';applyTheme(next);setTheme(next);};
 const active=path==='/qa/shared'?'/qa/shared':'/qa/blueprints';
 return <>
  <header className="topbar">
   <a className="brand" href="/qa/blueprints" aria-label="홈" onClick={navigate}><Logo/></a>
   <nav aria-label="QA 기능" className="tabs">{TABS.map(([href,label])=><a key={href} href={href} onClick={navigate} aria-current={active===href?'page':undefined}>{label}</a>)}</nav>
   <span className="spacer"/>
   <button className="icon-only" onClick={toggle} aria-label={theme==='dark'?'밝은 테마로 전환':'어두운 테마로 전환'}><svg className="ico" viewBox="0 0 24 24" aria-hidden="true"><path d={theme==='dark'?SUN:MOON}/></svg></button>
  </header>
  {children}
 </>;
}
