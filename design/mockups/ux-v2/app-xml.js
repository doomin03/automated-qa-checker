// 블록 ⇄ 엔진 Blueprint XML(qa.blueprint/v1, automated-qa-engine/docs/xml-format.md). 스토리보드 연결 정보는 XML에 넣지 않는다(Checker가 따로 저장).
// ponytail: 목업용 미리 검사. 실제 앱은 자체 파서 없이 고정 엔진 CLI(import·validate)로 변환·검증한다.
const XML_OK = '엔진 형식 · 고치면 그래프가 바뀝니다 (실제 앱은 입력을 멈추면 엔진 CLI로 검증해 반영)';
const ACTION = { 열기: 'launch', 입력: 'input', 선택: 'tap', 확인: 'assertText', 증거: 'screenshot' };
const TYPE_OF = Object.fromEntries(Object.entries(ACTION).map(([k, v]) => [v, k]));
const ORIGIN = 'http://127.0.0.1:4317';
const selKey = css => css.replace(/^[#.]/, '').replace(/[^A-Za-z0-9_-]+/g, '-').replace(/^-+|-+$/g, '') || 'el';
const pathKey = p => p.replace(/^\/+/, '').replace(/[^A-Za-z0-9_-]+/g, '-') || 'home';
const cdata = o => `<![CDATA[${JSON.stringify(o).replace(/]]>/g, ']]]]><![CDATA[>')}]]>`;

function toXml() {
  const { scr, st } = flowOf(work.flow), id = `${scr.id}-${st.id}`, vars = {}, selectors = {}, launch = {}, labels = {};
  const nodes = STEPS.map((s, i) => {
    const nid = `n${i + 1}`, action = ACTION[s.type] || 'tap', type = action === 'assertText' ? 'assertion' : 'action', key = selKey(s.target);
    labels[nid] = s.name;
    if (!['launch', 'screenshot'].includes(action)) selectors[key] = { web: { strategy: 'css', value: s.target } };
    let params = { selector: key };
    if (action === 'launch') { launch[pathKey(s.value)] = ORIGIN + s.value; params = { target: pathKey(s.value) }; }
    if (action === 'screenshot') params = { required: true };
    if (action === 'assertText') params.expected = s.value;
    if (action === 'input') { if (s.value.startsWith('secretRef:')) { vars[key] = { from: 'secret', ref: s.value.slice(10) }; params.valueRef = key; } else params.value = s.value; }
    return `      <node id="${nid}" type="${type}" action="${action}"${type === 'assertion' ? ' timeoutMs="3000"' : ''}><params>${cdata(params)}</params></node>`;
  });
  const chain = ['start', ...STEPS.map((_, i) => `n${i + 1}`), 'end'];
  return `<?xml version="1.0" encoding="UTF-8"?>\n<blueprint schemaVersion="qa.blueprint/v1" id="${id}" name="${esc(qaName())}">\n  <flow id="${id}-flow" entryNode="start">\n`
    + (Object.keys(vars).length ? `    <variables>${cdata(vars)}</variables>\n` : '') + `    <metadata>${cdata({ presentation: { labels } })}</metadata>\n    <nodes>\n      <node id="start" type="start"></node>\n${nodes.join('\n')}\n      <node id="end" type="end"></node>\n    </nodes>\n    <edges>\n`
    + chain.slice(1).map((to, i) => `      <edge from="${chain[i]}" to="${to}"/>`).join('\n') + '\n    </edges>\n  </flow>\n'
    + `  <selectors>${cdata({ schemaVersion: 'qa.selectors/v1', id: `${id}-selectors`, selectors })}</selectors>\n`
    + `  <target>${cdata({ schemaVersion: 'qa.target/v1', id: 'local-web', platform: 'web', launchTargets: launch, allowedOrigins: [ORIGIN], environment: 'local' })}</target>\n</blueprint>`;
}

const ALLOWED = new Set(['blueprint', 'flow', 'variables', 'metadata', 'nodes', 'node', 'params', 'condition', 'retry', 'edges', 'edge', 'selectors', 'target', 'testCase', 'references']);
function fromXml(text) {
  const doc = new DOMParser().parseFromString(text, 'application/xml'), root = doc.documentElement;
  if (doc.querySelector('parsererror')) return 'XML 형식 오류: 닫히지 않은 태그나 빠진 따옴표가 있습니다. 그래프는 마지막 정상 상태를 유지합니다.';
  if (root.tagName !== 'blueprint' || root.getAttribute('schemaVersion') !== 'qa.blueprint/v1') return '루트는 <blueprint schemaVersion="qa.blueprint/v1">이어야 합니다.';
  const bad = [...doc.querySelectorAll('*')].find(e => !ALLOWED.has(e.tagName));
  if (bad) return `알 수 없는 요소 <${bad.tagName}> — 엔진이 거부합니다. 스토리보드 정보는 XML 밖(Checker 연결 정보)에 둡니다.`;
  const json = tag => { const e = doc.querySelector(tag); return e ? JSON.parse(e.textContent) : {}; };
  let sel, vars, labels, tgt;
  try { sel = json('selectors').selectors || {}; vars = json('flow > variables'); labels = json('flow > metadata').presentation?.labels || {}; tgt = json('target').launchTargets || {}; }
  catch { return 'JSON 형식 오류: CDATA 안의 JSON을 읽을 수 없습니다.'; }
  const nodes = Object.fromEntries([...doc.querySelectorAll('nodes > node')].map(n => [n.getAttribute('id'), n])), next = Object.fromEntries([...doc.querySelectorAll('edges > edge')].map(e => [e.getAttribute('from'), e.getAttribute('to')]));
  const steps = [];
  for (let id = next[doc.querySelector('flow').getAttribute('entryNode')], guard = 0; id && id !== 'end' && guard < 200; id = next[id], guard++) {
    const n = nodes[id]; if (!n) return `edge가 없는 노드 "${id}"를 가리킵니다.`;
    let p; try { p = JSON.parse(n.querySelector('params')?.textContent || '{}'); } catch { return `노드 "${id}"의 params JSON을 읽을 수 없습니다.`; }
    const action = n.getAttribute('action'), type = TYPE_OF[action] || action, css = sel[p.selector]?.web?.value || p.selector || '';
    const value = action === 'launch' ? (tgt[p.target] || '').replace(ORIGIN, '') : action === 'input' ? (p.valueRef && vars[p.valueRef]?.from === 'secret' ? `secretRef:${vars[p.valueRef].ref}` : p.value || '') : action === 'assertText' ? p.expected || '' : '';
    const name = labels[id] || `${type} 블록`;
    steps.push(blk(type, name, action === 'launch' ? 'url' : action === 'screenshot' ? 'screenshot' : css, value, STEPS.find(s => s.name === name)?.actual));
  }
  if (!steps.length) return 'start에서 이어지는 블록이 없습니다.';
  STEPS.splice(0, STEPS.length, ...steps);
  return '';
}
