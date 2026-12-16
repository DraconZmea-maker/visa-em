import {createClient} from '@supabase/supabase-js';
import {Capacitor, CapacitorHttp} from '@capacitor/core';
export const supabase=createClient(import.meta.env.VITE_SUPABASE_URL||'https://hkmxzmgknbchismbeaon.supabase.co',import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY||'sb_publishable_wEZHGUlEMU-flfch7uvlTw__Z3D7hwK',{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
export type Citizen={id:string;auth_uid:string;first_name:string;last_name:string;middle_name:string;birth_date:string;created_at:string;photo_path:string|null;status:string;blocked_until:string|null;block_reason:string|null;issue_ban_until:string|null;issue_ban_reason:string|null;extension_ban_until:string|null;extension_ban_reason:string|null;ban_permanent:boolean;visa_ban_permanent:boolean;extension_ban_permanent:boolean};
export type Visa={id:string;citizen_id:string;number:string;purpose:string;created_at:string;scan_deadline:string;activated_at:string|null;expires_at:string|null;extended:boolean;extension_blocked:boolean;extension_reason:string|null;revoked_at:string|null;revocation_reason:string|null;citizen?:Citizen};
export type Log={id:string;created_at:string;kind:string;citizen_id:string|null;visa_id:string|null;detail:string|null};
export type Notification={id:string;created_at:string;title:string;body:string;read_at:string|null};
export type Snapshot={citizen:Citizen|null;citizens:Citizen[];visas:Visa[];border:{mode:string;changed_at:string}|null;logs:Log[];notifications:Notification[];server_time:string;admin:boolean};
export function accountEmail(id:string){return `${id.trim().toLowerCase()}@citizens.emilux.invalid`}
export function freshId(){return `EM-${crypto.randomUUID().replaceAll('-','').slice(0,12).toUpperCase()}`}
export async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{const {data,error}=await supabase.rpc(name,args);if(error)throw new Error(error.message);return data as T}
export async function snapshot(){return rpc<Snapshot>('em_snapshot')}
export function visaStatus(v:Visa,serverNow:number){if(v.revoked_at)return 'Аннулирована';if(!v.activated_at)return new Date(v.scan_deadline).getTime()<=serverNow?'Просрочена':'Ожидает сканирования';if(!v.expires_at||new Date(v.expires_at).getTime()<=serverNow)return 'Завершена';return v.extended?'Продлена':'Активна'}
export function activeVisa(v:Visa,now:number){const s=visaStatus(v,now);return ['Ожидает сканирования','Активна','Продлена'].includes(s)}
export function timeLeft(date:string|null,now:number){if(!date)return '—';let n=Math.max(0,Math.ceil((new Date(date).getTime()-now)/1000));return `${String(Math.floor(n/3600)).padStart(2,'0')}:${String(Math.floor(n%3600/60)).padStart(2,'0')}:${String(n%60).padStart(2,'0')}`}
export const fmt=(date:string|null)=>date?new Intl.DateTimeFormat('ru-RU',{dateStyle:'short',timeStyle:'short'}).format(new Date(date)):'—';
export function fullName(c:Citizen){return [c.last_name,c.first_name,c.middle_name].filter(Boolean).join(' ')}
export async function photoUrl(path:string|null){if(!path)return null;const {data,error}=await supabase.storage.from('passport-photos').createSignedUrl(path,120);if(error)throw error;return data.signedUrl}
// The existing Edge Function accepts the published site origin. Native requests
// carry the same origin and the user's JWT; the server still checks the JWT and
// admin membership. Web calls continue through Supabase's normal CORS flow.
export async function accountAction(body: Record<string, unknown>) {
  if (!Capacitor.isNativePlatform()) {
    const {data, error} = await supabase.functions.invoke('em-account', {body});
    if (error || !data?.ok) throw error || new Error(data?.error || 'Ошибка операции');
    return data;
  }
  const {data: {session}, error: authError} = await supabase.auth.getSession();
  if (authError || !session) throw authError || new Error('Требуется вход');
  const response = await CapacitorHttp.post({
    url: 'https://hkmxzmgknbchismbeaon.supabase.co/functions/v1/em-account',
    headers: {
      'Content-Type': 'application/json',
      'apikey': import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || 'sb_publishable_wEZHGUlEMU-flfch7uvlTw__Z3D7hwK',
      'Authorization': `Bearer ${session.access_token}`,
      'Origin': 'https://draconzmea-maker.github.io'
    },
    data: body
  });
  if (response.status < 200 || response.status >= 300 || !response.data?.ok)
    throw new Error(response.data?.error || `Ошибка сервера (${response.status})`);
  return response.data;
}
