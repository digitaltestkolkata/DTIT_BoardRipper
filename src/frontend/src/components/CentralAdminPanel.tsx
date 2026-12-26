import { useEffect, useRef, useState, type CSSProperties } from 'react';
import './CentralAdminPanel.css';

type AdminUser = { id: number; username: string; role: string; role_id: number; enabled: boolean; created_at: string };
type AdminRole = { id:number; name:string; description:string; system:boolean; permissions:string[] };
type PermissionCatalog = Record<string,string>;
type ACLRule = { id:number; subject_type:string; subject_id:string; resource_path:string; permission:string; effect:string; inherit:boolean };
type ACLDecision = { allowed:boolean; permission:string; resource_path:string; matched_rules:ACLRule[]; reason:string };
type AuditEvent = { id: number; occurred_at: string; username: string; role: string; source_ip: string; action: string; resource: string; result_code: number };
type AdminSession = { id:number; user_id:number; username:string; role:string; created_at:string; expires_at:string; current:boolean };
type SecuritySummary = { window_hours:number; metrics:{login_failures:number;access_denials:number;privileged_actions:number}; policies:{password_min_length:number;password_max_length:number;session_lifetime_hours:number;login_throttle_threshold:number;login_throttle_window_minutes:number;login_throttle_storage:string;mfa_status:string;mfa_enforced:boolean}; recent_events:Array<{occurred_at:string;username:string;action:string;resource:string;result_code:number}> };
type ServerSummary = { observed_at_utc:string; central_service:{status:string;configured:boolean;basis:string}; database:{status:string;basis:string}; license_entitlement:{status:string;plan:string;expires_at:number|null;features:string[];verified_at:string|null}; external_service_probes:{license_api:string;tls_identity:string;network_binding:string}; telemetry:{active_sessions:number;recent_authenticated_activity:number;recent_auth_failures:number;window_minutes:number;recent_events:Array<{occurred_at:string;action:string;result_code:number}>} };
type NetworkHealth = { generated_at:string; overall_status:string; uptime_seconds:number; build_version:string; runtime:{go_version:string;goroutines:number;heap_alloc_bytes:number;heap_sys_bytes:number;gc_count:number}; services:Record<string,{status:string;detail?:string}>; scanner:{state:string;last_scan?:{running?:boolean;total?:number;scanned?:number;errors?:number;completed_at?:string}}; clients:{active_sessions:number;recent_authenticated_activity:number;recent_auth_failures:number;window_minutes:number;recent_events:Array<{occurred_at:string;action:string;result_code:number}>} };

const panel: CSSProperties = {
  position: 'fixed', zIndex: 21000, inset: 0, padding: 22, display: 'grid', placeItems: 'center',
  background: '#020617bb', color: 'var(--text, #f8fafc)',
};
const card: CSSProperties = {
  width: 'min(100%, 1050px)', maxHeight: '90vh', overflow: 'auto', padding: 22,
  borderRadius: 14, border: '1px solid var(--border, #475569)', background: 'var(--panel, #111827)',
  boxShadow: '0 24px 90px #0009', display: 'grid', gap: 16,
};
const table: CSSProperties = { width: '100%', borderCollapse: 'collapse', fontSize: 12 };
const cell: CSSProperties = { padding: '8px 9px', borderBottom: '1px solid var(--border, #334155)', textAlign: 'left', verticalAlign: 'top' };

