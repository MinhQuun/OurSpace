"use client";

import { useCallback, useEffect, useRef, useState } from "react";

type Choice = { id: string; title: string };
export default function AlbumFilter({value,change,disabled}:{value:string;change:(value:string)=>void;disabled:boolean}) {
  const [choices,setChoices]=useState<Choice[]>([]);
  const [busy,setBusy]=useState(true);
  const [error,setError]=useState(false);
  const request=useRef<AbortController|null>(null);
  const load=useCallback(async()=>{
    request.current?.abort();
    const controller=new AbortController();request.current=controller;
    setChoices([]);setBusy(true);setError(false);
    try {
      const response=await fetch("/api/media/album",{cache:"no-store",credentials:"same-origin",signal:controller.signal});
      if(!response.ok)throw new Error("albums unavailable");
      const data=await response.json() as {albums:Choice[]};
      if(!controller.signal.aborted)setChoices(data.albums);
    } catch {if(!controller.signal.aborted)setError(true);}
    finally {if(!controller.signal.aborted)setBusy(false);}
  },[]);
  useEffect(()=>{
    const timer=window.setTimeout(()=>void load(),0);
    const visibility=()=>{
      if(document.visibilityState==="hidden"){request.current?.abort();setChoices([]);setBusy(true);}
      else void load();
    };
    window.addEventListener("pageshow",visibility);document.addEventListener("visibilitychange",visibility);
    return()=>{window.clearTimeout(timer);request.current?.abort();window.removeEventListener("pageshow",visibility);document.removeEventListener("visibilitychange",visibility);};
  },[load]);
  return <fieldset disabled={disabled}>
    <legend>Album</legend>
    <select aria-label="Album" value={value} onChange={event=>change(event.target.value)}>
      <option value="">Tất cả album</option>
      {value&&!choices.some(item=>item.id===value)&&<option value={value}>Album đã chọn (chưa xác minh lại)</option>}
      {choices.map(item=><option key={item.id} value={item.id}>{item.title}</option>)}
    </select>
    {busy&&<p>Đang tải lựa chọn album…</p>}
    {error&&<p role="alert">Không tải được lựa chọn album. Bộ lọc hiện tại vẫn được giữ.</p>}
    <button type="button" disabled={busy} onClick={()=>void load()}>Làm mới album</button>
  </fieldset>;
}
