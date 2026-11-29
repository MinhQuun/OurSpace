"use client";

import { useCallback, useEffect, useRef, useState } from "react";

type Choice={id:string;title:string;is_shared:boolean};
type Command={method:"POST"|"DELETE";body:{commandId:string;albumId:string;mediaId:string}};
export default function AlbumMembership({mediaId,dirtyChanged,denied}:{mediaId:string;dirtyChanged:(dirty:boolean)=>void;denied:()=>void}) {
  const [choices,setChoices]=useState<Choice[]>([]);
  const [cursor,setCursor]=useState<string|null>(null);
  const [album,setAlbum]=useState("");
  const [confirmed,setConfirmed]=useState(false);
  const [loading,setLoading]=useState(true);
  const [busy,setBusy]=useState(false);
  const [pending,setPending]=useState<Command|null>(null);
  const [error,setError]=useState("");
  const [message,setMessage]=useState("");
  const choicesRequest=useRef<AbortController|null>(null);
  const mutation=useRef<AbortController|null>(null);
  const load=useCallback(async(after:string|null=null)=>{
    choicesRequest.current?.abort();
    const request=new AbortController();choicesRequest.current=request;
    setLoading(true);setError("");setConfirmed(false);
    if(!after){setChoices([]);setCursor(null);}
    try {
      const response=await fetch(`/api/media/album?editable=true${after?`&after=${encodeURIComponent(after)}`:""}`,{cache:"no-store",credentials:"same-origin",signal:request.signal});
      if(!response.ok)throw new Error();
      const data=await response.json() as {albums:Choice[];nextCursor:string|null};
      if(!request.signal.aborted){setChoices(old=>after?[...old,...data.albums.filter(item=>!old.some(prior=>prior.id===item.id))]:data.albums);setCursor(data.nextCursor);}
    } catch {if(!request.signal.aborted){setChoices([]);setCursor(null);setError("Không tải được album có quyền chỉnh sửa.");}}
    finally{if(!request.signal.aborted)setLoading(false);}
  },[]);
  useEffect(()=>{
    const timer=window.setTimeout(()=>void load(),0);
    const visibility=()=>{
      if(document.visibilityState==="hidden"){choicesRequest.current?.abort();setChoices([]);setCursor(null);setConfirmed(false);setLoading(true);}
      else void load();
    };
    window.addEventListener("pageshow",visibility);document.addEventListener("visibilitychange",visibility);
    return()=>{window.clearTimeout(timer);choicesRequest.current?.abort();mutation.current?.abort();window.removeEventListener("pageshow",visibility);document.removeEventListener("visibilitychange",visibility);};
  },[load]);
  useEffect(()=>{dirtyChanged(!!pending||busy);return()=>dirtyChanged(false);},[pending,busy,dirtyChanged]);
  async function save(method:"POST"|"DELETE"){
    if(mutation.current)return;
    if(!pending&&(!confirmed||!choices.some(item=>item.id===album)))return;
    const command=pending??{method,body:{commandId:crypto.randomUUID(),albumId:album,mediaId}};
    const request=new AbortController();mutation.current=request;
    setPending(command);setBusy(true);setError("");setMessage("");
    try{
      const response=await fetch("/api/media/album/media",{method:command.method,headers:{"Content-Type":"application/json"},credentials:"same-origin",body:JSON.stringify(command.body),signal:request.signal});
      if(request.signal.aborted)return;
      if(response.status===401){denied();return;}
      if([400,403,404].includes(response.status)){setPending(null);setChoices([]);setCursor(null);setConfirmed(false);setError("Không thể cập nhật album. Hãy làm mới quyền và lựa chọn lại.");return;}
      if(!response.ok)throw new Error();
      setPending(null);setConfirmed(false);setMessage(command.method==="POST"?"Đã thêm ảnh vào album; quyền của ảnh được giữ nguyên.":"Đã gỡ ảnh khỏi album; ảnh gốc và các album khác được giữ nguyên.");
    }catch{if(!request.signal.aborted)setError("Chưa xác nhận được kết quả. Thử lại sẽ gửi đúng thao tác cũ.");}
    finally{mutation.current=null;if(!request.signal.aborted)setBusy(false);}
  }
  return <details><summary>Sắp xếp vào album</summary>
    <fieldset disabled={busy}>
      <legend>Album đích</legend>
      <select aria-label="Album đích" value={album} disabled={!!pending||loading} onChange={event=>{setAlbum(event.target.value);setConfirmed(false);setMessage("");}}>
        <option value="">Chọn album có quyền chỉnh sửa</option>
        {album&&!choices.some(item=>item.id===album)&&<option value={album}>Album đã chọn (chưa xác minh lại)</option>}
        {choices.map(item=><option key={item.id} value={item.id}>{item.title} — {item.is_shared?"Chia sẻ":"Riêng tư"}</option>)}
      </select>
      <button type="button" disabled={loading} onClick={()=>void load()}>Làm mới album đích</button>
      {cursor&&<button type="button" disabled={loading} onClick={()=>void load(cursor)}>Tải thêm album đích</button>}
      <p>Thêm vào album không chia sẻ ảnh. Người khác chỉ thấy ảnh nếu đã có quyền riêng trên ảnh. Gỡ khỏi album không xóa ảnh.</p>
      <label><input type="checkbox" checked={confirmed} disabled={!!pending||loading} onChange={event=>setConfirmed(event.target.checked)} />Tôi xác nhận giữ nguyên quyền của ảnh khi thêm hoặc gỡ khỏi album.</label>
      {pending?<button type="button" onClick={()=>void save(pending.method)}>Thử lại thao tác album</button>:<>
        <button type="button" disabled={!confirmed||!choices.some(item=>item.id===album)||loading} onClick={()=>void save("POST")}>Thêm ảnh vào album</button>
        <button type="button" disabled={!confirmed||!choices.some(item=>item.id===album)||loading} onClick={()=>void save("DELETE")}>Gỡ ảnh khỏi album</button>
      </>}
    </fieldset>
    {loading&&<p>Đang tải album đích…</p>}
    {error&&<p role="alert">{error}</p>}
    {message&&<p>{message}</p>}
  </details>;
}
