import React, { useEffect, useRef, useState } from 'react';
import './administration.css';

const labels = {
  viewer: '열람자', qa_tester: 'QA 테스터', qa_editor: 'QA 편집자',
  qa_manager: 'QA 관리자', system_admin: '시스템 관리자',
};
const lowerRoles = ['viewer', 'qa_tester', 'qa_editor'];

function Directory({ api, projectId, actorId, actorRole }) {
  const [directory, setDirectory] = useState(null);
  const [change, setChange] = useState(null);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const pending = useRef(null);
  const roles = actorRole === 'system_admin' ? [...lowerRoles, 'qa_manager'] : lowerRoles;

  async function request(operation) {
    if (pending.current) return;
    const controller = new AbortController();
    pending.current = controller;
    setBusy(true);
    setError('');
    setMessage('');
    try {
      const apply = await operation({ signal: controller.signal });
      if (!controller.signal.aborted) apply();
    } catch (cause) {
      if (controller.signal.aborted) return;
      setDirectory(null);
      setChange(null);
      if (cause.status === 401 || cause.status === 403) {
        setError('현재 계정의 프로젝트 관리 권한을 확인하고 다시 연결하세요.');
      } else if (cause.status === 409) {
        setError('서버가 변경 요청을 거절했습니다. 목록을 새로 고쳐 현재 역할과 변경 가능 여부를 확인하세요.');
      } else {
        setError('서버 결과를 확인할 수 없습니다. 목록을 새로 고쳐 현재 상태를 확인하세요.');
      }
    } finally {
      if (pending.current === controller) {
        pending.current = null;
        setBusy(false);
      }
    }
  }

  function load(more = false) {
    setChange(null);
    return request(async options => {
      const [status, page] = await Promise.all([
        api.administrationStatus(projectId, options),
        api.managedUsers(projectId, { limit: 20, cursor: more ? directory?.nextCursor : undefined }, options),
      ]);
      const users = new Map((more ? directory.users : []).map(user => [user.userId, user]));
      for (const user of page.items) users.set(user.userId, user);
      return () => setDirectory({ ...status, users: [...users.values()], nextCursor: page.nextCursor });
    });
  }

  useEffect(() => {
    load();
    return () => { pending.current?.abort(); pending.current = null; };
  }, [api, projectId]);

  function save() {
    const { user, role } = change;
    return request(async options => {
      const updated = await api.updateMemberRole(projectId, user.userId, {
        membershipRevision: user.membershipRevision, role,
      }, options);
      return () => {
        setDirectory(previous => ({ ...previous,
          users: previous.users.map(item => item.userId === updated.userId ? updated : item),
        }));
        setMessage(updated.userId + ' 역할을 저장했습니다. 현재 역할은 ' + labels[updated.role] + '입니다.');
        setChange(null);
      };
    });
  }

  const roleEditor = change && <form className="admin-edit" aria-label="역할 변경 확인"
      onSubmit={event => { event.preventDefault(); if (change.role && !busy) save(); }}>
      <h4>{change.user.userId} 역할 변경</h4>
      <p>{projectId} · 현재 역할 {labels[change.user.role]}</p>
      <label>새 역할 <select autoFocus required disabled={busy} value={change.role} onChange={event => setChange({ ...change, role: event.target.value })}>
        <option value="">역할 선택</option>
        {roles.filter(role => role !== change.user.role).map(role => <option key={role} value={role}>{labels[role]}</option>)}
      </select></label>
      <button type="submit" disabled={busy || !change.role}>역할 변경 저장</button>
      <button type="button" disabled={busy} onClick={() => setChange(null)}>취소</button>
    </form>;

  return <div className="admin-directory" aria-busy={busy}>
    <div className="admin-tools">
      <strong>프로젝트 {projectId}</strong>
      {directory && <span>{directory.mutationSupported ? '역할 변경 가능' : '읽기 전용 · 서버 구성으로 관리'}</span>}
      <button type="button" disabled={busy} onClick={() => load()}>사용자 목록 새로 고침</button>
    </div>
    {error && <p role="alert">{error}</p>}
    {(busy || message) && <p role="status">{busy ? '서버 응답을 기다리는 중…' : message}</p>}
    {directory && <>
      {directory.users.length === 0 ? <p>이 프로젝트에는 등록된 사용자가 없습니다.</p> :
        <div className="admin-members"><table>
          <caption>프로젝트 구성원</caption>
          <thead><tr><th scope="col">사용자</th><th scope="col">계정 상태</th><th scope="col">프로젝트 역할</th>
            {directory.mutationSupported && <th scope="col">작업</th>}</tr></thead>
          <tbody>{directory.users.map(user => {
            const editable = user.userId !== actorId && (actorRole === 'system_admin' || lowerRoles.includes(user.role));
            return <React.Fragment key={user.userId}><tr>
              <th scope="row"><span>{user.displayName || user.userId}</span>
                {user.displayName && <small>{user.userId}</small>}</th>
              <td>{user.active ? '활성' : '비활성'}</td><td>{labels[user.role]}</td>
              {directory.mutationSupported && <td>{editable && <button type="button"
                disabled={busy} aria-label={user.userId + ' 역할 변경'}
                onClick={() => { setMessage(''); setChange({ user, role: '' }); }}>역할 변경</button>}</td>}
            </tr>
              {change?.user.userId === user.userId && <tr><td colSpan={4}>{roleEditor}</td></tr>}
            </React.Fragment>;
          })}</tbody>
        </table></div>}
      {directory.nextCursor && <button type="button" disabled={busy} onClick={() => load(true)}>사용자 더 보기</button>}
    </>}
  </div>;
}

export function ProjectAdministration(props) {
  const [open, setOpen] = useState(false);
  return <section className="project-admin" aria-label="프로젝트 사용자 관리">
    <button type="button" aria-expanded={open} onClick={() => setOpen(value => !value)}>프로젝트 사용자 관리</button>
    {open && <Directory key={props.projectId} {...props}/>}
  </section>;
}