export function CentralAdminPanel({ role }: { role: string }) {
  const [open,setOpen]=useState(false);
  const dialogRef=useRef<HTMLElement|null>(null);
  useEffect(()=>{
    if(!open) return;
    const previous=document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const dialog=dialogRef.current;
    const getFocusable=()=>dialog ? Array.from(dialog.querySelectorAll<HTMLElement>('a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])')).filter(el=>el.offsetParent!==null) : [];
    getFocusable()[0]?.focus();
    const onKeyDown=(event:KeyboardEvent)=>{
      if(event.key==='Escape'){ event.preventDefault(); setOpen(false); return; }
      if(event.key!=='Tab') return;
      const items=getFocusable();
      if(items.length===0){ event.preventDefault(); return; }
      const first=items[0],last=items[items.length-1];
      if(event.shiftKey && document.activeElement===first){ event.preventDefault(); last.focus(); }
      else if(!event.shiftKey && document.activeElement===last){ event.preventDefault(); first.focus(); }
    };
    document.addEventListener('keydown',onKeyDown);
    return ()=>{ document.removeEventListener('keydown',onKeyDown); previous?.focus(); };
  },[open]);
  const [activeSection,setActiveSection]=useState('accounts');
  const adminSections=[{id:'accounts',label:'Users'},{id:'roles',label:'Roles & permissions'},{id:'acl',label:'Vault access'},{id:'folders',label:'Folders'},{id:'sessions',label:'Active sessions'},{id:'security',label:'Security center'},{id:'server',label:'Server management'},{id:'backup',label:'Backup & recovery'},{id:'audit',label:'Audit center'}];
  const [users,setUsers]=useState<AdminUser[]>([]);
  const [userSearch,setUserSearch]=useState('');
  const [userRoleFilter,setUserRoleFilter]=useState('all');
  const [userStatusFilter,setUserStatusFilter]=useState('all');
  const [events,setEvents]=useState<AuditEvent[]>([]);
  const [sessions,setSessions]=useState<AdminSession[]>([]);
  const [sessionTotal,setSessionTotal]=useState(0);
  const [sessionOffset,setSessionOffset]=useState(0);
  const [sessionHasMore,setSessionHasMore]=useState(false);
  const sessionLimit=100;
  const [securitySummary,setSecuritySummary]=useState<SecuritySummary|null>(null);
  const [serverSummary,setServerSummary]=useState<ServerSummary|null>(null);
  const [networkHealth,setNetworkHealth]=useState<NetworkHealth|null>(null);
  const [auditUsername,setAuditUsername]=useState("");
  const [auditAction,setAuditAction]=useState("");
  const [auditResult,setAuditResult]=useState("");
  const [auditSince,setAuditSince]=useState('');
  const [auditUntil,setAuditUntil]=useState('');
  const [auditTotal,setAuditTotal]=useState(0);
  const [auditOffset,setAuditOffset]=useState(0);
  const auditLimit=50;
  const [aclRules,setAclRules]=useState<ACLRule[]>([]);
  const [aclSubjectType,setAclSubjectType]=useState("role");
  const [aclSubjectID,setAclSubjectID]=useState("user");
  const [aclPath,setAclPath]=useState("*");
  const [aclPermission,setAclPermission]=useState("read");
  const [aclEffect,setAclEffect]=useState("allow");
  const [aclInherit,setAclInherit]=useState(true);
  const [aclPreviewUserID,setAclPreviewUserID]=useState('');
  const [aclPreviewPath,setAclPreviewPath]=useState('Apple/MacBook/board.brd');
  const [aclPreviewPermission,setAclPreviewPermission]=useState('read');
  const [aclDecision,setAclDecision]=useState<ACLDecision|null>(null);
  const [roles,setRoles]=useState<AdminRole[]>([]);
  const [permissionCatalog,setPermissionCatalog]=useState<PermissionCatalog>({});
  const [permissionSearch,setPermissionSearch]=useState('');
  const [compareRoleID,setCompareRoleID]=useState('');
  const [roleName,setRoleName]=useState('');
  const [roleDescription,setRoleDescription]=useState('');
  const [rolePermissions,setRolePermissions]=useState<string[]>([]);
  const [editingRoleId,setEditingRoleId]=useState<number|null>(null);
  const [passwords,setPasswords]=useState<Record<number,string>>({});
  const [newUsername,setNewUsername]=useState('');
  const [newPassword,setNewPassword]=useState('');
  const [createFolder,setCreateFolder]=useState('');
  const [moveFrom,setMoveFrom]=useState('');
  const [moveTo,setMoveTo]=useState('');
  const [deleteFolder,setDeleteFolder]=useState('');
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState('');

  async function load() {
    setBusy(true); setError('');
    try {
      const [ur,ar,rr,cr,sr,sec,sv,nh]=await Promise.all([
        fetch('/api/central/users',{cache:'no-store'}),
        fetch('/api/central/audit?limit=50&offset=0',{cache:'no-store'}),
        fetch('/api/central/roles',{cache:'no-store'}),
        fetch('/api/central/vault-acl',{cache:'no-store'}),
        fetch('/api/central/sessions?limit=100&offset=0',{cache:'no-store'}),
        fetch('/api/central/security',{cache:'no-store'}).catch(()=>null),
        fetch('/api/central/server/summary',{cache:'no-store'}).catch(()=>null),
        fetch('/api/admin/network/health',{cache:'no-store'}).catch(()=>null),
      ]);
      if (!ur.ok || !ar.ok || !rr.ok || !cr.ok || !sr.ok) throw new Error('Unable to load core Central LAN administration data.');
      const u=await ur.json() as {users:AdminUser[]};
      const a=await ar.json() as {events:AuditEvent[];total?:number};
      const r=await rr.json() as {roles:AdminRole[];available_permissions:PermissionCatalog};
      const acl=await cr.json() as {rules:ACLRule[]};
      const sessionData=await sr.json() as {sessions:AdminSession[];total:number;offset:number;has_more:boolean};
      setUsers(u.users); setEvents(a.events); setAuditTotal(a.total ?? a.events.length); setAuditOffset(0); setRoles(r.roles); setPermissionCatalog(r.available_permissions); setAclRules(acl.rules); setSessions(sessionData.sessions); setSessionTotal(sessionData.total); setSessionOffset(sessionData.offset); setSessionHasMore(sessionData.has_more);
      const unavailable:string[]=[];
      if(sec?.ok) setSecuritySummary(await sec.json() as SecuritySummary); else { setSecuritySummary(null); unavailable.push('Security Center'); }
      if(sv?.ok) setServerSummary(await sv.json() as ServerSummary); else { setServerSummary(null); unavailable.push('Server Management'); }
      if(nh?.ok) setNetworkHealth(await nh.json() as NetworkHealth); else { setNetworkHealth(null); unavailable.push('Network Health'); }
      if(unavailable.length) setError('Partial dashboard data unavailable: '+unavailable.join(', ')+'. Core administration remains available.');
    } catch(e) { setError(e instanceof Error ? e.message : 'Administration request failed.'); }
    finally { setBusy(false); }
  }

  useEffect(()=>{ if(open) void load(); },[open]);

  async function filterAudit(nextOffset=auditOffset) {
    setBusy(true); setError('');
    try {
      const params=new URLSearchParams({limit:String(auditLimit),offset:String(nextOffset)});
      if(auditUsername.trim()) params.set('username',auditUsername.trim());
      if(auditAction.trim()) params.set('action',auditAction.trim());
      if(auditResult) params.set('result',auditResult);
      if(auditSince) params.set('since',auditSince);
      if(auditUntil) params.set('until',auditUntil);
      const response=await fetch('/api/central/audit?'+params.toString(),{cache:'no-store'});
      if(!response.ok) throw new Error(await response.text() || 'Unable to filter audit activity.');
      const data=await response.json() as {events:AuditEvent[];total:number;offset:number};
      setEvents(data.events); setAuditTotal(data.total); setAuditOffset(data.offset);
    } catch(e) { setError(e instanceof Error ? e.message : 'Audit filter failed.'); }
    finally { setBusy(false); }
  }

  async function exportAudit() {
    setBusy(true); setError('');
    try {
      const params=new URLSearchParams({format:'csv'});
      if(auditUsername.trim()) params.set('username',auditUsername.trim());
      if(auditAction.trim()) params.set('action',auditAction.trim());
      if(auditResult) params.set('result',auditResult);
      if(auditSince) params.set('since',auditSince);
      if(auditUntil) params.set('until',auditUntil);
      const response=await fetch('/api/central/audit?'+params.toString(),{cache:'no-store'});
      if(!response.ok) throw new Error(await response.text() || 'Audit export failed.');
      const blob=await response.blob();
      const url=URL.createObjectURL(blob);
      const link=document.createElement('a');
      link.href=url; link.download='dtit-audit-export.csv'; link.click();
      URL.revokeObjectURL(url);
    } catch(e) { setError(e instanceof Error ? e.message : 'Audit export failed.'); }
    finally { setBusy(false); }
  }

  async function filterSessions(nextOffset:number) {
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/sessions?'+new URLSearchParams({limit:String(sessionLimit),offset:String(nextOffset)}).toString(),{cache:'no-store'});
      if(!response.ok) throw new Error(await response.text() || 'Unable to load active sessions.');
      const data=await response.json() as {sessions:AdminSession[];total:number;offset:number;has_more:boolean};
      setSessions(data.sessions); setSessionTotal(data.total); setSessionOffset(data.offset); setSessionHasMore(data.has_more);
    } catch(e) { setError(e instanceof Error ? e.message : 'Session inventory failed.'); }
    finally { setBusy(false); }
  }

  async function revokeSession(session:AdminSession) {
    if(session.current) { setError('The current Super Admin session cannot be revoked from this row.'); return; }
    if(!window.confirm('Revoke this active session for '+session.username+'?')) return;
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/sessions/'+session.id,{method:'DELETE'});
      if(!response.ok) throw new Error(await response.text() || 'Session revocation failed.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Session revocation failed.'); setBusy(false); }
  }

  async function revokeUserSessions(userID:number,username:string) {
    if(!window.confirm('Revoke every active session for '+username+'? If this is your own account, you will need to sign in again.')) return;
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/users/'+userID+'/sessions/revoke-all',{method:'POST'});
      if(!response.ok) throw new Error(await response.text() || 'Revoke-all failed.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Revoke-all failed.'); setBusy(false); }
  }

  async function createUser() {
    if(newUsername.trim().length<3 || (newPassword.length<12 || newPassword.length>256)) { setError('Enter a username (at least 3 characters) and password (12 to 256 characters).'); return; }
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/users',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:newUsername.trim(),password:newPassword})});
      if(!response.ok) throw new Error(await response.text() || 'User creation failed.');
      setNewUsername(''); setNewPassword(''); await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'User creation failed.'); setBusy(false); }
  }

  async function createRole() {
    if(roleName.trim().length<2) { setError('Role name must contain at least 2 characters.'); return; }
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/roles',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({name:roleName.trim(),description:roleDescription.trim(),permissions:rolePermissions})});
      if(!response.ok) throw new Error(await response.text() || 'Role creation failed.');
      setRoleName(''); setRoleDescription(''); setRolePermissions([]); await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Role creation failed.'); setBusy(false); }
  }

  function beginEditRole(role:AdminRole) {
    if (role.name==='super_admin') return;
    setEditingRoleId(role.id);
    setRoleName(role.name);
    setRoleDescription(role.description);
    setRolePermissions(role.permissions);
  }

  async function saveRolePermissions() {
    if (editingRoleId===null) return;
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/roles/'+editingRoleId+'/permissions',{method:'PUT',headers:{'Content-Type':'application/json'},body:JSON.stringify({permissions:rolePermissions})});
      if(!response.ok) throw new Error(await response.text() || 'Role permission update failed.');
      setEditingRoleId(null); setRoleName(''); setRoleDescription(''); setRolePermissions([]);
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Role permission update failed.'); setBusy(false); }
  }

  async function assignRole(user:AdminUser,roleID:number) {
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/users/'+user.id+'/role',{method:'PUT',headers:{'Content-Type':'application/json'},body:JSON.stringify({role_id:roleID})});
      if(!response.ok) throw new Error(await response.text() || 'Role assignment failed.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Role assignment failed.'); setBusy(false); }
  }

  async function setEnabled(user:AdminUser) {
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/users/'+user.id,{method:'PATCH',headers:{'Content-Type':'application/json'},body:JSON.stringify({enabled:!user.enabled})});
      if(!response.ok) throw new Error(await response.text() || 'User update failed.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'User update failed.'); setBusy(false); }
  }

  async function saveACLRule() {
    if(!aclPath.trim() || !aclSubjectID.trim()) { setError('Enter a subject and Vault-relative path.'); return; }
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/vault-acl',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({subject_type:aclSubjectType,subject_id:aclSubjectID.trim(),resource_path:aclPath.trim(),permission:aclPermission,effect:aclEffect,inherit:aclInherit})});
      if(!response.ok) throw new Error(await response.text() || 'ACL rule could not be saved.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'ACL rule could not be saved.'); setBusy(false); }
  }

  async function previewACLAccess() {
    if(!aclPreviewUserID || !aclPreviewPath.trim()) { setError('Select a user and enter a Vault-relative path.'); return; }
    setBusy(true); setError(''); setAclDecision(null);
    try {
      const params=new URLSearchParams({user_id:aclPreviewUserID,path:aclPreviewPath.trim(),permission:aclPreviewPermission});
      const response=await fetch('/api/central/vault-acl/effective?'+params.toString(),{cache:'no-store'});
      if(!response.ok) throw new Error(await response.text() || 'Effective access preview failed.');
      setAclDecision(await response.json() as ACLDecision);
    } catch(e) { setError(e instanceof Error ? e.message : 'Effective access preview failed.'); }
    finally { setBusy(false); }
  }

  async function deleteACLRule(id:number) {
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/vault-acl/'+id,{method:'DELETE'});
      if(!response.ok) throw new Error(await response.text() || 'ACL rule could not be deleted.');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'ACL rule could not be deleted.'); setBusy(false); }
  }

  async function folderAction(method:string,payload:Record<string,string>) {
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/vault/folders',{method,headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
      if(!response.ok) throw new Error(await response.text() || 'Vault folder operation failed.');
      setCreateFolder(''); setMoveFrom(''); setMoveTo(''); setDeleteFolder('');
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Vault folder operation failed.'); setBusy(false); }
  }

  async function resetPassword(user:AdminUser) {
    const password=passwords[user.id] || '';
    if(password.length<12 || password.length>256) { setError('Passwords must contain 12 to 256 characters.'); return; }
    setBusy(true); setError('');
    try {
      const response=await fetch('/api/central/users/'+user.id,{method:'PATCH',headers:{'Content-Type':'application/json'},body:JSON.stringify({password})});
      if(!response.ok) throw new Error(await response.text() || 'Password reset failed.');
      setPasswords(old=>({...old,[user.id]:''}));
      await load();
    } catch(e) { setError(e instanceof Error ? e.message : 'Password reset failed.'); setBusy(false); }
  }

  const aclConflictKeys=new Set(aclRules.filter(a=>aclRules.some(b=>a.id!==b.id && a.subject_type===b.subject_type && a.subject_id.toLowerCase()===b.subject_id.toLowerCase() && a.resource_path===b.resource_path && a.permission===b.permission && a.effect!==b.effect)).map(r=>r.id));
  const wildcardACLCount=aclRules.filter(r=>r.resource_path==='*').length;
  const filteredPermissions=Object.entries(permissionCatalog).filter(([key,description])=>{const q=permissionSearch.trim().toLowerCase();return !q || key.toLowerCase().includes(q) || description.toLowerCase().includes(q);});
  const selectedCompareRole=roles.find(r=>String(r.id)===compareRoleID);
  const filteredUsers=users.filter(user=>{
    const q=userSearch.trim().toLowerCase();
    const matchesSearch=!q || user.username.toLowerCase().includes(q) || String(user.id).includes(q);
    const matchesRole=userRoleFilter==='all' || String(user.role_id)===userRoleFilter;
    const matchesStatus=userStatusFilter==='all' || (userStatusFilter==='enabled'?user.enabled:!user.enabled);
    return matchesSearch && matchesRole && matchesStatus;
  });

  if(role!=='super_admin') return null;
  return <>
    <button type="button" aria-haspopup="dialog" aria-expanded={open} onClick={()=>setOpen(true)} style={{border:'1px solid #64748b',borderRadius:6,padding:'5px 8px',cursor:'pointer',background:'#1e293b',color:'white'}}>Administration</button>
    {open && <div style={panel} role="presentation" onMouseDown={e=>{if(e.target===e.currentTarget)setOpen(false);}}>
      <section ref={dialogRef} className="dtit-admin-dialog" style={card} role="dialog" aria-modal="true" aria-labelledby="central-admin-title">
        <header style={{display:'flex',justifyContent:'space-between',alignItems:'center',gap:12}}>
          <div><div className="dtit-admin-eyebrow">SUPER ADMIN CONTROL CENTER</div><h2 id="central-admin-title" className="dtit-admin-title">Central administration</h2><div className="dtit-admin-subtitle">Identity · Access · Vault · Security · Audit</div></div>
          <div style={{display:'flex',gap:8}}><button disabled={busy} onClick={()=>void load()}>Refresh</button><button onClick={()=>setOpen(false)}>Close</button></div>
        </header>
        <nav className="dtit-admin-nav" aria-label="Administration sections">{adminSections.map(item=><button key={item.id} type="button" aria-current={activeSection===item.id?'page':undefined} className={activeSection===item.id?'is-active':''} onClick={()=>{setActiveSection(item.id);document.getElementById('dtit-admin-'+item.id)?.scrollIntoView({behavior:window.matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth',block:'start'});}}>{item.label}</button>)}</nav>
        <p className="dtit-admin-intro" style={{margin:0,fontSize:12,color:'var(--text-secondary, #9ca3af)'}}>Dynamic user accounts. The initial setup creates the owner account structure; additional Users can be added here. Disabling an account or resetting its password revokes all active sessions for that account.</p>
        {error && <div role="alert" aria-live="assertive" style={{padding:10,borderRadius:7,background:'#7f1d1d33',color:'#fca5a5',fontSize:12}}>{error}</div>}
        <section id="dtit-admin-accounts" className="dtit-admin-section" style={{display:'grid',gap:8}}>
          <div className="dtit-admin-section-heading"><div><h3 style={{margin:0,fontSize:14}}>User accounts</h3><span>{filteredUsers.length} of {users.length} accounts shown</span></div><span className="dtit-admin-count">{users.filter(u=>u.enabled).length} enabled</span></div>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input aria-label="New username" value={newUsername} onChange={e=>setNewUsername(e.target.value)} placeholder="New username" autoComplete="off" style={{flex:'1 1 160px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <input aria-label="New user password" type="password" value={newPassword} onChange={e=>setNewPassword(e.target.value)} placeholder="Password (12+ characters)" autoComplete="new-password" style={{flex:'1 1 240px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <button disabled={busy || !newUsername.trim() || (newPassword.length<12 || newPassword.length>256)} onClick={()=>void createUser()}>Create user</button>
          </div>
          <div className="dtit-admin-user-filters" aria-label="Filter user accounts">
            <input aria-label="Search users" value={userSearch} onChange={e=>setUserSearch(e.target.value)} placeholder="Search username or user ID…" />
            <select aria-label="Filter by role" value={userRoleFilter} onChange={e=>setUserRoleFilter(e.target.value)}>
              <option value="all">All roles</option>{roles.map(r=><option key={r.id} value={String(r.id)}>{r.name}</option>)}
            </select>
            <select aria-label="Filter by account status" value={userStatusFilter} onChange={e=>setUserStatusFilter(e.target.value)}>
              <option value="all">All statuses</option><option value="enabled">Enabled</option><option value="disabled">Disabled</option>
            </select>
            <button type="button" disabled={!userSearch && userRoleFilter==='all' && userStatusFilter==='all'} onClick={()=>{setUserSearch('');setUserRoleFilter('all');setUserStatusFilter('all');}}>Clear filters</button>
          </div>
          <div style={{overflowX:'auto'}}>
            <table style={table}><thead><tr>{['Username','Role','Status','Reset password','Actions'].map(x=><th key={x} style={cell}>{x}</th>)}</tr></thead>
              <tbody>{filteredUsers.map(u=><tr key={u.id}>
                <td style={cell}>{u.username}</td><td style={cell}>{u.role}</td><td style={cell}>{u.enabled?'Enabled':'Disabled'}</td>
                <td style={cell}><div style={{display:'flex',gap:5,minWidth:220}}>
                  <input aria-label={`Reset password for ${u.username}`} type="password" value={passwords[u.id]||''} onChange={e=>setPasswords(old=>({...old,[u.id]:e.target.value}))} placeholder="12+ characters" style={{minWidth:0,width:'100%',padding:6,borderRadius:5,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
                  <button disabled={busy} onClick={()=>void resetPassword(u)}>Reset</button>
                </div></td>
                <td style={cell}>{u.role==='user' ? <button disabled={busy} onClick={()=>void setEnabled(u)}>{u.enabled?'Disable':'Enable'}</button> : 'Protected'}</td>
              </tr>)}{filteredUsers.length===0 && <tr><td style={cell} colSpan={5}>No accounts match these filters.</td></tr>}</tbody>
            </table>
          </div>
        </section>
        <section id="dtit-admin-roles" className="dtit-admin-section" style={{display:'grid',gap:10}}>
          <h3 style={{margin:0,fontSize:14}}>Custom roles & permissions</h3>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input aria-label="Role name" value={roleName} disabled={editingRoleId!==null} onChange={e=>setRoleName(e.target.value)} placeholder="Role name (e.g. boardviewer)" style={{flex:'1 1 180px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <input aria-label="Role description" value={roleDescription} disabled={editingRoleId!==null} onChange={e=>setRoleDescription(e.target.value)} placeholder="Description (optional)" style={{flex:'2 1 240px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            {editingRoleId!==null
              ? <><button disabled={busy} onClick={()=>void saveRolePermissions()}>Save permission changes</button><button disabled={busy} onClick={()=>{setEditingRoleId(null);setRoleName('');setRoleDescription('');setRolePermissions([]);}}>Cancel</button></>
              : <button disabled={busy || roleName.trim().length<2} onClick={()=>void createRole()}>Create role</button>}
          </div>
          <div className="dtit-admin-permission-tools">
            <input aria-label="Search permissions" value={permissionSearch} onChange={e=>setPermissionSearch(e.target.value)} placeholder="Search permissions by name or description…" />
            <span>{rolePermissions.length} selected · {filteredPermissions.length} shown</span>
          </div>
          <div className="dtit-admin-permission-grid">
            {filteredPermissions.map(([key,description])=><label key={key} className="dtit-admin-permission">
              <input type="checkbox" checked={rolePermissions.includes(key)} onChange={e=>setRolePermissions(old=>e.target.checked?[...old,key]:old.filter(x=>x!==key))} />
              <span><strong>{key}</strong><small>{description}</small></span>
            </label>)}
            {filteredPermissions.length===0 && <p className="dtit-admin-muted">No permissions match this search.</p>}
          </div>
          <div className="dtit-admin-compare">
            <div><strong>Compare role permissions</strong><small>Read-only comparison; no role assignments are changed.</small></div>
            <select aria-label="Select role to compare" value={compareRoleID} onChange={e=>setCompareRoleID(e.target.value)}>
              <option value="">Choose a role…</option>{roles.map(r=><option key={r.id} value={String(r.id)}>{r.name}</option>)}
            </select>
          </div>
          {selectedCompareRole && <div className="dtit-admin-compare-result">
            <strong>{selectedCompareRole.name}: {selectedCompareRole.permissions.length} permissions</strong>
            <div className="dtit-admin-compare-list">{Object.keys(permissionCatalog).map(key=><span key={key} className={selectedCompareRole.permissions.includes(key)?'granted':'not-granted'}>{selectedCompareRole.permissions.includes(key)?'✓':'—'} {key}</span>)}</div>
          </div>}
          <div style={{fontSize:12,color:'#9ca3af'}}>Create a role or edit permissions on an existing role. The Super Admin role is protected; the default User role can be customized.</div>
          <div style={{overflowX:'auto'}}>
            <table style={table}><thead><tr>{['Role','Description','Permissions','Assigned users','Actions'].map(x=><th key={x} style={cell}>{x}</th>)}</tr></thead>
              <tbody>{roles.map(r=><tr key={r.id}><td style={cell}>{r.name}{r.system?' (system)':''}</td><td style={cell}>{r.description}</td><td style={cell}>{r.permissions.join(', ')||'No permissions'}</td><td style={cell}>{users.filter(u=>u.role_id===r.id).length}</td><td style={cell}><button disabled={busy || r.name==='super_admin'} onClick={()=>beginEditRole(r)}>{r.name==='super_admin'?'Protected':'Edit permissions'}</button></td></tr>)}</tbody>
            </table>
          </div>
          <div style={{display:'grid',gap:6}}>
            <strong style={{fontSize:12}}>Assign role to user</strong>
            {users.filter(u=>u.role!=='super_admin').map(u=><div key={u.id} style={{display:'flex',alignItems:'center',gap:8,flexWrap:'wrap'}}>
              <span style={{fontSize:12,minWidth:120}}>{u.username}</span>
              <select aria-label={'Role for '+u.username} value={u.role_id} disabled={busy} onChange={e=>void assignRole(u,Number(e.target.value))} style={{padding:7,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}}>
                {roles.filter(r=>r.name!=='super_admin').map(r=><option key={r.id} value={r.id}>{r.name}</option>)}
              </select>
            </div>)}
          </div>
        </section>
        <section id="dtit-admin-acl" className="dtit-admin-section" style={{display:'grid',gap:10}}>
          <h3 style={{margin:0,fontSize:14}}>Vault file & folder permissions</h3>
          <p style={{margin:0,fontSize:12,color:'#9ca3af'}}>Paths are relative to the server Vault root. Use * for the entire Vault. Deny rules override Allow rules. Inheritance applies to child folders and files.</p>
          <div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(150px,1fr))',gap:7}}>
            <select value={aclSubjectType} onChange={e=>{setAclSubjectType(e.target.value);setAclSubjectID(e.target.value==='role'?'user':String(users.find(u=>u.role!=='super_admin')?.id||''));}} style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}}>
              <option value="role">Role</option><option value="user">User</option>
            </select>
            {aclSubjectType==='role' ? <select value={aclSubjectID} onChange={e=>setAclSubjectID(e.target.value)} style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}}>{roles.filter(r=>r.name!=='super_admin').map(r=><option key={r.id} value={r.name}>{r.name}</option>)}</select> :
              <select value={aclSubjectID} onChange={e=>setAclSubjectID(e.target.value)} style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}}>{users.filter(u=>u.role!=='super_admin').map(u=><option key={u.id} value={String(u.id)}>{u.username} (ID {u.id})</option>)}</select>}
            <input value={aclPath} onChange={e=>setAclPath(e.target.value)} placeholder="Vault path, e.g. Apple/MacBook" style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}} />
            <select value={aclPermission} onChange={e=>setAclPermission(e.target.value)} style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}}>{['read','upload','download','modify','delete','manage'].map(x=><option key={x}>{x}</option>)}</select>
            <select value={aclEffect} onChange={e=>setAclEffect(e.target.value)} style={{padding:8,background:'#0f172a',color:'white',border:'1px solid #475569',borderRadius:6}}><option value="allow">Allow</option><option value="deny">Deny</option></select>
            <label style={{display:'flex',alignItems:'center',gap:7,fontSize:12}}><input type="checkbox" checked={aclInherit} onChange={e=>setAclInherit(e.target.checked)}/> Apply to child folders</label>
            <button disabled={busy || !aclSubjectID || !aclPath.trim()} onClick={()=>void saveACLRule()}>Save ACL rule</button>
          </div>
          <div className="dtit-admin-acl-notices">
            {aclConflictKeys.size>0 && <p className="conflict">Potential same-scope Allow/Deny conflicts: {aclConflictKeys.size} rules. Server evaluation still applies explicit-Deny precedence.</p>}
            {wildcardACLCount>0 && <p className="wildcard">Broad wildcard rules detected: {wildcardACLCount}. These apply across the Vault and should be reviewed carefully.</p>}
          </div>
          <div className="dtit-admin-acl-preview">
            <strong>Effective access preview (server evaluated)</strong>
            <div className="dtit-admin-acl-preview-controls">
              <select aria-label="Preview user" value={aclPreviewUserID} onChange={e=>{setAclPreviewUserID(e.target.value);setAclDecision(null);}}>
                <option value="">Select user…</option>{users.filter(u=>u.role!=='super_admin').map(u=><option key={u.id} value={String(u.id)}>{u.username} (ID {u.id})</option>)}
              </select>
              <input aria-label="Preview Vault path" value={aclPreviewPath} onChange={e=>{setAclPreviewPath(e.target.value);setAclDecision(null);}} placeholder="Vault-relative file or folder path" />
              <select aria-label="Preview permission" value={aclPreviewPermission} onChange={e=>{setAclPreviewPermission(e.target.value);setAclDecision(null);}}>{['read','upload','download','modify','delete','manage'].map(x=><option key={x}>{x}</option>)}</select>
              <button disabled={busy || !aclPreviewUserID || !aclPreviewPath.trim()} onClick={()=>void previewACLAccess()}>Evaluate access</button>
            </div>
            {aclDecision && <div className="dtit-admin-acl-decision">
              <strong className={aclDecision.allowed?'allowed':'denied'}>{aclDecision.allowed?'ALLOWED':'DENIED'} · {aclDecision.permission}</strong>
              <span>{aclDecision.resource_path} · Reason: {aclDecision.reason.replaceAll('_',' ')}</span>
              <small>Matched rules: {aclDecision.matched_rules.length}</small>
              {aclDecision.matched_rules.map(rule=><div key={rule.id}>{rule.subject_type}:{rule.subject_id} · {rule.resource_path} · {rule.effect} · {rule.inherit?'inherited':'exact only'}</div>)}
            </div>}
          </div>
          <div style={{overflowX:'auto'}}>
            <table style={table}><thead><tr>{['Subject','Vault path','Permission','Effect','Inheritance','Review','Action'].map(x=><th key={x} style={cell}>{x}</th>)}</tr></thead>
              <tbody>{aclRules.map(rule=><tr key={rule.id}><td style={cell}>{rule.subject_type}: {rule.subject_id}</td><td style={cell}>{rule.resource_path}</td><td style={cell}>{rule.permission}</td><td style={cell}>{rule.effect}</td><td style={cell}>{rule.inherit?'Yes':'No'}</td><td style={cell}>{aclConflictKeys.has(rule.id)?'Conflict candidate':rule.resource_path==='*'?'Wildcard':'—'}</td><td style={cell}><button disabled={busy} onClick={()=>void deleteACLRule(rule.id)}>Delete</button></td></tr>)}</tbody>
            </table>
          </div>
        </section>
        <section id="dtit-admin-folders" className="dtit-admin-section" style={{display:'grid',gap:9}}>
          <h3 style={{margin:0,fontSize:14}}>Vault folder management</h3>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input value={createFolder} onChange={e=>setCreateFolder(e.target.value)} placeholder="New folder path, e.g. Apple/MacBook" style={{flex:'1 1 260px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <button disabled={busy || !createFolder.trim()} onClick={()=>void folderAction('POST',{path:createFolder.trim()})}>Create folder</button>
          </div>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input value={moveFrom} onChange={e=>setMoveFrom(e.target.value)} placeholder="Existing folder path" style={{flex:'1 1 200px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <input value={moveTo} onChange={e=>setMoveTo(e.target.value)} placeholder="New folder path" style={{flex:'1 1 200px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <button disabled={busy || !moveFrom.trim() || !moveTo.trim()} onClick={()=>void folderAction('PATCH',{path:moveFrom.trim(),new_path:moveTo.trim()})}>Rename / Move</button>
          </div>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input value={deleteFolder} onChange={e=>setDeleteFolder(e.target.value)} placeholder="Empty folder path to delete" style={{flex:'1 1 260px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <button disabled={busy || !deleteFolder.trim()} onClick={()=>void folderAction('DELETE',{path:deleteFolder.trim()})}>Delete empty folder</button>
          </div>
          <small style={{color:'var(--text-secondary, #9ca3af)'}}>All paths are relative to the server Vault root. Folder deletion is allowed only when the folder is empty. Every operation is audited.</small>
        </section>
        <section id="dtit-admin-sessions" className="dtit-admin-section" style={{display:'grid',gap:8}}>
          <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:8,flexWrap:'wrap'}}>
            <h3 style={{margin:0,fontSize:14}}>Active sessions ({sessionTotal})</h3>
            <button disabled={busy} onClick={()=>void filterSessions(sessionOffset)}>Refresh sessions</button>
          </div>
          <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:8,fontSize:11,color:'#9ca3af'}}>
            <span>Showing {sessionTotal===0?0:sessionOffset+1}–{Math.min(sessionOffset+sessions.length,sessionTotal)} of {sessionTotal}</span>
            <div style={{display:'flex',gap:6}}><button disabled={busy || sessionOffset===0} onClick={()=>void filterSessions(Math.max(0,sessionOffset-sessionLimit))}>Previous</button><button disabled={busy || !sessionHasMore} onClick={()=>void filterSessions(sessionOffset+sessionLimit)}>Next</button></div>
          </div>
          <small style={{color:'var(--text-secondary, #9ca3af)'}}>Only active, unexpired sessions for enabled accounts are listed. Session tokens and token hashes are never displayed. Client IP is unavailable because the existing session schema does not store it.</small>
          <div style={{overflow:'auto',maxHeight:330,border:'1px solid var(--border, #334155)',borderRadius:8}}>
            <table style={table}><thead><tr>{['Account','Role','Created (UTC)','Expires (UTC)','Session','Actions'].map(x=><th key={x} style={{...cell,position:'sticky',top:0,background:'var(--panel, #111827)'}}>{x}</th>)}</tr></thead>
              <tbody>{sessions.map(s=><tr key={s.id}>
                <td style={cell}>{s.username} (#{s.user_id})</td><td style={cell}>{s.role}</td><td style={cell}>{s.created_at}</td><td style={cell}>{s.expires_at}</td>
                <td style={cell}>{s.current?'Current session':'Other session'}</td>
                <td style={{...cell,whiteSpace:'nowrap'}}>
                  <button disabled={busy || s.current} onClick={()=>void revokeSession(s)}>Revoke</button>{' '}
                  <button disabled={busy} onClick={()=>void revokeUserSessions(s.user_id,s.username)}>Revoke all for user</button>
                </td>
              </tr>)}</tbody>
            </table>
          </div>
          {sessions.length===0 && <div style={{padding:14,color:'#9ca3af'}}>No active sessions found.</div>}
        </section>
        <section id="dtit-admin-security" className="dtit-admin-section" style={{display:'grid',gap:10}}>
          <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:8,flexWrap:'wrap'}}>
            <h3 style={{margin:0,fontSize:14}}>Security center · last {securitySummary?.window_hours ?? 24} hours</h3>
            <button disabled={busy} onClick={()=>void load()}>Refresh security</button>
          </div>
          {securitySummary && <>
            <div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(150px,1fr))',gap:8}}>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Login failures</small><div style={{fontSize:24,fontWeight:700}}>{securitySummary.metrics.login_failures}</div></div>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Access denials</small><div style={{fontSize:24,fontWeight:700}}>{securitySummary.metrics.access_denials}</div></div>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Privileged actions</small><div style={{fontSize:24,fontWeight:700}}>{securitySummary.metrics.privileged_actions}</div></div>
            </div>
            <div style={{display:'grid',gap:6,padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}>
              <strong>Enforced policy signals</strong>
              <div>Password length: {securitySummary.policies.password_min_length}–{securitySummary.policies.password_max_length} characters</div>
              <div>Session lifetime: {securitySummary.policies.session_lifetime_hours} hours</div>
              <div>Login throttle: {securitySummary.policies.login_throttle_threshold} failures per {securitySummary.policies.login_throttle_window_minutes} minutes per source IP</div>
              <div>Throttle storage: {securitySummary.policies.login_throttle_storage.replaceAll('_',' ')}</div>
              <div>MFA: Not implemented — not enforced</div>
            </div>
            <div style={{overflow:'auto',maxHeight:300,border:'1px solid var(--border, #334155)',borderRadius:8}}>
              <table style={table}><thead><tr>{['UTC time','Account','Event','Resource','Result'].map(x=><th key={x} style={{...cell,position:'sticky',top:0,background:'var(--panel, #111827)'}}>{x}</th>)}</tr></thead>
                <tbody>{securitySummary.recent_events.map((e,i)=><tr key={e.occurred_at+'-'+e.action+'-'+i}><td style={cell}>{e.occurred_at}</td><td style={cell}>{e.username}</td><td style={cell}>{e.action}</td><td style={{...cell,maxWidth:260,overflowWrap:'anywhere'}}>{e.resource}</td><td style={cell}>{e.result_code}</td></tr>)}</tbody>
              </table>
            </div>
            <small style={{color:'var(--text-secondary, #9ca3af)'}}>Security metrics are derived from persisted audit events. Login throttling state is memory-only; durable lockout history is not available. MFA is not represented as enabled.</small>
          </>}
        </section>
        <section id="dtit-admin-server" className="dtit-admin-section" style={{display:'grid',gap:10}}>
          <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:8,flexWrap:'wrap'}}>
            <h3 style={{margin:0,fontSize:14}}>Server management · read-only diagnostics</h3>
            <button disabled={busy} onClick={()=>void load()}>Refresh diagnostics</button>
          </div>
          {serverSummary && <>
            <small style={{color:'var(--text-secondary, #9ca3af)'}}>Observed {serverSummary.observed_at_utc}. Availability below reflects successful local queries, not a remote service probe.</small>
            <div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(170px,1fr))',gap:8}}>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Central service</small><div style={{fontSize:18,fontWeight:700}}>{serverSummary.central_service.status}</div><small>{serverSummary.central_service.configured?'Setup configured':'Setup not configured'}</small></div>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Database</small><div style={{fontSize:18,fontWeight:700}}>{serverSummary.database.status}</div><small>Health query completed</small></div>
              <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>License entitlement</small><div style={{fontSize:18,fontWeight:700}}>{serverSummary.license_entitlement.status}</div><small>{serverSummary.license_entitlement.plan || 'Plan unavailable'}</small></div>
            </div>
            <div style={{display:'grid',gap:6,padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}>
              <strong>Service probes</strong>
              <div>License API: {serverSummary.external_service_probes.license_api}</div>
              <div>TLS identity: {serverSummary.external_service_probes.tls_identity}</div>
              <div>Network binding: {serverSummary.external_service_probes.network_binding}</div>
              <small>Unknown means no authoritative probe is available. Central API status is not used to infer License API or TLS health.</small>
            </div>
            <div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(150px,1fr))',gap:8}}>
              <div style={{padding:10,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Active sessions</small><div style={{fontSize:20,fontWeight:700}}>{serverSummary.telemetry.active_sessions}</div></div>
              <div style={{padding:10,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Authenticated activity · {serverSummary.telemetry.window_minutes} min</small><div style={{fontSize:20,fontWeight:700}}>{serverSummary.telemetry.recent_authenticated_activity}</div></div>
              <div style={{padding:10,border:'1px solid var(--border, #334155)',borderRadius:8}}><small>Authentication failures · {serverSummary.telemetry.window_minutes} min</small><div style={{fontSize:20,fontWeight:700}}>{serverSummary.telemetry.recent_auth_failures}</div></div>
            </div>
            {networkHealth && <>
              <div style={{display:'grid',gap:6,padding:12,border:'1px solid var(--border, #334155)',borderRadius:8}}>
                <strong>Existing Central Network Health Dashboard</strong>
                <div>Overall status: {networkHealth.overall_status} · Uptime: {Math.floor(networkHealth.uptime_seconds/3600)}h {Math.floor((networkHealth.uptime_seconds%3600)/60)}m · Build: {networkHealth.build_version}</div>
                <div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(150px,1fr))',gap:8}}>
                  {Object.entries(networkHealth.services).map(([name,service])=><div key={name} style={{padding:8,border:'1px solid var(--border, #334155)',borderRadius:6}}><strong>{name.replaceAll('_',' ')}</strong><div>{service.status}</div>{service.detail && <small>{service.detail}</small>}</div>)}
                </div>
                <div>Go {networkHealth.runtime.go_version} · Goroutines {networkHealth.runtime.goroutines} · Heap {Math.round(networkHealth.runtime.heap_alloc_bytes/1048576)} MB / {Math.round(networkHealth.runtime.heap_sys_bytes/1048576)} MB</div>
                <div>Scanner: {networkHealth.scanner.state}{networkHealth.scanner.last_scan ? ' · '+networkHealth.scanner.last_scan.scanned+'/'+networkHealth.scanner.last_scan.total+' scanned · '+networkHealth.scanner.last_scan.errors+' errors' : ''}</div>
                <small>Service statuses come from the existing server health handler. Unknown services remain unknown; no client-side probe is inferred.</small>
              </div>
            </>}
            <div><strong>Entitlement expiry:</strong> {serverSummary.license_entitlement.expires_at ? new Date(serverSummary.license_entitlement.expires_at*1000).toLocaleString() : 'Unknown'} <span>· Features: {serverSummary.license_entitlement.features.join(', ') || 'Unavailable'}</span></div>
          </>}
        </section>
        <section id="dtit-admin-backup" className="dtit-admin-section" style={{display:'grid',gap:10}}>
          <h3 style={{margin:0,fontSize:14}}>Backup & recovery · administrator-operated</h3>
          <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8,display:'grid',gap:6}}>
            <strong>Central data backup</strong>
            <div>Data root: <code>C:\ProgramData\DTIT\Central</code></div>
            <div>Existing utility: <code>Backup-DTIT-Central.ps1</code></div>
            <div>Backup process stops the Central Server before copying the Central data root, creates a SHA-256 manifest, round-trip verifies the archive and applies a restrictive Windows file ACL.</div>
            <div>Archive protection is based on Windows file permissions; the archive is not encrypted. Keep it on a separate protected disk and do not share it publicly.</div>
          </div>
          <div style={{padding:12,border:'1px solid var(--border, #334155)',borderRadius:8,display:'grid',gap:6}}>
            <strong>Restore validation</strong>
            <div>Before confirmation, <code>Test-DTIT-Central-Backup.ps1</code> checks ZIP paths, manifest format, file counts, sizes and SHA-256 hashes and displays a restore preview.</div>
            <div>The restore utility retains the previous Central data directory and attempts rollback if the restored server fails its health check.</div>
          </div>
          <div role="note" style={{padding:12,border:'1px solid #b45309',borderRadius:8,display:'grid',gap:6}}>
            <strong>Important scope limitation</strong>
            <div>License Server identity/data is stored separately under <code>C:\ProgramData\DTIT\License</code> and is NOT included in the Central-only backup archive. A separate encrypted full License Server backup utility now includes the License database, signing identity and TLS certificate/private key. It is a separate operator step, not part of this Central archive; the two services are not captured atomically. Full License restore is limited to a fresh server and refuses to overwrite existing identity/data. Do not treat either archive alone as a complete cross-service disaster-recovery snapshot.</div>
            <div>Central TLS certificate/private key and bootstrap token may be included in the Central archive. Restrict access accordingly. Never send the archive or private key through an untrusted channel.</div>
          </div>
          <small style={{color:'var(--text-secondary, #9ca3af)'}}>Backup and restore are not launched from this browser panel. Use the existing DTIT Central Server Start Menu utilities on the Server PC with administrator authorization. No automatic restore or live-data overwrite is performed here.</small>
        </section>
        <section id="dtit-admin-audit" className="dtit-admin-section" style={{display:'grid',gap:8}}>
          <h3 style={{margin:0,fontSize:14}}>Recent activity ({events.length})</h3>
          <div style={{display:'flex',gap:7,flexWrap:'wrap'}}>
            <input value={auditUsername} onChange={e=>setAuditUsername(e.target.value)} placeholder="Filter username" style={{flex:'1 1 130px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <input value={auditAction} onChange={e=>setAuditAction(e.target.value)} placeholder="Filter action" style={{flex:'1 1 150px',minWidth:0,padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}} />
            <input type="date" aria-label="Audit from date" value={auditSince} onChange={e=>setAuditSince(e.target.value)} />
            <input type="date" aria-label="Audit through date" value={auditUntil} onChange={e=>setAuditUntil(e.target.value)} />
            <select value={auditResult} onChange={e=>setAuditResult(e.target.value)} style={{padding:8,borderRadius:6,border:'1px solid #475569',background:'#0f172a',color:'white'}}><option value="">All results</option><option value="200">200 Success</option><option value="201">201 Created</option><option value="400">400 Bad request</option><option value="403">403 Denied</option><option value="404">404 Not found</option><option value="500">500 Server error</option></select>
            <button disabled={busy} onClick={()=>void filterAudit(0)}>Apply filters</button>
            <button disabled={busy} onClick={()=>void exportAudit()}>Export filtered CSV</button>
            <button disabled={busy} onClick={()=>{setAuditUsername('');setAuditAction('');setAuditResult('');setAuditSince('');setAuditUntil('');setAuditOffset(0);setBusy(true);void fetch('/api/central/audit?limit=50&offset=0',{cache:'no-store'}).then(async response=>{if(!response.ok)throw new Error(await response.text());const data=await response.json() as {events:AuditEvent[];total:number};setEvents(data.events);setAuditTotal(data.total);}).catch(e=>setError(e instanceof Error?e.message:'Audit reload failed.')).finally(()=>setBusy(false));}}>Clear</button>
          </div>
          <div style={{display:'flex',alignItems:'center',justifyContent:'space-between',gap:8,flexWrap:'wrap',fontSize:11,color:'#9ca3af'}}><span>Showing {auditTotal===0?0:auditOffset+1}–{Math.min(auditOffset+events.length,auditTotal)} of {auditTotal}</span><div style={{display:'flex',gap:6}}><button disabled={busy || auditOffset===0} onClick={()=>void filterAudit(Math.max(0,auditOffset-auditLimit))}>Previous</button><button disabled={busy || auditOffset+events.length>=auditTotal} onClick={()=>void filterAudit(auditOffset+auditLimit)}>Next</button></div></div>
          <div style={{overflow:'auto',maxHeight:330,border:'1px solid var(--border, #334155)',borderRadius:8}}>
            <table style={table}><thead><tr>{['UTC time','Account','Action','Resource','Client IP','Result'].map(x=><th key={x} style={{...cell,position:'sticky',top:0,background:'var(--panel, #111827)'}}>{x}</th>)}</tr></thead>
              <tbody>{events.map(e=><tr key={e.id}>
                <td style={cell}>{e.occurred_at}</td><td style={cell}>{e.username} ({e.role})</td><td style={cell}>{e.action}</td><td style={{...cell,maxWidth:260,overflowWrap:'anywhere'}}>{e.resource}</td><td style={cell}>{e.source_ip}</td><td style={cell}>{e.result_code}</td>
              </tr>)}</tbody>
            </table>
          </div>
        </section>
        <div style={{fontSize:11,color:'var(--text-secondary, #9ca3af)'}}>Audit entries are server-generated. This panel does not expose password hashes, session tokens, or file contents.</div>
      </section>
    </div>}
  </>;
}
