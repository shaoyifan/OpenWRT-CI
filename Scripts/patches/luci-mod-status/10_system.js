'use strict';
'require baseclass';
'require fs';
'require rpc';
'require uci';

var callGetUnixtime = rpc.declare({
	object: 'luci',
	method: 'getUnixtime',
	expect: { result: 0 }
});

var callLuciVersion = rpc.declare({
	object: 'luci',
	method: 'getVersion'
});

var callSystemBoard = rpc.declare({
	object: 'system',
	method: 'board'
});

var callSystemInfo = rpc.declare({
	object: 'system',
	method: 'info'
});

var callCPUBench = rpc.declare({
	object: 'luci',
	method: 'getCPUBench'
});

var callCPUInfo = rpc.declare({
	object: 'luci',
	method: 'getCPUInfo'
});

var callCPUUsage = rpc.declare({
	object: 'luci',
	method: 'getCPUUsage'
});

var callTempInfo = rpc.declare({
	object: 'luci',
	method: 'getTempInfo'
});

var s = document.createElement('style');
s.textContent = '.cbi-progressbar{height:6px!important}' +
	'.cbi-progressbar::before{font:inherit!important;font-weight:inherit!important;' +
	'color:inherit!important;line-height:normal!important;text-shadow:none!important}';
document.head.appendChild(s);

/* 条宽 = 整体占用率；填充内按 a/b 构成切深主题色 + 淡主题色两段（合计仍为整体占比） */
function athProgressbar(value, max, a, b, title) {
	var pc = Math.min(100, 100 * (+value || 0) / (+max || 100)),
	    total = (a != null && b != null) ? a + b : 0,
	    pa = total ? 100 * a / total : 0,
	    segs = [];

	if (!title)
		title = '%s / %s (%s%%)'.format(value, max, Math.round(pc)) +
		        (total ? ' · IPv4 %d / IPv6 %d'.format(a, b) : '');
	if (total && pc >= 0.5) {
		/* 不能用 .format()：LuCI 的 format 遇到 height:100% 里的裸 % 会提前终止，
		   使 %.2f%% 原样输出成无效宽度，分段 div 塌成 0 宽，看起来永远单色 */
		var w1 = pa.toFixed(2) + '%', w2 = (100 - pa).toFixed(2) + '%';
		segs = [
			E('div', { 'style': 'height:100%;width:' + w1 + ';background-color:inherit' }),
			E('div', { 'style': 'height:100%;width:' + w2 + ';background-color:inherit;' +
				'background-image:linear-gradient(rgba(255,255,255,.6),rgba(255,255,255,.6));' +
				'box-shadow:inset 1px 0 0 rgba(0,0,0,.45)' })
		];
	}

	return E('div', { 'class': 'cbi-progressbar', 'title': title, 'style': 'height:6px' }, [
		E('div', { 'style': 'width:' + pc.toFixed(2) + '%;display:flex;overflow:hidden' }, segs)
	]);
}

function athFlowCell(text) {
	var m = /(\d+)\s*\/\s*(\d+)(.*)/.exec(text || ''),
	    p = m && /IPv4:\s*(\d+)\s+IPv6:\s*(\d+)/.exec(m[3]);
	return m ? athProgressbar(+m[1], +m[2], p ? +p[1] : null, p ? +p[2] : null) : (text || '?');
}

function athCpuCell(text) {
	var m = /USR:\s*(\d+)%\s*SYS:\s*(\d+)%/.exec(text || '');
	return m ? athProgressbar(+m[1] + +m[2], 100, +m[1], +m[2],
		'%d%% usr   %d%% sys'.format(+m[1], +m[2])) : (text || '?');
}

return baseclass.extend({
	title: _('System'),

	load: function() {
		return Promise.all([
			L.resolveDefault(callSystemBoard(), {}),
			L.resolveDefault(callSystemInfo(), {}),
			L.resolveDefault(callCPUBench(), {}),
			L.resolveDefault(callCPUInfo(), {}),
			L.resolveDefault(callCPUUsage(), {}),
			L.resolveDefault(callTempInfo(), {}),
			L.resolveDefault(callLuciVersion(), { revision: _('unknown version'), branch: 'LuCI' }),
			L.resolveDefault(callGetUnixtime(), 0),
			uci.load('system')
		]);
	},

	render: function(data) {
		var boardinfo   = data[0],
		    systeminfo  = data[1],
		    cpubench    = data[2],
		    cpuinfo     = data[3],
		    cpuusage    = data[4],
		    tempinfo    = data[5],
		    luciversion = data[6],
		    unixtime    = data[7];

		luciversion = luciversion.branch + ' ' + luciversion.revision;

		var datestr = null;

		if (unixtime) {
			var date = new Date(unixtime * 1000),
				zn = uci.get('system', '@system[0]', 'zonename')?.replaceAll(' ', '_') || 'UTC',
				ts = uci.get('system', '@system[0]', 'clock_timestyle') || 0,
				hc = uci.get('system', '@system[0]', 'clock_hourcycle') || 0;

			datestr = new Intl.DateTimeFormat(undefined, {
				dateStyle: 'medium',
				timeStyle: (ts == 0) ? 'long' : 'full',
				hourCycle: (hc == 0) ? undefined : hc,
				timeZone: zn
			}).format(date);
		}

		var cu = cpuusage.cpuusage || '', i = cu.indexOf('PPE:'),
		    cuMain = athCpuCell(cu.split(' PPE:')[0].trim()),
		    seg = i >= 0 ? cu.slice(i).split(' NSS:') : [],
		    cuPpe = seg[0] ? athFlowCell(seg[0].trim().slice(4).trim()) : null,
		    cuNss = seg[1] ? athFlowCell(seg[1].trim()) : null;

		var fields = [
			_('Hostname'),         boardinfo.hostname,
			_('Model'),            boardinfo.model + cpubench.cpubench,
			_('Architecture'),     cpuinfo.cpuinfo || boardinfo.system,
			_('Target Platform'),  (L.isObject(boardinfo.release) ? boardinfo.release.target : ''),
			_('Firmware Version'), (L.isObject(boardinfo.release) ? boardinfo.release.description + ' / ' : '') + (luciversion || ''),
			_('Kernel Version'),   boardinfo.kernel,
			_('Local Time'),       datestr,
			_('Uptime'),           systeminfo.uptime ? '%t'.format(systeminfo.uptime) : null,
			_('Load Average'),     Array.isArray(systeminfo.load) ? '%.2f, %.2f, %.2f'.format(
				systeminfo.load[0] / 65535.0,
				systeminfo.load[1] / 65535.0,
				systeminfo.load[2] / 65535.0
			) : null,
			_('CPU'),              cuMain,
			_('NSS'),              cuNss,
			_('PPE'),              cuPpe
		];

		if (tempinfo.tempinfo) {
			fields.splice(6, 0, _('Temperature'));
			fields.splice(7, 0, tempinfo.tempinfo);
		}

		var table = E('table', { 'class': 'table' });

		for (var i = 0; i < fields.length; i += 2) {
			table.appendChild(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '33%' }, [ fields[i] ]),
				E('td', { 'class': 'td left' }, [ (fields[i + 1] != null) ? fields[i + 1] : '?' ])
			]));
		}

		return table;
	}
});
