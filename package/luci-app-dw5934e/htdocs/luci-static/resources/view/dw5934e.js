'use strict';
'require view';
'require rpc';
'require poll';

var callStatus = rpc.declare({ object: 'dw5934e', method: 'status', expect: {} });
var callStart = rpc.declare({ object: 'dw5934e', method: 'start', expect: {} });
var callStop = rpc.declare({ object: 'dw5934e', method: 'stop', expect: {} });
var callApply = rpc.declare({ object: 'dw5934e', method: 'apply', params: { apn: '', iptype: '' }, expect: {} });

var CSS = [
    '.dw-page{--dw-accent:#0f766e;--dw-accent-strong:#0b5f59;--dw-good:#0f9d73;--dw-warn:#d97706;--dw-bad:#c2413b;--dw-card:var(--background-color-high,#ffffff);--dw-soft:var(--background-color-medium,#f1f5f9);--dw-ink:var(--text-color-high,#172033);--dw-muted:var(--text-color-medium,#64748b);--dw-border:var(--border-color-medium,#dbe3ed);max-width:1280px;margin:0 auto;padding:4px 0 32px;color:var(--dw-ink);font-family:system-ui,-apple-system,"Segoe UI","Noto Sans SC",sans-serif}',
    '.dw-page *{box-sizing:border-box}',
    '.dw-hero{position:relative;overflow:hidden;display:flex;align-items:center;justify-content:space-between;gap:22px;flex-wrap:wrap;padding:28px 30px;margin-bottom:18px;border-radius:24px;color:#f8fafc;background:radial-gradient(circle at 86% 12%,rgba(94,234,212,.22),transparent 33%),radial-gradient(circle at 8% 100%,rgba(56,189,248,.16),transparent 38%),linear-gradient(135deg,#0a2434 0%,#103b4b 55%,#0e5b54 100%);box-shadow:0 16px 38px rgba(7,36,49,.20)}',
    '.dw-kicker{font-size:12px;letter-spacing:.18em;text-transform:uppercase;color:#8ddbd1;margin-bottom:8px;font-weight:700}.dw-title{margin:0;font-size:32px;line-height:1.2;color:#fff;font-weight:750;letter-spacing:-.02em}.dw-subtitle{margin:9px 0 0;color:#bdd3df;font-size:13px;line-height:1.6}',
    '.dw-chips{display:flex;gap:9px;flex-wrap:wrap}.dw-chip{display:inline-flex;align-items:center;gap:8px;border:1px solid rgba(255,255,255,.16);background:rgba(7,26,38,.36);padding:9px 13px;border-radius:999px;font-size:13px;color:#edfdfb;white-space:nowrap}.dw-dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:#8ca3b2;flex:0 0 auto}.dw-dot.ok{background:#4de1b4;box-shadow:0 0 0 4px rgba(77,225,180,.14)}.dw-dot.work{background:#7dd3fc;box-shadow:0 0 0 4px rgba(125,211,252,.14)}.dw-dot.warn{background:#fbbf24}.dw-dot.bad{background:#fb7185}',
    '.dw-alert{border-radius:15px;padding:12px 16px;margin-bottom:14px;font-size:13px;line-height:1.6;border:1px solid transparent}.dw-alert-error{border-color:rgba(194,65,59,.28);background:rgba(194,65,59,.09);color:var(--dw-bad)}.dw-alert-warn{border-color:rgba(217,119,6,.26);background:rgba(217,119,6,.09);color:var(--dw-warn)}',
    '.dw-layout{display:grid;grid-template-columns:minmax(0,1.6fr) minmax(310px,.82fr);gap:18px;align-items:start}.dw-side{display:flex;flex-direction:column;gap:18px}.dw-card{border:1px solid var(--dw-border);background:var(--dw-card);border-radius:21px;padding:23px 24px;box-shadow:0 8px 28px rgba(15,23,42,.055)}',
    '.dw-card-head{display:flex;align-items:baseline;justify-content:space-between;gap:12px;flex-wrap:wrap;margin-bottom:16px}.dw-card h2{font-size:18px;line-height:1.3;margin:0;color:var(--dw-ink);font-weight:720}.dw-kicker-dark{font-size:11px;font-weight:750;letter-spacing:.13em;color:var(--dw-accent);text-transform:uppercase}',
    '.dw-signal-top{display:grid;grid-template-columns:minmax(155px,.58fr) minmax(0,2fr);gap:16px;align-items:stretch}.dw-rat-panel{display:flex;flex-direction:column;justify-content:center;padding:19px 21px;border-radius:18px;background:linear-gradient(145deg,rgba(15,118,110,.11),rgba(15,118,110,.035));border:1px solid rgba(15,118,110,.16)}.dw-rat{font-size:60px;line-height:1;font-weight:800;letter-spacing:-.045em;color:var(--dw-accent-strong)}.dw-rat-sub{font-size:12px;color:var(--dw-muted);margin-top:11px;line-height:1.5}.dw-source{font-size:10px;margin-top:6px;color:var(--dw-muted);max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}',
    '.dw-metrics{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}.dw-metric{border:1px solid var(--dw-border);border-radius:15px;padding:14px 13px;background:var(--dw-soft);min-width:0}.dw-metric-label{font-size:12px;color:var(--dw-muted);font-weight:650;display:flex;gap:5px;align-items:center}.dw-metric-value{display:flex;align-items:baseline;gap:4px;flex-wrap:wrap;margin-top:8px;min-height:35px}.dw-metric-num{font-size:25px;line-height:1.1;font-weight:750;font-variant-numeric:tabular-nums;letter-spacing:-.03em}.dw-metric-unit{font-size:11px;color:var(--dw-muted);font-weight:600}.dw-bars{display:inline-flex;align-items:flex-end;gap:2px;height:13px;margin-left:auto}.dw-bars i{width:3px;border-radius:2px;background:var(--dw-border);display:block}.dw-bars i:nth-child(1){height:4px}.dw-bars i:nth-child(2){height:7px}.dw-bars i:nth-child(3){height:10px}.dw-bars i:nth-child(4){height:13px}.dw-bars i.on{background:var(--dw-accent)}',
    '.dw-cell-title{display:flex;align-items:center;gap:10px;margin:23px 0 10px;font-size:13px;font-weight:700}.dw-cell-title:after{content:"";height:1px;background:var(--dw-border);flex:1}.dw-cells{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:10px}.dw-cell{padding:13px 14px;border:1px solid var(--dw-border);border-radius:14px;min-width:0}.dw-cell-label{font-size:11px;font-weight:650;color:var(--dw-muted);margin-bottom:6px}.dw-cell-val{font-size:21px;font-weight:720;line-height:1.25;font-variant-numeric:tabular-nums;overflow-wrap:anywhere}.dw-cell-val-freq{font-size:18px;letter-spacing:-.04em}.dw-cell-unit{font-size:11px;color:var(--dw-muted);font-weight:550;margin-left:4px}.dw-cell-note{font-size:10px;line-height:1.45;color:var(--dw-muted);margin-top:6px;overflow-wrap:anywhere}.dw-mono{font-family:ui-monospace,SFMono-Regular,Consolas,"Liberation Mono",monospace;letter-spacing:-.03em}.dw-footnote{font-size:11px;line-height:1.6;color:var(--dw-muted);margin-top:14px}',
    '.dw-state-row{display:flex;align-items:center;gap:12px;padding:12px 0 15px}.dw-state-icon{width:42px;height:42px;border-radius:13px;display:flex;align-items:center;justify-content:center;background:rgba(15,118,110,.10);flex:0 0 auto}.dw-state-icon .dw-dot{width:12px;height:12px}.dw-state-text{font-size:20px;font-weight:750;line-height:1.25}.dw-state-hint{font-size:12px;color:var(--dw-muted);line-height:1.55;margin-top:4px}.dw-actions{display:flex;align-items:center;gap:12px;flex-wrap:wrap;margin-top:2px}',
    '.dw-btn{border:1px solid transparent;border-radius:11px;padding:9px 16px;font:inherit;font-size:13px;font-weight:700;line-height:1.4;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;gap:7px;min-height:38px;transition:filter .15s,opacity .15s,transform .1s}.dw-btn:hover:not(:disabled){filter:brightness(.96)}.dw-btn:active:not(:disabled){transform:translateY(1px)}.dw-btn:focus-visible,.dw-page input:focus-visible{outline:2px solid var(--dw-accent);outline-offset:2px}.dw-btn:disabled,.dw-page input:disabled{opacity:.48;cursor:not-allowed}.dw-btn-primary{background:var(--dw-accent);color:#fff;box-shadow:0 4px 11px rgba(15,118,110,.18)}.dw-btn-danger{background:rgba(194,65,59,.10);color:var(--dw-bad);border-color:rgba(194,65,59,.20)}.dw-btn-quiet{background:transparent;color:var(--dw-muted);border-color:var(--dw-border)}',
    '.dw-note{font-size:12px;color:var(--dw-muted);line-height:1.6;min-height:19px;overflow-wrap:anywhere}.dw-note.good{color:var(--dw-good)}.dw-note.error{color:var(--dw-bad)}.dw-action-msg{margin-top:11px}.dw-divider{height:1px;background:var(--dw-border);margin:17px 0 16px}',
    '.dw-form label.dw-field-label{display:flex;justify-content:space-between;align-items:baseline;gap:10px;font-size:12px;font-weight:700;margin-bottom:7px}.dw-field-opt{font-weight:450;color:var(--dw-muted);font-size:11px}.dw-input{display:block;width:100%;min-height:41px;padding:9px 12px;border-radius:11px;border:1px solid var(--dw-border);background:var(--dw-soft);color:var(--dw-ink);font:600 14px ui-monospace,SFMono-Regular,Consolas,monospace;letter-spacing:.015em}.dw-input::placeholder{color:var(--dw-muted);font-weight:450;letter-spacing:0}.dw-input[aria-invalid="true"]{border-color:var(--dw-bad)}.dw-field-help{font-size:11px;line-height:1.55;color:var(--dw-muted);margin:6px 0 0}.dw-field-error{font-size:11px;color:var(--dw-bad);margin-top:5px;min-height:0}',
    '.dw-field{margin-top:2px}.dw-field+.dw-field{margin-top:15px}.dw-seg{display:grid;grid-template-columns:repeat(3,1fr);gap:4px;padding:4px;border-radius:12px;background:var(--dw-soft);border:1px solid var(--dw-border)}.dw-seg label{position:relative;cursor:pointer;text-align:center;padding:7px 8px;border-radius:9px;color:var(--dw-muted);font-size:12px;font-weight:650;line-height:1.35;transition:background .15s,color .15s}.dw-seg input{position:absolute;opacity:0;pointer-events:none;width:1px;height:1px}.dw-seg label.is-active{background:var(--dw-card);color:var(--dw-accent-strong);box-shadow:0 2px 6px rgba(15,23,42,.09)}.dw-seg:focus-within{outline:2px solid var(--dw-accent);outline-offset:2px}.dw-seg label:has(input:disabled){cursor:not-allowed;opacity:.6}.dw-form-foot{display:flex;align-items:center;gap:10px;flex-wrap:wrap;margin-top:16px}',
    '.dw-diag{margin-top:18px}.dw-diag summary{list-style:none;cursor:pointer;display:flex;align-items:center;justify-content:space-between;gap:12px}.dw-diag summary::-webkit-details-marker{display:none}.dw-diag summary:after{content:"＋";font-size:17px;color:var(--dw-muted);font-weight:500}.dw-diag[open] summary:after{content:"－"}.dw-diag-body{margin-top:15px;border-top:1px solid var(--dw-border);padding-top:6px}.dw-diag-row{display:grid;grid-template-columns:120px minmax(0,1fr);gap:14px;align-items:baseline;padding:8px 0}.dw-diag-row+.dw-diag-row{border-top:1px dashed var(--dw-border)}.dw-diag-key{font-size:12px;color:var(--dw-muted)}.dw-diag-val{font-size:13px;line-height:1.55;overflow-wrap:anywhere}.dw-code{font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:11px;color:var(--dw-muted);margin-left:5px}.dw-foot{display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;font-size:11px;color:var(--dw-muted);line-height:1.55;margin:14px 4px 0}',
    '@media (prefers-color-scheme:dark){.dw-page{--dw-accent:#2dd4bf;--dw-accent-strong:#5eead4;--dw-good:#34d399;--dw-warn:#fbbf24;--dw-bad:#fda4af}.dw-rat-panel{background:linear-gradient(145deg,rgba(45,212,191,.12),rgba(45,212,191,.035));border-color:rgba(45,212,191,.18)}.dw-state-icon{background:rgba(45,212,191,.10)}}',
    '@media (max-width:1100px){.dw-layout{grid-template-columns:1fr}.dw-side{display:grid;grid-template-columns:repeat(2,minmax(0,1fr))}}',
    '@media (max-width:760px){.dw-hero{padding:22px 20px;border-radius:20px}.dw-title{font-size:27px}.dw-card{padding:19px 17px;border-radius:18px}.dw-signal-top{grid-template-columns:1fr}.dw-rat-panel{flex-direction:row;align-items:center;gap:16px;padding:15px 17px}.dw-rat{font-size:48px}.dw-rat-sub{margin-top:0}.dw-source{margin-top:2px}.dw-metrics{grid-template-columns:repeat(2,minmax(0,1fr))}.dw-cells{grid-template-columns:repeat(2,minmax(0,1fr))}.dw-cells .dw-cell:last-child{grid-column:1/-1}.dw-side{display:flex}.dw-diag-row{grid-template-columns:90px minmax(0,1fr)}}',
    '@media (max-width:390px){.dw-cells{grid-template-columns:1fr}.dw-cells .dw-cell:last-child{grid-column:auto}.dw-state-text{font-size:18px}.dw-hero{padding:20px 16px}}'
].join('\n');

