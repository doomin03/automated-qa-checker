import React,{useEffect,useState} from 'react';
import {BlueprintPage} from '../pages/blueprint/index.js';
import {Shell} from './Shell.jsx';
const routes=new Set(['/','/qa/blueprints','/qa/shared']);
export function App(){
 const [path,setPath]=useState(()=>window.location.pathname);
 useEffect(()=>{const onPop=()=>setPath(window.location.pathname);window.addEventListener('popstate',onPop);return()=>window.removeEventListener('popstate',onPop);},[]);
 function navigate(event){if(event.button!==0||event.ctrlKey||event.metaKey||event.shiftKey||event.altKey)return;event.preventDefault();const next=event.currentTarget.pathname;if(next!==path){window.history.pushState(null,'',next);setPath(next);}}
 return <Shell path={path} navigate={navigate}>{routes.has(path)?<BlueprintPage key={path} section={path==='/qa/shared'?'shared':'blueprint'}/>:<main><h1>페이지를 찾을 수 없습니다.</h1></main>}</Shell>;
}