function txt(v, fallback) {
    if (v === null || typeof v === 'undefined' || v === '') return fallback || '—';
    var s = String(v);
    return s === '--' || s === 'unknown' || s === 'none' ? (fallback || '—') : s;
}
function setText(node, value) { node.textContent = value; }
function ratLabel(r) { return ({ '5g': '5G', '4g': '4G', '3g': '3G', '2g': '2G' })[r] || txt(r, '—'); }
function stateLabel(s, running) {
    if (!running) return '已停止';
    return ({ connected: '已连接', connecting: '正在连接', 'netifd-setup-in-progress': '正在连接', 'recovering-radio': '正在恢复', 'radio-stall-since': '等待恢复', 'waiting-reconnect': '等待重连', 'retry-throttled': '等待下次重试', 'waiting-modemmanager': '等待模组', 'waiting-modem': '等待模组', 'recovering-modemmanager': '正在重启模组服务', 'waiting-mhi-init': '等待 MHI 初始化', 'recovering-mhi-init': '正在恢复 MHI 启动', disabled: '已停用', 'waiting-sim-pin': '等待 SIM PIN' })[s] || txt(s, '运行中');
}
function guardLabel(s) {
    return ({ protecting: '温控保护生效', 'temp-cooldown': '温控冷却中', 'safety-stopped': '温控已停止保护', 'waiting-sensor': '等待温度传感器', 'waiting-device': '等待目标设备', 'not-running': '温控守护未运行' })[s] || txt(s, '温控状态未知');
}
function guardTone(s) { return s === 'protecting' ? 'ok' : (s === 'temp-cooldown' ? 'warn' : (s === 'safety-stopped' ? 'bad' : 'idle')); }
function mmLabel(s) { return ({ connected: '已连接', enabled: '已启用', disabled: '已停用', registered: '已注册', searching: '搜索中', registered: '已注册', disconnecting: '断开中', failed: '失败' })[s] || txt(s, '—'); }
function regLabel(s) { return ({ home: '已注册 · 归属网络', roaming: '已注册 · 漫游', searching: '正在搜网', denied: '注册被拒绝', idle: '空闲', 'registration unknown': '未知', unknown: '未知' })[s] || txt(s, '—'); }
function techLabel(s) { return ({ '5gnr': '5G NR', lte: 'LTE', umts: 'UMTS', gsm: 'GSM' })[s] || txt(s, '—'); }
function reasonLabel(r) {
    return ({ 'unsupported': '已连接模组，但固件不支持 AT+debug? 只读诊断命令。', 'no-at-port': 'ModemManager 尚未识别可用的 AT 端口。', 'authorization': 'AT 只读通道未开放；需要带 AT over DBus 支持的 ModemManager。', 'no-modem': '尚未发现可用的 DW5934E 模组。', 'timeout': '只读 AT 查询超时，本次没有有效读数。', 'sentinel-only': '固件只返回了占位值，暂无有效信号读数。', 'invalid-response': 'AT 诊断响应格式无法识别，暂无有效读数。', 'unexpected-response': 'AT 诊断响应格式无法识别，暂无有效读数。', 'query-failed': '只读 AT 查询失败，本次没有有效读数。' })[r] || (r ? '本次 AT 查询不可用（' + r + '）。' : '本次 AT 查询没有返回有效信号。');
}
function actionError(c) {
    return ({ busy: '另一个操作正在进行，请稍后再试。', 'service-start-failed': '拨号服务启动失败，已尝试恢复原配置。', 'commit-failed': '保存配置失败，原配置未被修改。', 'invalid-apn': 'APN 格式无效，未写入配置。', 'invalid-iptype': 'IP 协议选项无效，未写入配置。', 'invalid-argument': '请求参数不完整，未修改配置。', 'unknown-method': '接口拒绝了这个操作。', 'backend-failed': '后端没有返回结果，请检查服务状态。' })[c] || ('操作未完成（' + txt(c, '未知错误') + '）。');
}
function strength(rsrp) {
    var n = parseFloat(rsrp);
    if (!isFinite(n) || n < -140 || n > -20) return 0;
    if (n >= -80) return 4;
    if (n >= -90) return 3;
    if (n >= -100) return 2;
    if (n >= -110) return 1;
    return 0;
}

return view.extend({
    render: function() {
        var busy = false, hasStatus = false, running = false, seq = 0;
        var validIps = ['ipv4', 'ipv6', 'ipv4v6'];
        var baseline = { apn: '', iptype: '' };

        function ref(tag, cls, text) { return E(tag, cls ? { 'class': cls } : {}, text || ''); }
        function msgNode(cls) { return E('div', { 'class': 'dw-note ' + cls, 'role': 'status', 'aria-live': 'polite' }); }

        var connDot = E('span', { 'class': 'dw-dot' });
        var connChip = E('span', { 'class': 'dw-chip' }, [connDot, ref('span', '', '读取中…')]);
        var guardDot = E('span', { 'class': 'dw-dot' });
        var guardText = ref('span', '', '温控状态读取中…');
        var guardChip = E('span', { 'class': 'dw-chip' }, [guardDot, guardText]);
        var hero = E('div', { 'class': 'dw-hero', 'role': 'banner' }, [
            E('div', {}, [ref('div', 'dw-kicker', 'R86S · IMM · DW5934E'), ref('h1', 'dw-title', '蜂窝控制'), ref('p', 'dw-subtitle', 'DW5934E 信号遥测与自动拨号配置')]),
            E('div', { 'class': 'dw-chips' }, [connChip, guardChip])
        ]);

        var errorText = ref('span', '');
        var errorBox = E('div', { 'class': 'dw-alert dw-alert-error', 'role': 'alert', 'hidden': 'hidden' }, [errorText]);

        var ratText = ref('div', 'dw-rat', '—');
        var ratSub = ref('div', 'dw-rat-sub', '读取无线制式…');
        var ratSource = ref('div', 'dw-source', '');
        var signalAlert = E('div', { 'class': 'dw-alert dw-alert-warn', 'hidden': 'hidden' });
        var metricRefs = {};
        function metric(label, key, unit, bars) {
            var num = ref('span', 'dw-metric-num', '—');
            var unitNode = ref('span', 'dw-metric-unit', unit);
            var valRow = E('div', { 'class': 'dw-metric-value' }, [num, unitNode]);
            if (bars) {
                var b = E('span', { 'class': 'dw-bars', 'aria-hidden': 'true' }, [E('i'), E('i'), E('i'), E('i')]);
                valRow.appendChild(b);
                metricRefs[key + 'Bars'] = b;
            }
            metricRefs[key] = { num: num, unit: unitNode };
            return E('div', { 'class': 'dw-metric' }, [ref('div', 'dw-metric-label', label), valRow]);
        }
        var metrics = E('div', { 'class': 'dw-metrics' }, [
            metric('RSRP', 'rsrp', 'dBm', true), metric('RSRQ', 'rsrq', 'dB', false),
            metric('SINR', 'sinr', 'dB', false), metric('RSSI', 'rssi', 'dBm', false)
        ]);

        var cellRefs = {};
        function cell(key, label, unit, note) {
            var val = ref('span', '', '—');
            var num = E('span', { 'class': 'dw-cell-val dw-mono dw-cell-val-' + key }, [val]);
            var unitNode = ref('span', 'dw-cell-unit', unit);
            num.appendChild(unitNode);
            var noteNode = ref('div', 'dw-cell-note', note || '');
            cellRefs[key] = { val: val, unit: unitNode, note: noteNode };
            return E('div', { 'class': 'dw-cell' }, [ref('div', 'dw-cell-label', label), num, noteNode]);
        }
        var cells = E('div', { 'class': 'dw-cells' }, [
            cell('band', '频段', '', '服务小区'), cell('channel', '信道 / 频点', '', ''),
            cell('pci', 'PCI', '', '物理小区标识'), cell('bw', '信道带宽', '', '固件报告值'),
            cell('freq', '中心频率', '', '')
        ]);

        var signalCard = E('section', { 'class': 'dw-card', 'aria-label': '实时无线信号' }, [
            E('div', { 'class': 'dw-card-head' }, [ref('h2', '', '实时无线信号'), ref('span', 'dw-kicker-dark', 'READ-ONLY AT TELEMETRY')]),
            signalAlert,
            E('div', { 'class': 'dw-signal-top' }, [
                E('div', { 'class': 'dw-rat-panel' }, [ratText, ratSub, ratSource]),
                metrics
            ]),
            ref('div', 'dw-cell-title', '服务小区'),
            cells,
            ref('div', 'dw-footnote', '每轮仅发送一条只读 AT+debug? 查询。不读取 SIM 标识，不修改射频、频段、固件或 NV。')
        ]);

        var stateIcon = E('div', { 'class': 'dw-state-icon' }, [E('span', { 'class': 'dw-dot' })]);
        var connState = ref('div', 'dw-state-text', '读取状态…');
        var connHint = ref('div', 'dw-state-hint', '正在读取自动拨号服务状态。');
        var toggleBtn = E('button', { 'type': 'button', 'class': 'dw-btn dw-btn-primary', 'disabled': 'disabled' }, '启动拨号');
        var actionMsg = msgNode('dw-action-msg');
        var connCard = E('section', { 'class': 'dw-card', 'aria-label': '拨号启停' }, [
            E('div', { 'class': 'dw-card-head' }, [ref('h2', '', '拨号启停'), ref('span', 'dw-kicker-dark', 'AUTONET')]),
            E('div', { 'class': 'dw-state-row' }, [stateIcon, E('div', {}, [connState, connHint])]),
            E('div', { 'class': 'dw-actions' }, [toggleBtn]),
            actionMsg,
            E('div', { 'class': 'dw-divider' }),
            ref('div', 'dw-note', '启停只作用于自动拨号与 cellular 接口。ModemManager、r8/r9 温控保护与 r10 有界恢复不被修改。')
        ]);

        var apnInput = E('input', { 'type': 'text', 'class': 'dw-input', 'id': 'dw5934e-apn', 'name': 'apn', 'maxlength': '100', 'autocomplete': 'off', 'autocapitalize': 'off', 'spellcheck': 'false', 'placeholder': '留空表示由网络自动分配', 'disabled': 'disabled' });
        var fieldErr = ref('div', 'dw-field-error');
        var radios = [];
        var segLabels = [['ipv4', '仅 IPv4'], ['ipv6', '仅 IPv6'], ['ipv4v6', 'IPv4 + IPv6']];
        var seg = E('div', { 'class': 'dw-seg', 'role': 'radiogroup', 'aria-label': 'IP 协议' });
        segLabels.forEach(function(pair) {
            var radio = E('input', { 'type': 'radio', 'name': 'dw5934e-iptype', 'value': pair[0], 'disabled': 'disabled' });
            radios.push(radio);
            seg.appendChild(E('label', {}, [radio, pair[1]]));
        });
        var applyBtn = E('button', { 'type': 'submit', 'class': 'dw-btn dw-btn-primary', 'disabled': 'disabled' }, '保存并应用');
        var applyMsg = msgNode('dw-action-msg');
        var form = E('form', { 'class': 'dw-form', 'novalidate': 'novalidate' }, [
            E('div', { 'class': 'dw-field' }, [E('label', { 'class': 'dw-field-label', 'for': 'dw5934e-apn' }, [ref('span', '', 'APN'), ref('span', 'dw-field-opt', '接入点名称')]), apnInput, ref('div', 'dw-field-help', '1–100 位 ASCII 字母、数字、点、短横线或下划线；留空可自动分配。'), fieldErr]),
            E('div', { 'class': 'dw-field' }, [E('label', { 'class': 'dw-field-label', 'for': 'dw5934e-iptype' }, [ref('span', '', 'IP 协议'), ref('span', 'dw-field-opt', '保存到 main.iptype')]), seg, ref('div', 'dw-field-help', '双栈的实际地址取决于运营商下发。更改会在启用状态下重新拨号。')]),
            E('div', { 'class': 'dw-form-foot' }, [applyBtn, E('button', { 'type': 'button', 'class': 'dw-btn dw-btn-quiet' }, '还原未应用的修改')]),
            applyMsg
        ]);
        var apnCard = E('section', { 'class': 'dw-card', 'aria-label': 'APN 与 IP 协议' }, [
            E('div', { 'class': 'dw-card-head' }, [ref('h2', '', 'APN 与 IP 协议'), ref('span', 'dw-kicker-dark', 'cellcfg')]),
            form
        ]);

        var diagRefs = {};
        function diagRow(key, label) {
            var val = ref('span', 'dw-diag-val', '—');
            diagRefs[key] = val;
            return E('div', { 'class': 'dw-diag-row' }, [ref('span', 'dw-diag-key', label), val]);
        }
        var diagnostics = E('details', { 'class': 'dw-card dw-diag' }, [
            E('summary', {}, [ref('h2', '', '连接与保护诊断'), ref('span', 'dw-kicker-dark', 'DETAILS')]),
            E('div', { 'class': 'dw-diag-body' }, [
                diagRow('service', '自动拨号'), diagRow('mm', 'ModemManager'), diagRow('guard', '温控保护'), diagRow('at', 'AT 只读通道'), diagRow('updated', '状态时间')
            ])
        ]);

        var updatedText = ref('span', '', '正在读取设备状态…');
        var footer = E('div', { 'class': 'dw-foot' }, [updatedText, ref('span', '', '状态每 6 秒自动刷新 · 操作期间暂停刷新')]);

        var page = E('div', { 'class': 'dw-page' }, [E('style', {}, CSS), hero, errorBox, E('div', { 'class': 'dw-layout' }, [E('div', {}, [signalCard]), E('div', { 'class': 'dw-side' }, [connCard, apnCard])]), diagnostics, footer]);

        function getIp() { for (var i = 0; i < radios.length; i++) if (radios[i].checked) return radios[i].value; return ''; }
        function setIp(ip) { radios.forEach(function(r) { r.checked = (r.value === ip); r.parentNode.classList.toggle('is-active', r.checked); }); }
        function apnInvalid() { var v = apnInput.value; return v !== '' && !/^[A-Za-z0-9._-]{1,100}$/.test(v); }
        function dirtyNow() { return apnInput.value !== baseline.apn || getIp() !== baseline.iptype; }
        function updateFormState() {
            var invalid = apnInvalid(), dirty = dirtyNow();
            apnInput.setAttribute('aria-invalid', invalid ? 'true' : 'false');
            fieldErr.textContent = invalid ? 'APN 只能包含 1–100 位 ASCII 字母、数字、点、短横线或下划线。' : '';
            radios.forEach(function(r) { r.parentNode.classList.toggle('is-active', r.checked); });
            applyBtn.disabled = busy || !hasStatus || !dirty || invalid;
            toggleBtn.disabled = busy || !hasStatus;
        }
        function syncForm(d) {
            baseline.apn = typeof d.apn === 'string' ? d.apn : '';
            baseline.iptype = validIps.indexOf(d.iptype) >= 0 ? d.iptype : '';
            apnInput.value = baseline.apn;
            setIp(validIps.indexOf(d.iptype) >= 0 ? d.iptype : 'ipv4v6');
            updateFormState();
        }
        function setBusy(value) {
            busy = value;
            apnInput.disabled = value || !hasStatus;
            radios.forEach(function(r) { r.disabled = value || !hasStatus; });
            applyBtn.disabled = value || !hasStatus || !dirtyNow() || apnInvalid();
            toggleBtn.disabled = value || !hasStatus;
        }
        function statusMessage(cls, message) { applyMsg.className = 'dw-note dw-action-msg ' + cls; applyMsg.textContent = message; }
        function actionMessage(cls, message) { actionMsg.className = 'dw-note dw-action-msg ' + cls; actionMsg.textContent = message; }

        function renderStatus(d) {
            var hadStatus = hasStatus;
            hasStatus = true;
            running = !!(d.service && d.service.running);
            var enabled = !!d.enabled, st = (d.autonet && d.autonet.state) || '';
            var connected = running && st === 'connected';
            connDot.className = 'dw-dot ' + (connected ? 'ok' : (running ? 'work' : 'bad'));
            connChip.lastChild.textContent = enabled ? (running ? (connected ? '已连接' : '正在管理连接') : '自动拨号已停用') : (running ? '正在停止' : '已停止');
            stateIcon.firstChild.className = 'dw-dot ' + (connected ? 'ok' : (running ? 'work' : 'idle'));
            connState.textContent = enabled ? stateLabel(st, running) : (running ? '正在停止拨号…' : '拨号已停止');
            connHint.textContent = !enabled ? 'main.enabled=0；已保存的 APN 与 IP 协议保留，下次启动时使用。' : (running ? '自动拨号守护正在管理 cellular 接口。' : '自动拨号进程当前未运行。');
            toggleBtn.textContent = running ? '停止拨号' : '启动拨号';
            toggleBtn.className = 'dw-btn ' + (running ? 'dw-btn-danger' : 'dw-btn-primary');
            var g = d.guard || {};
            guardDot.className = 'dw-dot ' + guardTone(g.status);
            guardText.textContent = guardLabel(g.status);

            var sig = d.signal || {}, at = d.at || {};
            setText(ratText, ratLabel(d.rat));
            var rs = d.rat_source === 'at-debug' ? '来源：AT+debug? 只读诊断' : (d.rat_source === 'modemmanager' ? '来源：ModemManager（AT 未提供制式）' : '');
            ratSub.textContent = d.rat ? (d.band ? '服务频段 ' + txt(d.band) : '已取得无线制式') : (running ? '尚未取得驻网制式' : '连接停止后可能没有制式信息');
            ratSource.textContent = rs;
            ['rsrp', 'rsrq', 'sinr', 'rssi'].forEach(function(k) {
                var val = sig[k], node = metricRefs[k];
                node.num.textContent = txt(val);
                node.unit.style.display = (val === null || typeof val === 'undefined' || val === '') ? 'none' : '';
            });
            var bars = metricRefs.rsrpBars.children, level = sig.ok ? strength(sig.rsrp) : 0;
            for (var i = 0; i < bars.length; i++) bars[i].className = i < level ? 'on' : '';
            var sigBad = !sig.ok;
            signalAlert.hidden = !sigBad;
            signalAlert.textContent = sigBad ? '信号暂不可用：' + reasonLabel(sig.reason) : '';
            if (!sig.ok && at.available === false) ratSub.textContent = d.rat ? '制式来自 ModemManager；AT 只读通道当前不可用' : 'AT 只读通道当前不可用';
            cellRefs.band.val.textContent = txt(d.band);
            cellRefs.channel.val.textContent = txt(d.channel);
            cellRefs.channel.note.textContent = d.channel_type ? d.channel_type : '等待 AT 信道字段';
            cellRefs.pci.val.textContent = txt(d.pci);
            cellRefs.bw.val.textContent = txt(d.bandwidth);
            cellRefs.freq.val.textContent = txt(d.frequency_mhz);
            cellRefs.freq.unit.textContent = d.frequency_mhz ? 'MHz' : '';
            cellRefs.freq.note.textContent = d.frequency_mhz ? '按 NR-ARFCN 推算的 FR1 下行中心频率' : (d.channel_type === 'EARFCN' ? '4G EARFCN 仅原样显示，不估算频率' : '暂无可用频率换算');
            var mm = d.modem || {};
            diagRefs.service.textContent = stateLabel(st, running) + ' ';
            diagRefs.service.appendChild(ref('code', 'dw-code', st || 'no-state'));
            diagRefs.mm.textContent = mmLabel(mm.state) + ' · ' + regLabel(mm.registration) + ' · ' + techLabel(mm.technology) + ' ';
            diagRefs.mm.appendChild(ref('code', 'dw-code', [mm.state, mm.registration, mm.technology].filter(Boolean).join(' / ') || 'no-mm-state'));
            diagRefs.guard.textContent = guardLabel(g.status) + ' · ' + txt(g.temp) + (g.temp ? ' °C' : '') + ' · 热保护触发 ' + txt(g.trips) + ' 次 ';
            diagRefs.guard.appendChild(ref('span', 'dw-code', '（主机 CPU 封装温度，不是模组内部温度）'));
            diagRefs.at.textContent = at.available ? '可用' : ('不可用 · ' + reasonLabel(at.reason));
            if (at.available && sigBad) diagRefs.at.textContent += ' · ' + reasonLabel(sig.reason);
            var dt = (d.autonet && d.autonet.updated) ? new Date(Number(d.autonet.updated) * 1000).toLocaleString() : '—';
            diagRefs.updated.textContent = dt + ' ';
            diagRefs.updated.appendChild(ref('code', 'dw-code', (d.autonet && d.autonet.detail) || ''));
            // Do not overwrite unsaved edits on poll or after a failed apply.
            if (!busy && (!hadStatus || !dirtyNow())) syncForm(d);
            updatedText.textContent = '最近更新 ' + new Date().toLocaleTimeString() + ' · 来自本机 IMM';
            updateFormState();
            if (!busy) setBusy(false);
        }

        function refresh() {
            if (busy) return Promise.resolve();
            var ticket = ++seq;
            return callStatus().then(function(d) {
                if (ticket !== seq || busy) return;
                if (!d || d.ok !== true) {
                    errorText.textContent = '状态接口返回错误（' + ((d && d.code) || 'rpc-error') + '）。正在保留上一次读数。';
                    errorBox.hidden = false;
                    updatedText.textContent = '状态刷新失败 · 上次结果可能已过期';
                    return;
                }
                errorBox.hidden = true;
                renderStatus(d);
            }).catch(function(err) {
                if (ticket !== seq || busy) return;
                errorText.textContent = '无法读取 DW5934E 状态：' + (err && err.message ? err.message : 'rpcd 请求失败');
                errorBox.hidden = false;
                updatedText.textContent = '状态刷新失败 · 上次结果可能已过期';
            });
        }
        function afterAction() { busy = false; setBusy(false); return refresh(); }
        function toggleAction() {
            if (busy || !hasStatus) return;
            var wasRunning = running;
            setBusy(true);
            actionMessage('', wasRunning ? '正在停止拨号…' : '正在启动拨号…');
            seq++;
            var req = wasRunning ? callStop() : callStart();
            req.then(function(res) {
                if (!res || res.ok !== true) { actionMessage('error', '操作未完成：' + actionError(res && res.code)); return; }
                if (res.code === 'started') actionMessage('good', '启动请求已提交，正在等待网络注册与连接。');
                else if (res.code === 'already-started') actionMessage('', '自动拨号已经在运行，无需重复启动。');
                else if (res.code === 'stopped') actionMessage('good', '拨号与 cellular 接口已停止；配置已保留。');
                else if (res.code === 'already-stopped') actionMessage('', '拨号已经处于停止状态。');
                else actionMessage('good', '操作已完成。');
            }).catch(function(err) {
                actionMessage('error', '操作请求失败：' + (err && err.message ? err.message : '无法连接 rpcd'));
            }).then(afterAction, afterAction);
        }
        function applyAction(ev) {
            if (ev && ev.preventDefault) ev.preventDefault();
            if (busy || !hasStatus) return;
            var apn = apnInput.value, ip = getIp();
            if (apnInvalid() || validIps.indexOf(ip) < 0) { updateFormState(); statusMessage('error', '请先修正标红的配置项。'); return; }
            if (!dirtyNow()) { statusMessage('', '配置没有修改，无需应用。'); return; }
            setBusy(true);
            statusMessage('', '正在保存并应用，拨号会在短时间内重新建立…');
            seq++;
            callApply({ apn: apn, iptype: ip }).then(function(res) {
                if (!res || res.ok !== true) { statusMessage('error', '应用失败：' + actionError(res && res.code)); return; }
                baseline.apn = typeof res.apn === 'string' ? res.apn : apn;
                baseline.iptype = typeof res.iptype === 'string' ? res.iptype : ip;
                var message = res.code === 'saved-stopped' ? '配置已保存；拨号当前已停止，下次启动时生效。' : (res.code === 'unchanged' ? '配置没有变化。' : (res.code === 'applied-restarted' ? '新配置已应用，正在重新拨号；连接结果以下方状态为准。' : '配置已更新。'));
                statusMessage('good', message);
            }).catch(function(err) {
                statusMessage('error', '应用请求失败：' + (err && err.message ? err.message : '无法连接 rpcd'));
            }).then(afterAction, afterAction);
        }

        apnInput.addEventListener('input', updateFormState);
        radios.forEach(function(r) { r.addEventListener('change', updateFormState); });
        form.addEventListener('submit', applyAction);
        form.querySelector('.dw-btn-quiet').addEventListener('click', function() { apnInput.value = baseline.apn; setIp(baseline.iptype); statusMessage('', '已还原未应用的修改。'); updateFormState(); });
        toggleBtn.addEventListener('click', toggleAction);

        poll.add(function() { return refresh(); }, 6);
        window.setTimeout(function() { refresh(); }, 0);
        return page;
    }
});
